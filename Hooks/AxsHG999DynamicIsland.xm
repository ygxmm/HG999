#import <MediaPlayer/MPNowPlayingInfoCenter.h>
#import <objc/runtime.h>

#import "AxsHG999Private.h"
#import "AxsHG999DynamicIslandPolicy.h"

static NSHashTable<MPNowPlayingInfoCenter *> *axs_hg999_mediaCenters;
static __weak SSBookLiveActivityService *axs_hg999_bookActivityService;
static __weak IESLiveDynamicIslandActivityService *axs_hg999_liveActivityService;
static bool axs_hg999_islandBlockApplied;

static BOOL axs_hg999_shouldBlockDynamicIsland(void) {
    return axs_hg999_dynamicIslandShouldBlock(
        [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled],
        axs_hg999_isDynamicIslandBlocked());
}

%group AxsHG999DynamicIslandMedia
%hook MPNowPlayingInfoCenter

- (void)setNowPlayingInfo:(NSDictionary<NSString *, id> *)info {
    // 串行化发布和开关生效时的清空，保留原生播放及遥控事件路径。
    @synchronized (axs_hg999_mediaCenters) {
        [axs_hg999_mediaCenters addObject:self];
        %orig(axs_hg999_shouldBlockDynamicIsland() ? nil : info);
    }
}

%end
%end

%group AxsHG999DynamicIslandBookActivity
%hook SSBookLiveActivityService

// 在原生创建门记下实际服务，开关开启时可沿原生生命周期收尾。
- (BOOL)areSystemActivitiesEnabled {
    axs_hg999_bookActivityService = self;
    return axs_hg999_shouldBlockDynamicIsland() ? NO : %orig;
}

%end
%end

%group AxsHG999DynamicIslandLiveActivity
%hook IESLiveDynamicIslandActivityService

- (void)startDynamicActivity {
    if (!axs_hg999_shouldBlockDynamicIsland()) {
        axs_hg999_liveActivityService = self;
        %orig;
    }
}

- (void)startDynamicRealtimeWithActivityType:(long long)activityType activityDuration:(id)duration {
    if (!axs_hg999_shouldBlockDynamicIsland()) {
        axs_hg999_liveActivityService = self;
        %orig(activityType, duration);
    }
}

%end
%end

static void axs_hg999_clearActivityCards(void) {
    if (@available(iOS 16.1, *)) {
        SSBookLiveActivityService *bookService = axs_hg999_bookActivityService;
        if (bookService) {
            // 原生关闭会重置服务状态，撤销在途短剧创建请求。
            [bookService endAllActivitiesAsync];
        } else {
            Class wrapperClass = objc_lookUpClass("SSLiveActivityWrapper");
            if ([wrapperClass respondsToSelector:@selector(endAllActivities)]) {
                [wrapperClass endAllActivities];
            }
        }
        [axs_hg999_liveActivityService endDynamicActivityAll];
    }
}

static void axs_hg999_refreshNativeNowPlaying(void) {
    Class centerClass = objc_lookUpClass("FQVNowPlayingInfoCenter");
    if (![centerClass respondsToSelector:@selector(defaultCenter)]) return;
    FQVNowPlayingInfoCenter *center = [(id)centerClass defaultCenter];
    // 从仍在播放的原生来源重新读取元数据，避免回写停播或换集前的卡片。
    if ([center respondsToSelector:@selector(playingPlayer)] && center.playingPlayer &&
        [center respondsToSelector:@selector(refreshNowPlayingInfo)]) {
        [center refreshNowPlayingInfo];
    }
}

static void axs_hg999_updateDynamicIsland(void) {
    AxsHG999DynamicIslandTransition transition;
    @synchronized (axs_hg999_mediaCenters) {
        transition = axs_hg999_dynamicIslandTransition(
            &axs_hg999_islandBlockApplied, axs_hg999_shouldBlockDynamicIsland());
        if (transition == AxsHG999DynamicIslandBlock) {
            [axs_hg999_mediaCenters addObject:[MPNowPlayingInfoCenter defaultCenter]];
            for (MPNowPlayingInfoCenter *center in axs_hg999_mediaCenters.allObjects) {
                center.nowPlayingInfo = nil;
            }
        }
    }
    if (transition == AxsHG999DynamicIslandBlock) {
        axs_hg999_clearActivityCards();
    } else if (transition == AxsHG999DynamicIslandResume) {
        axs_hg999_refreshNativeNowPlaying();
    }
}

%ctor {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.phoenix.video"]) return;
        axs_hg999_mediaCenters = [NSHashTable weakObjectsHashTable];
        %init(AxsHG999DynamicIslandMedia);

        if (@available(iOS 16.1, *)) {
            Class bookClass = objc_lookUpClass("SSBookLiveActivityService");
            if (class_getInstanceMethod(bookClass, @selector(areSystemActivitiesEnabled)) &&
                class_getInstanceMethod(bookClass, @selector(endAllActivitiesAsync))) {
                %init(AxsHG999DynamicIslandBookActivity);
            }
            Class liveClass = objc_lookUpClass("IESLiveDynamicIslandActivityService");
            if (class_getInstanceMethod(liveClass, @selector(startDynamicActivity)) &&
                class_getInstanceMethod(liveClass, @selector(startDynamicRealtimeWithActivityType:activityDuration:)) &&
                class_getInstanceMethod(liveClass, @selector(endDynamicActivityAll))) {
                %init(AxsHG999DynamicIslandLiveActivity);
            }
        }

        AxsHG999Config *config = [AxsHG999Config axs_hg999_shared];
        [[NSNotificationCenter defaultCenter] addObserverForName:AxsHG999PreferencesChanged
                                                           object:config
                                                            queue:[NSOperationQueue mainQueue]
                                                       usingBlock:^(__unused NSNotification *note) {
            axs_hg999_updateDynamicIsland();
        }];
        dispatch_async(dispatch_get_main_queue(), ^{ axs_hg999_updateDynamicIsland(); });
    }
}
