#import "HG999Private.h"

static NSString * const hg999_videoFullscreenEnabledKey =
    @"video_fullscreen_enabled";
static NSString * const hg999_tabBarBackgroundTransparentKey =
    @"tab_bar_background_transparent";
static NSString * const hg999_legacyVideoFullscreenKey =
    @"video_fullscreen_tab_bar_transparent";

// 新键未写入时回退旧合并键，升级后保留用户原来的两个效果。
static BOOL hg999_booleanPreference(NSString *key) {
    HG999Config *config = [HG999Config hg999_shared];
    id value = [config hg999_valueForKey:key defaultValue:nil];
    if (!value) {
        value = [config hg999_valueForKey:hg999_legacyVideoFullscreenKey
                                  defaultValue:@NO];
    }
    return [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : NO;
}

BOOL hg999_isVideoFullscreenEnabled(void) {
    return hg999_booleanPreference(hg999_videoFullscreenEnabledKey);
}

BOOL hg999_isTabBarBackgroundTransparent(void) {
    return hg999_booleanPreference(hg999_tabBarBackgroundTransparentKey);
}

static BOOL hg999_writeBooleanPreference(NSString *key, BOOL enabled) {
    NSError *error = nil;
    if (!hg999_writePreference(key, @(enabled), &error)) {
        return NO;
    }
    [[HG999Config hg999_shared] hg999_reload];
    return YES;
}

BOOL hg999_setVideoFullscreenEnabled(BOOL enabled) {
    if (!hg999_writeBooleanPreference(hg999_videoFullscreenEnabledKey, enabled)) {
        return NO;
    }
    hg999_refreshVideoFeedLayout();
    return YES;
}

BOOL hg999_setTabBarBackgroundTransparent(BOOL enabled) {
    if (!hg999_writeBooleanPreference(hg999_tabBarBackgroundTransparentKey, enabled)) {
        return NO;
    }
    hg999_refreshVideoTabBarAppearance();
    return YES;
}

// 与旧的全屏/透明合并键无关；每个原生 type 都有独立开关，默认全部显示。
static NSString *hg999_tabBarItemHiddenKey(NSInteger itemType) {
    return [NSString stringWithFormat:@"tab_bar_item_hidden_%ld", (long)itemType];
}

BOOL hg999_isTabBarItemHidden(NSInteger itemType) {
    id value = [[HG999Config hg999_shared]
        hg999_valueForKey:hg999_tabBarItemHiddenKey(itemType) defaultValue:@NO];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

BOOL hg999_setTabBarItemHidden(NSInteger itemType, BOOL hidden) {
    if (!hg999_writeBooleanPreference(hg999_tabBarItemHiddenKey(itemType), hidden)) {
        return NO;
    }
    hg999_refreshTabBarItems();
    return YES;
}

static NSString * const hg999_filterShortVideoAdsKey = @"filter_short_video_ads";

BOOL hg999_isShortVideoAdFilterEnabled(void) {
    id value = [[HG999Config hg999_shared]
        hg999_valueForKey:hg999_filterShortVideoAdsKey defaultValue:@NO];
    return [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : NO;
}

BOOL hg999_setShortVideoAdFilterEnabled(BOOL enabled) {
    if (!hg999_writeBooleanPreference(hg999_filterShortVideoAdsKey, enabled)) {
        return NO;
    }
    hg999_refreshShortVideoAdFilter();
    return YES;
}

static NSString * const hg999_filterLiveKey = @"filter_live";

BOOL hg999_isLiveFilterEnabled(void) {
    id value = [[HG999Config hg999_shared]
        hg999_valueForKey:hg999_filterLiveKey defaultValue:@NO];
    return [value isKindOfClass:[NSNumber class]] && [value boolValue];
}

BOOL hg999_setLiveFilterEnabled(BOOL enabled) {
    return hg999_writeBooleanPreference(hg999_filterLiveKey, enabled);
}

static NSString * const hg999_startupMuteEnabledKey = @"startup_mute_enabled";

BOOL hg999_isStartupMuteEnabled(void) {
    id value = [[HG999Config hg999_shared]
        hg999_valueForKey:hg999_startupMuteEnabledKey defaultValue:@NO];
    return [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : NO;
}

BOOL hg999_setStartupMuteEnabled(BOOL enabled) {
    return hg999_writeBooleanPreference(hg999_startupMuteEnabledKey, enabled);
}

static NSString * const hg999_blockDynamicIslandKey = @"block_dynamic_island";

BOOL hg999_isDynamicIslandBlocked(void) {
    id value = [[HG999Config hg999_shared]
        hg999_valueForKey:hg999_blockDynamicIslandKey defaultValue:@NO];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

BOOL hg999_setDynamicIslandBlocked(BOOL blocked) {
    return hg999_writeBooleanPreference(hg999_blockDynamicIslandKey, blocked);
}

static NSString * const hg999_blockWelfarePendantKey = @"block_welfare_pendant";

BOOL hg999_isWelfarePendantBlocked(void) {
    id value = [[HG999Config hg999_shared]
        hg999_valueForKey:hg999_blockWelfarePendantKey defaultValue:@NO];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

BOOL hg999_setWelfarePendantBlocked(BOOL blocked) {
    return hg999_writeBooleanPreference(hg999_blockWelfarePendantKey, blocked);
}

static NSString * const hg999_hideSystemStatusBarKey = @"hide_system_status_bar";

BOOL hg999_isSystemStatusBarHidden(void) {
    id value = [[HG999Config hg999_shared]
        hg999_valueForKey:hg999_hideSystemStatusBarKey defaultValue:@NO];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

BOOL hg999_setSystemStatusBarHidden(BOOL hidden) {
    // 保存成功后的统一 reload 会在主队列刷新，也覆盖外部修改与主开关。
    return hg999_writeBooleanPreference(hg999_hideSystemStatusBarKey, hidden);
}

// 首页四项独立保存，不继承旧全屏键；界面读原始值，Hook 读含主开关的有效值。
static NSString * const hg999_hideHomeAuthorDeclarationKey = @"hide_home_author_declaration";
static NSString * const hg999_hideHomeRankBannerKey = @"hide_home_rank_banner";
static NSString * const hg999_hideHomeSeriesBannerKey = @"hide_home_series_follow_banner";
static NSString * const hg999_hideHomeCircleEntryKey = @"hide_home_circle_entry";

BOOL hg999_isHideHomeAuthorDeclarationEnabled(void) {
    id value = [[HG999Config hg999_shared]
        hg999_valueForKey:hg999_hideHomeAuthorDeclarationKey defaultValue:@NO];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

BOOL hg999_hideHomeAuthorDeclarationEnabled(void) {
    return [[HG999Config hg999_shared] hg999_isEnabled] &&
        hg999_isHideHomeAuthorDeclarationEnabled();
}

BOOL hg999_setHideHomeAuthorDeclarationEnabled(BOOL enabled) {
    if (!hg999_writeBooleanPreference(hg999_hideHomeAuthorDeclarationKey, enabled)) {
        return NO;
    }
    hg999_refreshHomeElementVisibility();
    return YES;
}

BOOL hg999_isHideHomeRankBannerEnabled(void) {
    id value = [[HG999Config hg999_shared]
        hg999_valueForKey:hg999_hideHomeRankBannerKey defaultValue:@NO];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

BOOL hg999_hideHomeRankBannerEnabled(void) {
    return [[HG999Config hg999_shared] hg999_isEnabled] &&
        hg999_isHideHomeRankBannerEnabled();
}

BOOL hg999_setHideHomeRankBannerEnabled(BOOL enabled) {
    if (!hg999_writeBooleanPreference(hg999_hideHomeRankBannerKey, enabled)) {
        return NO;
    }
    hg999_refreshHomeElementVisibility();
    return YES;
}

BOOL hg999_isHideHomeSeriesBannerEnabled(void) {
    id value = [[HG999Config hg999_shared]
        hg999_valueForKey:hg999_hideHomeSeriesBannerKey defaultValue:@NO];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

BOOL hg999_hideHomeSeriesBannerEnabled(void) {
    return [[HG999Config hg999_shared] hg999_isEnabled] &&
        hg999_isHideHomeSeriesBannerEnabled();
}

BOOL hg999_setHideHomeSeriesBannerEnabled(BOOL enabled) {
    if (!hg999_writeBooleanPreference(hg999_hideHomeSeriesBannerKey, enabled)) {
        return NO;
    }
    hg999_refreshHomeElementVisibility();
    return YES;
}

BOOL hg999_isHideHomeCircleEntryEnabled(void) {
    id value = [[HG999Config hg999_shared]
        hg999_valueForKey:hg999_hideHomeCircleEntryKey defaultValue:@NO];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

BOOL hg999_hideHomeCircleEntryEnabled(void) {
    return [[HG999Config hg999_shared] hg999_isEnabled] &&
        hg999_isHideHomeCircleEntryEnabled();
}

BOOL hg999_setHideHomeCircleEntryEnabled(BOOL enabled) {
    if (!hg999_writeBooleanPreference(hg999_hideHomeCircleEntryKey, enabled)) {
        return NO;
    }
    hg999_refreshHomeElementVisibility();
    return YES;
}

// 按红果当前选中的标签页和样式参数重新应用原生底栏外观。
void hg999_refreshVideoTabBarAppearance(void) {
    void (^refresh)(void) = ^{
        SSTabBarController *controller = hg999_rootTabBarController();

        id tabModel = controller.settledBottomTabBarAppearanceTabModel;
        BOOL useVideoFeedStyle = controller.settledBottomTabBarAppearanceUseVideoFeedStyle;
        UIViewController *sourceViewController =
            controller.settledBottomTabBarAppearanceSourceViewController;
        if (tabModel) {
            [controller invalidateSettledBottomTabBarAppearanceCache];
            [controller settleBottomTabBarAppearanceWithTabModel:tabModel
                                             useVideoFeedStyle:useVideoFeedStyle
                                           sourceViewController:sourceViewController];
        } else {
            [controller resetCurrentBottomTabBackgroundColor];
        }
        [controller.customTabBar setNeedsLayout];
    };

    if ([NSThread isMainThread]) {
        refresh();
    } else {
        dispatch_async(dispatch_get_main_queue(), refresh);
    }
}
