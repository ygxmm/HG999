#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <substrate.h>
#import <stdatomic.h>
#import <stdbool.h>

#import "HG999Private.h"
#import "HG999StartupMute.h"
#import "HG999StartupMutePolicy.h"

NSNotificationName const HG999StartupMuteDidEnd = @"com.ygxmm.hg999.startup-mute-ended";

static atomic_bool hg999_released = false;
static atomic_bool hg999_applicationActive = false;
static dispatch_once_t hg999_snapshotOnce;
static BOOL hg999_startupMuteSnapshot;

static IMP hg999_originalPostVolumeChanged;
static IMP hg999_originalStartObservingSystemVolumeAsync;
static id hg999_preferencesObserver;
static NSArray *hg999_applicationObservers;

// 已通过 com.phoenix.video 7.4.7.32 的 class-dump 验证。
@interface FQVVolumeManager : NSObject
- (void)postVolumeChangedWithVolume:(double)volume explicit:(BOOL)explicitChange;
+ (void)startObservingSystemVolumeAsync;
@end

static void hg999_captureStartupMuteSnapshot(void) {
    dispatch_once(&hg999_snapshotOnce, ^{
        BOOL masterEnabled = [[HG999Config hg999_shared] hg999_isEnabled];
        BOOL featureEnabled = hg999_isStartupMuteEnabled();
        hg999_startupMuteSnapshot = hg999_mute_snapshot_enabled(
            masterEnabled, featureEnabled);
    });
}

BOOL HG999StartupMuted(void) {
    hg999_captureStartupMuteSnapshot();
    BOOL masterEnabled = [[HG999Config hg999_shared] hg999_isEnabled];
    BOOL featureEnabled = hg999_isStartupMuteEnabled();
    return hg999_mute_should_be_active(hg999_startupMuteSnapshot,
                                            atomic_load(&hg999_released),
                                            masterEnabled, featureEnabled);
}

void HG999ReleaseStartupMute(void) {
    if (atomic_exchange(&hg999_released, true)) return;
    void (^notify)(void) = ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:HG999StartupMuteDidEnd
                                                            object:nil];
    };
    if (NSThread.isMainThread) notify(); else dispatch_async(dispatch_get_main_queue(), notify);
}

static NSString *hg999_currentAudioRouteSignature(AVAudioSession *session) {
    AVAudioSessionRouteDescription *route = session.currentRoute;
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    for (AVAudioSessionPortDescription *port in route.inputs) {
        [parts addObject:[NSString stringWithFormat:@"in:%@:%@", port.portType ?: @"",
                          port.UID ?: @""]];
    }
    for (AVAudioSessionPortDescription *port in route.outputs) {
        [parts addObject:[NSString stringWithFormat:@"out:%@:%@", port.portType ?: @"",
                          port.UID ?: @""]];
    }
    return [parts componentsJoinedByString:@"|"];
}

@interface HG999SystemVolumeObserver : NSObject
@property (nonatomic, strong) AVAudioSession *session;
@property (nonatomic, copy) NSString *routeSignature;
@property (nonatomic, assign) float lastVolume;
@property (nonatomic, assign) BOOL hasBaseline;
@property (nonatomic, assign) BOOL observing;
@property (nonatomic, copy) NSArray *notificationTokens;
- (void)startObserving;
- (void)refreshBaseline;
@end

@implementation HG999SystemVolumeObserver

- (void)startObserving {
    NSAssert(NSThread.isMainThread, @"volume KVO setup must run on main");
    if (self.observing) return;
    self.session = [AVAudioSession sharedInstance];
    // 开始监听前先建立基线；未使用 Initial KVO 选项，因此启动时的音量不会被误认为按键操作。
    [self refreshBaseline];
    @try {
        [self.session addObserver:self forKeyPath:@"outputVolume"
                          options:NSKeyValueObservingOptionNew
                          context:(__bridge void *)self];
        self.observing = YES;
    } @catch (__unused NSException *exception) {
        // 若 KVO 不可用，已验证的 FQVVolumeManager 回调仍会保持启用。
    }
}

- (void)refreshBaseline {
    NSAssert(NSThread.isMainThread, @"volume baseline must run on main");
    if (!self.session) self.session = [AVAudioSession sharedInstance];
    self.lastVolume = self.session.outputVolume;
    self.routeSignature = hg999_currentAudioRouteSignature(self.session);
    self.hasBaseline = YES;
}

- (void)processOutputVolume:(float)volume
             activeAtEvent:(BOOL)activeAtEvent
              routeAtEvent:(NSString *)routeAtEvent {
    NSAssert(NSThread.isMainThread, @"volume KVO processing must run on main");
    NSString *route = routeAtEvent ?: hg999_currentAudioRouteSignature(self.session);
    BOOL sameRoute = self.routeSignature && [self.routeSignature isEqualToString:route];
    if (!activeAtEvent || !sameRoute) {
        [self refreshBaseline];
        return;
    }
    BOOL shouldRelease = hg999_mute_output_volume_changed(
        self.hasBaseline, self.lastVolume, volume, YES, YES);

    // 即使音量变化由后台状态或音频路由变化触发，也要更新基线，避免之后回到前台时将其重新识别为用户按下音量键事件。
    self.lastVolume = volume;
    self.routeSignature = route;
    self.hasBaseline = YES;
    if (shouldRelease) HG999ReleaseStartupMute();
}

- (void)observeValueForKeyPath:(NSString *)keyPath
                      ofObject:(id)object
                        change:(NSDictionary<NSKeyValueChangeKey, id> *)change
                       context:(void *)context {
    if (context != (__bridge void *)self || ![keyPath isEqualToString:@"outputVolume"] ||
        object != self.session) {
        [super observeValueForKeyPath:keyPath ofObject:object change:change context:context];
        return;
    }
    id value = change[NSKeyValueChangeNewKey];
    if (value == [NSNull null] || ![value respondsToSelector:@selector(floatValue)]) return;
    float volume = [value floatValue];
    BOOL activeAtEvent = atomic_load(&hg999_applicationActive);
    NSString *routeAtEvent = hg999_currentAudioRouteSignature(self.session);
    dispatch_async(dispatch_get_main_queue(), ^{
        [self processOutputVolume:volume activeAtEvent:activeAtEvent routeAtEvent:routeAtEvent];
    });
}

@end

static HG999SystemVolumeObserver *hg999_systemVolumeObserver(void) {
    static HG999SystemVolumeObserver *observer;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ observer = [[HG999SystemVolumeObserver alloc] init]; });
    return observer;
}

static void hg999_startKVOObservation(void) {
    hg999_captureStartupMuteSnapshot();
    if (!hg999_startupMuteSnapshot) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [hg999_systemVolumeObserver() startObserving];
    });
}

static void hg999_hookPostVolumeChanged(FQVVolumeManager *manager, SEL selector,
                                             double volume, BOOL explicitChange) {
    ((void (*)(id, SEL, double, BOOL))hg999_originalPostVolumeChanged)(
        manager, selector, volume, explicitChange);
    if (hg999_mute_native_volume_event_is_explicit(
            explicitChange, atomic_load(&hg999_applicationActive))) {
        HG999ReleaseStartupMute();
    }
}

static void hg999_hookStartObservingSystemVolumeAsync(id classObject, SEL selector) {
    ((void (*)(id, SEL))hg999_originalStartObservingSystemVolumeAsync)(classObject, selector);
    hg999_startKVOObservation();
}

static void hg999_installVolumeManagerHooks(void) {
    Class managerClass = objc_lookUpClass("FQVVolumeManager");
    if (!managerClass) return;

    SEL postSelector = @selector(postVolumeChangedWithVolume:explicit:);
    Method postMethod = class_getInstanceMethod(managerClass, postSelector);
    if (postMethod) {
        MSHookMessageEx(managerClass, postSelector, (IMP)hg999_hookPostVolumeChanged,
                        &hg999_originalPostVolumeChanged);
    }

    SEL startSelector = @selector(startObservingSystemVolumeAsync);
    Class managerMetaclass = object_getClass(managerClass);
    Method startMethod = managerMetaclass ? class_getInstanceMethod(managerMetaclass, startSelector) : NULL;
    if (startMethod) {
        MSHookMessageEx(managerMetaclass, startSelector,
                        (IMP)hg999_hookStartObservingSystemVolumeAsync,
                        &hg999_originalStartObservingSystemVolumeAsync);
    }
}

__attribute__((constructor)) static void hg999_startMuteSession(void) {
    @autoreleasepool {
        hg999_captureStartupMuteSnapshot();
        if (hg999_startupMuteSnapshot) hg999_installVolumeManagerHooks();
        hg999_startKVOObservation();

        dispatch_async(dispatch_get_main_queue(), ^{
            UIApplication *application = UIApplication.sharedApplication;
            atomic_store(&hg999_applicationActive,
                         application.applicationState == UIApplicationStateActive);

            NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
            HG999SystemVolumeObserver *observer = hg999_systemVolumeObserver();
            id resign = [center addObserverForName:UIApplicationWillResignActiveNotification
                                             object:nil queue:NSOperationQueue.mainQueue
                                        usingBlock:^(__unused NSNotification *note) {
                atomic_store(&hg999_applicationActive, false);
                [observer refreshBaseline];
            }];
            id background = [center addObserverForName:UIApplicationDidEnterBackgroundNotification
                                                 object:nil queue:NSOperationQueue.mainQueue
                                            usingBlock:^(__unused NSNotification *note) {
                atomic_store(&hg999_applicationActive, false);
                [observer refreshBaseline];
            }];
            id active = [center addObserverForName:UIApplicationDidBecomeActiveNotification
                                             object:nil queue:NSOperationQueue.mainQueue
                                        usingBlock:^(__unused NSNotification *note) {
                atomic_store(&hg999_applicationActive, true);
                [observer refreshBaseline];
            }];
            id route = [center addObserverForName:AVAudioSessionRouteChangeNotification
                                             object:nil queue:NSOperationQueue.mainQueue
                                        usingBlock:^(__unused NSNotification *note) {
                [observer refreshBaseline];
            }];
            hg999_applicationObservers = @[resign, background, active, route];
        });

        hg999_preferencesObserver = [[NSNotificationCenter defaultCenter]
            addObserverForName:HG999PreferencesChanged
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(__unused NSNotification *note) {
            BOOL masterEnabled = [[HG999Config hg999_shared] hg999_isEnabled];
            BOOL featureEnabled = hg999_isStartupMuteEnabled();
            if (!masterEnabled || !featureEnabled) HG999ReleaseStartupMute();
        }];
    }
}
