#import <MediaPlayer/MPNowPlayingInfoCenter.h>
#import <objc/runtime.h>

#import "HG999Private.h"
#import "HG999DynamicIslandPolicy.h"

static NSHashTable<MPNowPlayingInfoCenter *> *hg999_mediaCenters;
static __weak SSBookLiveActivityService *hg999_bookActivityService;
static __weak IESLiveDynamicIslandActivityService *hg999_liveActivityService;
static bool hg999_islandBlockApplied;

static BOOL hg999_shouldBlockDynamicIsland(void) {
    return hg999_dynamicIslandShouldBlock(
        [[HG999Config hg999_shared] hg999_isEnabled],
        hg999_isDynamicIslandBlocked());
}

%group HG999DynamicIslandMedia
%hook MPNowPlayingInfoCenter

- (void)setNowPlayingInfo:(NSDictionary<NSString *, id> *)info {
    // 串行化发布和开关生效时的清空，保留原生播放及遥控事件路径。
    @synchronized (hg999_mediaCenters) {
        [hg999_mediaCenters addObject:self];
        %orig(hg999_shouldBlockDynamicIsland() ? nil : info);
    }
}

%end
%end

%group HG999DynamicIslandBookActivity
%hook SSBookLiveActivityService

// 在原生创建门记下实际服务，开关开启时可沿原生生命周期收尾。
- (BOOL)areSystemActivitiesEnabled {
    hg999_bookActivityService = self;
    return hg999_shouldBlockDynamicIsland() ? NO : %orig;
}

%end
%end

%group HG999DynamicIslandLiveActivity
%hook IESLiveDynamicIslandActivityService

- (void)startDynamicActivity {
    if (!hg999_shouldBlockDynamicIsland()) {
        hg999_liveActivityService = self;
        %orig;
    }
}

- (void)startDynamicRealtimeWithActivityType:(long long)activityType activityDuration:(id)duration {
    if (!hg999_shouldBlockDynamicIsland()) {
        hg999_liveActivityService = self;
        %orig(activityType, duration);
    }
}

%end
%end

static void hg999_clearActivityCards(void) {
    if (@available(iOS 16.1, *)) {
        SSBookLiveActivityService *bookService = hg999_bookActivityService;
        if (bookService) {
            // 原生关闭会重置服务状态，撤销在途短剧创建请求。
            [bookService endAllActivitiesAsync];
        } else {
            Class wrapperClass = objc_lookUpClass("SSLiveActivityWrapper");
            if ([wrapperClass respondsToSelector:@selector(endAllActivities)]) {
                [wrapperClass endAllActivities];
            }
        }
        [hg999_liveActivityService endDynamicActivityAll];
    }
}

static void hg999_refreshNativeNowPlaying(void) {
    Class centerClass = objc_lookUpClass("FQVNowPlayingInfoCenter");
    if (![centerClass respondsToSelector:@selector(defaultCenter)]) return;
    FQVNowPlayingInfoCenter *center = [(id)centerClass defaultCenter];
    // 从仍在播放的原生来源重新读取元数据，避免回写停播或换集前的卡片。
    if ([center respondsToSelector:@selector(playingPlayer)] && center.playingPlayer &&
        [center respondsToSelector:@selector(refreshNowPlayingInfo)]) {
        [center refreshNowPlayingInfo];
    }
}

static void hg999_updateDynamicIsland(void) {
    HG999DynamicIslandTransition transition;
    @synchronized (hg999_mediaCenters) {
        transition = hg999_dynamicIslandTransition(
            &hg999_islandBlockApplied, hg999_shouldBlockDynamicIsland());
        if (transition == HG999DynamicIslandBlock) {
            [hg999_mediaCenters addObject:[MPNowPlayingInfoCenter defaultCenter]];
            for (MPNowPlayingInfoCenter *center in hg999_mediaCenters.allObjects) {
                center.nowPlayingInfo = nil;
            }
        }
    }
    if (transition == HG999DynamicIslandBlock) {
        hg999_clearActivityCards();
    } else if (transition == HG999DynamicIslandResume) {
        hg999_refreshNativeNowPlaying();
    }
}

%ctor {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.phoenix.video"]) return;
        hg999_mediaCenters = [NSHashTable weakObjectsHashTable];
        %init(HG999DynamicIslandMedia);

        if (@available(iOS 16.1, *)) {
            Class bookClass = objc_lookUpClass("SSBookLiveActivityService");
            if (class_getInstanceMethod(bookClass, @selector(areSystemActivitiesEnabled)) &&
                class_getInstanceMethod(bookClass, @selector(endAllActivitiesAsync))) {
                %init(HG999DynamicIslandBookActivity);
            }
            Class liveClass = objc_lookUpClass("IESLiveDynamicIslandActivityService");
            if (class_getInstanceMethod(liveClass, @selector(startDynamicActivity)) &&
                class_getInstanceMethod(liveClass, @selector(startDynamicRealtimeWithActivityType:activityDuration:)) &&
                class_getInstanceMethod(liveClass, @selector(endDynamicActivityAll))) {
                %init(HG999DynamicIslandLiveActivity);
            }
        }

        HG999Config *config = [HG999Config hg999_shared];
        [[NSNotificationCenter defaultCenter] addObserverForName:HG999PreferencesChanged
                                                           object:config
                                                            queue:[NSOperationQueue mainQueue]
                                                       usingBlock:^(__unused NSNotification *note) {
            hg999_updateDynamicIsland();
        }];
        dispatch_async(dispatch_get_main_queue(), ^{ hg999_updateDynamicIsland(); });
    }
}
