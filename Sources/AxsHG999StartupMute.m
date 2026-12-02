#import <UIKit/UIKit.h>
#import <stdatomic.h>
#import <stdbool.h>
#import "AxsHG999Private.h"
#import "AxsHG999StartupMute.h"

NSNotificationName const AxsHG999StartupMuteDidEnd = @"com.axs.hg999.startup-mute-ended";
static atomic_bool axs_hg999_released = false;

BOOL AxsHG999StartupMuted(void) {
    return !atomic_load(&axs_hg999_released) && [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled];
}

void AxsHG999ReleaseStartupMute(void) {
    if (atomic_exchange(&axs_hg999_released, true)) return;
    void (^notify)(void) = ^{
        [[NSNotificationCenter defaultCenter] postNotificationName:AxsHG999StartupMuteDidEnd object:nil];
    };
    if (NSThread.isMainThread) notify(); else dispatch_async(dispatch_get_main_queue(), notify);
}

__attribute__((constructor)) static void axs_hg999_startMuteSession(void) {
    @autoreleasepool {
        NSNotificationCenter *nc = NSNotificationCenter.defaultCenter;
        // 只响应前台明确的调音，不把耳机切换或恢复后台音量当作用户按键。
        for (NSString *name in @[@"SystemVolumeDidChange", @"AVSystemController_SystemVolumeDidChangeNotification"]) {
            [nc addObserverForName:name object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
                NSDictionary *info = note.userInfo;
                NSString *reason = info[@"Reason"] ?: info[@"AVSystemController_AudioVolumeChangeReasonNotificationParameter"];
                NSString *category = info[@"AudioCategory"] ?: info[@"AVSystemController_AudioCategoryNotificationParameter"];
                if ([reason isEqual:@"ExplicitVolumeChange"] && (!category || [category isEqual:@"Audio/Video"]) &&
                    UIApplication.sharedApplication.applicationState == UIApplicationStateActive) AxsHG999ReleaseStartupMute();
            }];
        }
        [nc addObserverForName:AxsHG999PreferencesChanged object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note) {
            if (![[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled]) AxsHG999ReleaseStartupMute();
        }];
    }
}
