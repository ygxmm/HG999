#import <objc/message.h>
#import <objc/runtime.h>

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

// 按红果当前选中的标签页和样式参数重新应用原生底栏外观。
void axs_hg999_refreshVideoTabBarAppearance(void) {
    void (^refresh)(void) = ^{
        Class managerClass = objc_getClass("SSNavigationManager");
        if (!managerClass) {
            return;
        }
        SSTabBarController *controller = ((id (*)(id, SEL))objc_msgSend)(
            managerClass, @selector(getRootTabBarController));
        if (!controller) {
            return;
        }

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

// 用红果原生开关 cell 统一绑定独立持久键和写入失败回滚。
typedef BOOL (*AxsHG999BooleanSetter)(BOOL enabled);

static UITableViewCell *axs_hg999_createBooleanOptionCell(
    UITableView *tableView, NSString *reuseIdentifier, NSString *title,
    BOOL enabled, AxsHG999BooleanSetter setter, BOOL topCorner, BOOL bottomCorner) {
    SSSettingTableViewCell *cell = (SSSettingTableViewCell *)
        axs_hg999_dequeueNativeSettingCell(tableView, reuseIdentifier);
    if (!cell) {
        return [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                     reuseIdentifier:reuseIdentifier];
    }

    cell.titleStr = title;
    cell.shouldShowRightArrow = NO;
    cell.shouldShowRightSwitch = YES;
    cell.rightSwitchInteractionEnabled = YES;
    cell.rightSwitchOn = enabled;
    cell.shouldShowTopCorner = topCorner;
    cell.shouldShowBottomCorner = bottomCorner;

    __weak SSSettingTableViewCell *weakCell = cell;
    cell.switchChangedCallback = [^(BOOL nextValue) {
        if (!setter(nextValue)) {
            __strong SSSettingTableViewCell *strongCell = weakCell;
            strongCell.rightSwitchOn = !nextValue;
        }
    } copy];
    return cell;
}

UITableViewCell *axs_hg999_createVideoFullscreenOptionCell(UITableView *tableView,
                                                            BOOL topCorner,
                                                            BOOL bottomCorner) {
    return axs_hg999_createBooleanOptionCell(
        tableView, @"AxsHG999.videoFullscreen", @"视频全屏播放",
        axs_hg999_isVideoFullscreenEnabled(), axs_hg999_setVideoFullscreenEnabled,
        topCorner, bottomCorner);
}

UITableViewCell *axs_hg999_createTabBarTransparencyOptionCell(UITableView *tableView,
                                                               BOOL topCorner,
                                                               BOOL bottomCorner) {
    return axs_hg999_createBooleanOptionCell(
        tableView, @"AxsHG999.tabBarTransparency", @"底栏背景透明",
        axs_hg999_isTabBarBackgroundTransparent(), axs_hg999_setTabBarBackgroundTransparent,
        topCorner, bottomCorner);
}
