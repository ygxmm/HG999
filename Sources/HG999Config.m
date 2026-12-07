#import <CoreFoundation/CoreFoundation.h>

#import "HG999Private.h"

@interface HG999Config ()
@property (atomic, copy) NSDictionary *snapshot;
@property (nonatomic, strong) dispatch_queue_t reloadQueue;
@end

static void hg999_preferencesDidChange(CFNotificationCenterRef center, void *observer,
                                          CFStringRef name, const void *object, CFDictionaryRef info) {
    HG999Config *config = (__bridge HG999Config *)observer;
    dispatch_async(config.reloadQueue, ^{
        [config hg999_reload];
    });
}

@implementation HG999Config

+ (instancetype)hg999_shared {
    static HG999Config *instance;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[self alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _reloadQueue = dispatch_queue_create("com.ygxmm.hg999.preferences", DISPATCH_QUEUE_SERIAL);
        [self hg999_reload];
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(),
            (__bridge const void *)self, hg999_preferencesDidChange,
            (__bridge CFStringRef)HG999PreferencesChanged, NULL,
            CFNotificationSuspensionBehaviorDeliverImmediately);
        // 补读首轮读取与注册观察者之间发生的偏好变更。
        dispatch_async(_reloadQueue, ^{ [self hg999_reload]; });
    }
    return self;
}

- (void)hg999_reload {
    self.snapshot = hg999_readPreferences();
    dispatch_async(dispatch_get_main_queue(), ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:HG999PreferencesChanged object:self];
        // 包含主开关及外部偏好变更，统一在主队列重新核对首页显隐。
        hg999_refreshHomeElementVisibility();
        hg999_refreshSystemStatusBar();
    });
}

- (id)hg999_valueForKey:(NSString *)key defaultValue:(id)defaultValue {
    return self.snapshot[key] ?: defaultValue;
}

- (BOOL)hg999_isEnabled {
    id value = [self hg999_valueForKey:@"enabled" defaultValue:@(YES)];
    return [value isKindOfClass:[NSNumber class]] ? [value boolValue] : YES;
}

- (void)dealloc {
    CFNotificationCenterRemoveEveryObserver(CFNotificationCenterGetDarwinNotifyCenter(),
                                            (__bridge const void *)self);
}

@end
