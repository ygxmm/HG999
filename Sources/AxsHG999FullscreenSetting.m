#import "AxsHG999Private.h"

static NSString * const axs_hg999_videoFullscreenEnabledKey =
    @"video_fullscreen_enabled";
static NSString * const axs_hg999_tabBarBackgroundTransparentKey =
    @"tab_bar_background_transparent";
static NSString * const axs_hg999_legacyVideoFullscreenKey =
    @"video_fullscreen_tab_bar_transparent";

// 新键未写入时回退旧合并键，升级后保留用户原来的两个效果。
static BOOL axs_hg999_booleanPreference(NSString *key) {
    AxsHG999Config *config = [AxsHG999Config axs_hg999_shared];
    id value = [config axs_hg999_valueForKey:key defaultValue:nil];
    if (!value) {
        value = [config axs_hg999_valueForKey:axs_hg999_legacyVideoFullscreenKey
                                  defaultValue:@NO];
    }
    return [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : NO;
}

BOOL axs_hg999_isVideoFullscreenEnabled(void) {
    return axs_hg999_booleanPreference(axs_hg999_videoFullscreenEnabledKey);
}

BOOL axs_hg999_isTabBarBackgroundTransparent(void) {
    return axs_hg999_booleanPreference(axs_hg999_tabBarBackgroundTransparentKey);
}

static BOOL axs_hg999_writeBooleanPreference(NSString *key, BOOL enabled) {
    NSError *error = nil;
    if (!axs_hg999_writePreference(key, @(enabled), &error)) {
        return NO;
    }
    [[AxsHG999Config axs_hg999_shared] axs_hg999_reload];
    return YES;
}

BOOL axs_hg999_setVideoFullscreenEnabled(BOOL enabled) {
    if (!axs_hg999_writeBooleanPreference(axs_hg999_videoFullscreenEnabledKey, enabled)) {
        return NO;
    }
    axs_hg999_refreshVideoFeedLayout();
    return YES;
}

BOOL axs_hg999_setTabBarBackgroundTransparent(BOOL enabled) {
    if (!axs_hg999_writeBooleanPreference(axs_hg999_tabBarBackgroundTransparentKey, enabled)) {
        return NO;
    }
    axs_hg999_refreshVideoTabBarAppearance();
    return YES;
}

// 与旧的全屏/透明合并键无关；每个原生 type 都有独立开关，默认全部显示。
static NSString *axs_hg999_tabBarItemHiddenKey(NSInteger itemType) {
    return [NSString stringWithFormat:@"tab_bar_item_hidden_%ld", (long)itemType];
}

BOOL axs_hg999_isTabBarItemHidden(NSInteger itemType) {
    id value = [[AxsHG999Config axs_hg999_shared]
        axs_hg999_valueForKey:axs_hg999_tabBarItemHiddenKey(itemType) defaultValue:@NO];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

BOOL axs_hg999_setTabBarItemHidden(NSInteger itemType, BOOL hidden) {
    if (!axs_hg999_writeBooleanPreference(axs_hg999_tabBarItemHiddenKey(itemType), hidden)) {
        return NO;
    }
    axs_hg999_refreshTabBarItems();
    return YES;
}

static NSString * const axs_hg999_filterShortVideoAdsKey = @"filter_short_video_ads";

BOOL axs_hg999_isShortVideoAdFilterEnabled(void) {
    id value = [[AxsHG999Config axs_hg999_shared]
        axs_hg999_valueForKey:axs_hg999_filterShortVideoAdsKey defaultValue:@NO];
    return [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : NO;
}

BOOL axs_hg999_setShortVideoAdFilterEnabled(BOOL enabled) {
    if (!axs_hg999_writeBooleanPreference(axs_hg999_filterShortVideoAdsKey, enabled)) {
        return NO;
    }
    axs_hg999_refreshShortVideoAdFilter();
    return YES;
}

static NSString * const axs_hg999_filterLiveKey = @"filter_live";

BOOL axs_hg999_isLiveFilterEnabled(void) {
    id value = [[AxsHG999Config axs_hg999_shared]
        axs_hg999_valueForKey:axs_hg999_filterLiveKey defaultValue:@NO];
    return [value isKindOfClass:[NSNumber class]] && [value boolValue];
}

BOOL axs_hg999_setLiveFilterEnabled(BOOL enabled) {
    return axs_hg999_writeBooleanPreference(axs_hg999_filterLiveKey, enabled);
}

static NSString * const axs_hg999_startupMuteEnabledKey = @"startup_mute_enabled";

BOOL axs_hg999_isStartupMuteEnabled(void) {
    id value = [[AxsHG999Config axs_hg999_shared]
        axs_hg999_valueForKey:axs_hg999_startupMuteEnabledKey defaultValue:@NO];
    return [value respondsToSelector:@selector(boolValue)] ? [value boolValue] : NO;
}

BOOL axs_hg999_setStartupMuteEnabled(BOOL enabled) {
    return axs_hg999_writeBooleanPreference(axs_hg999_startupMuteEnabledKey, enabled);
}

static NSString * const axs_hg999_blockDynamicIslandKey = @"block_dynamic_island";

BOOL axs_hg999_isDynamicIslandBlocked(void) {
    id value = [[AxsHG999Config axs_hg999_shared]
        axs_hg999_valueForKey:axs_hg999_blockDynamicIslandKey defaultValue:@NO];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

BOOL axs_hg999_setDynamicIslandBlocked(BOOL blocked) {
    return axs_hg999_writeBooleanPreference(axs_hg999_blockDynamicIslandKey, blocked);
}

static NSString * const axs_hg999_blockWelfarePendantKey = @"block_welfare_pendant";

BOOL axs_hg999_isWelfarePendantBlocked(void) {
    id value = [[AxsHG999Config axs_hg999_shared]
        axs_hg999_valueForKey:axs_hg999_blockWelfarePendantKey defaultValue:@NO];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

BOOL axs_hg999_setWelfarePendantBlocked(BOOL blocked) {
    return axs_hg999_writeBooleanPreference(axs_hg999_blockWelfarePendantKey, blocked);
}

static NSString * const axs_hg999_hideSystemStatusBarKey = @"hide_system_status_bar";

BOOL axs_hg999_isSystemStatusBarHidden(void) {
    id value = [[AxsHG999Config axs_hg999_shared]
        axs_hg999_valueForKey:axs_hg999_hideSystemStatusBarKey defaultValue:@NO];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

BOOL axs_hg999_setSystemStatusBarHidden(BOOL hidden) {
    // 保存成功后的统一 reload 会在主队列刷新，也覆盖外部修改与主开关。
    return axs_hg999_writeBooleanPreference(axs_hg999_hideSystemStatusBarKey, hidden);
}

// 首页三项独立保存，不继承旧全屏键；界面读原始值，Hook 读含主开关的有效值。
static NSString * const axs_hg999_hideHomeAuthorDeclarationKey = @"hide_home_author_declaration";
static NSString * const axs_hg999_hideHomeRankBannerKey = @"hide_home_rank_banner";
static NSString * const axs_hg999_hideHomeSeriesBannerKey = @"hide_home_series_follow_banner";

BOOL axs_hg999_isHideHomeAuthorDeclarationEnabled(void) {
    id value = [[AxsHG999Config axs_hg999_shared]
        axs_hg999_valueForKey:axs_hg999_hideHomeAuthorDeclarationKey defaultValue:@NO];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

BOOL axs_hg999_hideHomeAuthorDeclarationEnabled(void) {
    return [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] &&
        axs_hg999_isHideHomeAuthorDeclarationEnabled();
}

BOOL axs_hg999_setHideHomeAuthorDeclarationEnabled(BOOL enabled) {
    if (!axs_hg999_writeBooleanPreference(axs_hg999_hideHomeAuthorDeclarationKey, enabled)) {
        return NO;
    }
    axs_hg999_refreshHomeElementVisibility();
    return YES;
}

BOOL axs_hg999_isHideHomeRankBannerEnabled(void) {
    id value = [[AxsHG999Config axs_hg999_shared]
        axs_hg999_valueForKey:axs_hg999_hideHomeRankBannerKey defaultValue:@NO];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

BOOL axs_hg999_hideHomeRankBannerEnabled(void) {
    return [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] &&
        axs_hg999_isHideHomeRankBannerEnabled();
}

BOOL axs_hg999_setHideHomeRankBannerEnabled(BOOL enabled) {
    if (!axs_hg999_writeBooleanPreference(axs_hg999_hideHomeRankBannerKey, enabled)) {
        return NO;
    }
    axs_hg999_refreshHomeElementVisibility();
    return YES;
}

BOOL axs_hg999_isHideHomeSeriesBannerEnabled(void) {
    id value = [[AxsHG999Config axs_hg999_shared]
        axs_hg999_valueForKey:axs_hg999_hideHomeSeriesBannerKey defaultValue:@NO];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

BOOL axs_hg999_hideHomeSeriesBannerEnabled(void) {
    return [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] &&
        axs_hg999_isHideHomeSeriesBannerEnabled();
}

BOOL axs_hg999_setHideHomeSeriesBannerEnabled(BOOL enabled) {
    if (!axs_hg999_writeBooleanPreference(axs_hg999_hideHomeSeriesBannerKey, enabled)) {
        return NO;
    }
    axs_hg999_refreshHomeElementVisibility();
    return YES;
}

// 按红果当前选中的标签页和样式参数重新应用原生底栏外观。
void axs_hg999_refreshVideoTabBarAppearance(void) {
    void (^refresh)(void) = ^{
        SSTabBarController *controller = axs_hg999_rootTabBarController();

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
