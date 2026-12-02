#import <UIKit/UIKit.h>
#import <AVFoundation/AVFoundation.h>
#import <objc/runtime.h>
#import <substrate.h>
#import <stdatomic.h>
#import <stdbool.h>

#import "AxsHG999Private.h"
#import "AxsHG999StartupMute.h"
#import "AxsHG999StartupMutePolicy.h"

NSNotificationName const AxsHG999StartupMuteDidEnd = @"com.axs.hg999.startup-mute-ended";

static atomic_bool axs_hg999_released = false;
static atomic_bool axs_hg999_applicationActive = false;
static dispatch_once_t axs_hg999_snapshotOnce;
static BOOL axs_hg999_startupMuteSnapshot;

static IMP axs_hg999_originalPostVolumeChanged;
static IMP axs_hg999_originalStartObservingSystemVolumeAsync;
static id axs_hg999_preferencesObserver;
static NSArray *axs_hg999_applicationObservers;

// Verified in the com.phoenix.video 7.4.7.32 class-dump.
@interface FQVVolumeManager : NSObject
- (void)postVolumeChangedWithVolume:(double)volume explicit:(BOOL)explicitChange;
+ (void)startObservingSystemVolumeAsync;
@end

static void axs_hg999_captureStartupMuteSnapshot(void) {
    dispatch_once(&axs_hg999_snapshotOnce, ^{
        BOOL masterEnabled = [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled];
        BOOL featureEnabled = axs_hg999_isStartupMuteEnabled();
        axs_hg999_startupMuteSnapshot = axs_hg999_mute_snapshot_enabled(
            masterEnabled, featureEnabled);
    });
}

BOOL AxsHG999StartupMuted(void) {
    axs_hg999_captureStartupMuteSnapshot();
    BOOL masterEnabled = [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled];
    BOOL featureEnabled = axs_hg999_isStartupMuteEnabled();
    return axs_hg999_mute_should_be_active(axs_hg999_startupMuteSnapshot,
                                            atomic_load(&axs_hg999_released),
                                            masterEnabled, featureEnabled);
}

void AxsHG999ReleaseStartupMute(void) {
    if (atomic_exchange(&axs_hg999_released, true)) return;
    void (^notify)(void) = ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:AxsHG999StartupMuteDidEnd
                                                            object:nil];
    };
    if (NSThread.isMainThread) notify(); else dispatch_async(dispatch_get_main_queue(), notify);
}

static NSString *axs_hg999_currentAudioRouteSignature(AVAudioSession *session) {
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

@interface AxsHG999SystemVolumeObserver : NSObject
@property (nonatomic, strong) AVAudioSession *session;
@property (nonatomic, copy) NSString *routeSignature;
@property (nonatomic, assign) float lastVolume;
@property (nonatomic, assign) BOOL hasBaseline;
@property (nonatomic, assign) BOOL observing;
@property (nonatomic, copy) NSArray *notificationTokens;
- (void)startObserving;
- (void)refreshBaseline;
@end

@implementation AxsHG999SystemVolumeObserver

- (void)startObserving {
    NSAssert(NSThread.isMainThread, @"volume KVO setup must run on main");
    if (self.observing) return;
    self.session = [AVAudioSession sharedInstance];
    // Establish a baseline before listening; no Initial KVO option means launch volume
    // cannot be mistaken for a button press.
    [self refreshBaseline];
    @try {
        [self.session addObserver:self forKeyPath:@"outputVolume"
                          options:NSKeyValueObservingOptionNew
                          context:(__bridge void *)self];
        self.observing = YES;
    } @catch (__unused NSException *exception) {
        // The verified FQVVolumeManager callback remains active if KVO is unavailable.
    }
}

- (void)refreshBaseline {
    NSAssert(NSThread.isMainThread, @"volume baseline must run on main");
    if (!self.session) self.session = [AVAudioSession sharedInstance];
    self.lastVolume = self.session.outputVolume;
    self.routeSignature = axs_hg999_currentAudioRouteSignature(self.session);
    self.hasBaseline = YES;
}

- (void)processOutputVolume:(float)volume
             activeAtEvent:(BOOL)activeAtEvent
              routeAtEvent:(NSString *)routeAtEvent {
    NSAssert(NSThread.isMainThread, @"volume KVO processing must run on main");
    NSString *route = routeAtEvent ?: axs_hg999_currentAudioRouteSignature(self.session);
    BOOL sameRoute = self.routeSignature && [self.routeSignature isEqualToString:route];
    if (!activeAtEvent || !sameRoute) {
        [self refreshBaseline];
        return;
    }
    BOOL shouldRelease = axs_hg999_mute_output_volume_changed(
        self.hasBaseline, self.lastVolume, volume, YES, YES);

    // Advance the baseline even for background or route-driven changes so that a
    // later foreground transition cannot replay them as a user volume-key event.
    self.lastVolume = volume;
    self.routeSignature = route;
    self.hasBaseline = YES;
    if (shouldRelease) AxsHG999ReleaseStartupMute();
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
    BOOL activeAtEvent = atomic_load(&axs_hg999_applicationActive);
    NSString *routeAtEvent = axs_hg999_currentAudioRouteSignature(self.session);
    dispatch_async(dispatch_get_main_queue(), ^{
        [self processOutputVolume:volume activeAtEvent:activeAtEvent routeAtEvent:routeAtEvent];
    });
}

@end

static AxsHG999SystemVolumeObserver *axs_hg999_systemVolumeObserver(void) {
    static AxsHG999SystemVolumeObserver *observer;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{ observer = [[AxsHG999SystemVolumeObserver alloc] init]; });
    return observer;
}

static void axs_hg999_startKVOObservation(void) {
    axs_hg999_captureStartupMuteSnapshot();
    if (!axs_hg999_startupMuteSnapshot) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        [axs_hg999_systemVolumeObserver() startObserving];
    });
}

static void axs_hg999_hookPostVolumeChanged(FQVVolumeManager *manager, SEL selector,
                                             double volume, BOOL explicitChange) {
    ((void (*)(id, SEL, double, BOOL))axs_hg999_originalPostVolumeChanged)(
        manager, selector, volume, explicitChange);
    if (axs_hg999_mute_native_volume_event_is_explicit(
            explicitChange, atomic_load(&axs_hg999_applicationActive))) {
        AxsHG999ReleaseStartupMute();
    }
}

static void axs_hg999_hookStartObservingSystemVolumeAsync(id classObject, SEL selector) {
    ((void (*)(id, SEL))axs_hg999_originalStartObservingSystemVolumeAsync)(classObject, selector);
    axs_hg999_startKVOObservation();
}

static void axs_hg999_installVolumeManagerHooks(void) {
    Class managerClass = objc_lookUpClass("FQVVolumeManager");
    if (!managerClass) return;

    SEL postSelector = @selector(postVolumeChangedWithVolume:explicit:);
    Method postMethod = class_getInstanceMethod(managerClass, postSelector);
    if (postMethod) {
        MSHookMessageEx(managerClass, postSelector, (IMP)axs_hg999_hookPostVolumeChanged,
                        &axs_hg999_originalPostVolumeChanged);
    }

    SEL startSelector = @selector(startObservingSystemVolumeAsync);
    Class managerMetaclass = object_getClass(managerClass);
    Method startMethod = managerMetaclass ? class_getInstanceMethod(managerMetaclass, startSelector) : NULL;
    if (startMethod) {
        MSHookMessageEx(managerMetaclass, startSelector,
                        (IMP)axs_hg999_hookStartObservingSystemVolumeAsync,
                        &axs_hg999_originalStartObservingSystemVolumeAsync);
    }
}

__attribute__((constructor)) static void axs_hg999_startMuteSession(void) {
    @autoreleasepool {
        axs_hg999_captureStartupMuteSnapshot();
        if (axs_hg999_startupMuteSnapshot) axs_hg999_installVolumeManagerHooks();
        axs_hg999_startKVOObservation();

        dispatch_async(dispatch_get_main_queue(), ^{
            UIApplication *application = UIApplication.sharedApplication;
            atomic_store(&axs_hg999_applicationActive,
                         application.applicationState == UIApplicationStateActive);

            NSNotificationCenter *center = NSNotificationCenter.defaultCenter;
            AxsHG999SystemVolumeObserver *observer = axs_hg999_systemVolumeObserver();
            id resign = [center addObserverForName:UIApplicationWillResignActiveNotification
                                             object:nil queue:NSOperationQueue.mainQueue
                                        usingBlock:^(__unused NSNotification *note) {
                atomic_store(&axs_hg999_applicationActive, false);
                [observer refreshBaseline];
            }];
            id background = [center addObserverForName:UIApplicationDidEnterBackgroundNotification
                                                 object:nil queue:NSOperationQueue.mainQueue
                                            usingBlock:^(__unused NSNotification *note) {
                atomic_store(&axs_hg999_applicationActive, false);
                [observer refreshBaseline];
            }];
            id active = [center addObserverForName:UIApplicationDidBecomeActiveNotification
                                             object:nil queue:NSOperationQueue.mainQueue
                                        usingBlock:^(__unused NSNotification *note) {
                atomic_store(&axs_hg999_applicationActive, true);
                [observer refreshBaseline];
            }];
            id route = [center addObserverForName:AVAudioSessionRouteChangeNotification
                                             object:nil queue:NSOperationQueue.mainQueue
                                        usingBlock:^(__unused NSNotification *note) {
                [observer refreshBaseline];
            }];
            axs_hg999_applicationObservers = @[resign, background, active, route];
        });

        axs_hg999_preferencesObserver = [[NSNotificationCenter defaultCenter]
            addObserverForName:AxsHG999PreferencesChanged
                        object:nil
                         queue:NSOperationQueue.mainQueue
                    usingBlock:^(__unused NSNotification *note) {
            BOOL masterEnabled = [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled];
            BOOL featureEnabled = axs_hg999_isStartupMuteEnabled();
            if (!masterEnabled || !featureEnabled) AxsHG999ReleaseStartupMute();
        }];
    }
}
