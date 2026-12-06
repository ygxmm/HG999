#pragma once

#import "AxsHG999NativeInterfaces.h"
#import "AxsHG999SystemStatusBarPolicy.h"

// 插件自身的类、配置和模块入口；红果接口只在集中头中声明。
@interface AxsHG999Config : NSObject
+ (instancetype)axs_hg999_shared;
- (BOOL)axs_hg999_isEnabled;
- (id)axs_hg999_valueForKey:(NSString *)key defaultValue:(id)defaultValue;
- (void)axs_hg999_reload;
@end

FOUNDATION_EXPORT NSString * const AxsHG999PreferencesDomain;
FOUNDATION_EXPORT NSString * const AxsHG999PreferencesChanged;

#if defined(__cplusplus)
extern "C" {
#endif

NSString *axs_hg999_preferencesPath(void);
NSDictionary *axs_hg999_readPreferences(void);
BOOL axs_hg999_writePreference(NSString *key, id value, NSError **error);
#if defined(__cplusplus)
}
#endif

// 仅通过运行时查找创建红果私有设置行，避免生成私有类链接符号。
#if defined(__cplusplus)
extern "C" {
#endif
UITableViewCell *axs_hg999_dequeueNativeSettingCell(UITableView *tableView,
                                                     NSString *reuseIdentifier);
UIColor *axs_hg999_settingsCardColor(void);
NSString *axs_hg999_packageVersion(void);
void axs_hg999_showAboutDialog(UIViewController *presenter, BOOL showLicense);
#if defined(__cplusplus)
}
#endif

@interface AxsHG999SettingsViewController : UITableViewController
@end

// 共用既有导航/返回行为，也保持现有全屏模块对 HG999 设置页的识别。
@interface AxsHG999TabBarSettingsViewController : AxsHG999SettingsViewController
@end

@interface AxsHG999TopBarSettingsViewController : AxsHG999TabBarSettingsViewController
@end

@interface AxsHG999HomeSettingsViewController : AxsHG999SettingsViewController
@end

#if defined(__cplusplus)
extern "C" {
#endif

// 原始配置供设置页回显；不带 is 的有效函数同时检查插件主开关。
BOOL axs_hg999_isHideHomeAuthorDeclarationEnabled(void);
BOOL axs_hg999_hideHomeAuthorDeclarationEnabled(void);
BOOL axs_hg999_setHideHomeAuthorDeclarationEnabled(BOOL enabled);
BOOL axs_hg999_isHideHomeRankBannerEnabled(void);
BOOL axs_hg999_hideHomeRankBannerEnabled(void);
BOOL axs_hg999_setHideHomeRankBannerEnabled(BOOL enabled);
BOOL axs_hg999_isHideHomeSeriesBannerEnabled(void);
BOOL axs_hg999_hideHomeSeriesBannerEnabled(void);
BOOL axs_hg999_setHideHomeSeriesBannerEnabled(BOOL enabled);
void axs_hg999_refreshHomeElementVisibility(void);
// 共用既有首页选中列表归属，不依赖全屏开关。
BOOL axs_hg999_homeElementContextIsSelected(id context);

BOOL axs_hg999_isVideoFullscreenEnabled(void);
BOOL axs_hg999_setVideoFullscreenEnabled(BOOL enabled);
BOOL axs_hg999_isTabBarBackgroundTransparent(void);
BOOL axs_hg999_setTabBarBackgroundTransparent(BOOL enabled);
// 用原生 SSTabBarButtonItem.type 持久化，不依赖按钮下标或本地化文案。
void axs_hg999_refreshTabBarItems(void);
BOOL axs_hg999_isTabBarItemHidden(NSInteger itemType);
BOOL axs_hg999_setTabBarItemHidden(NSInteger itemType, BOOL hidden);
NSArray<NSDictionary *> *axs_hg999_tabBarItemOptions(void);
void axs_hg999_prepareTabBarItemsForRebuild(SSTabBar *tabBar);
void axs_hg999_applyTabBarItems(SSTabBar *tabBar);
NSArray<NSDictionary *> *axs_hg999_topBarItemOptions(void);
BOOL axs_hg999_isTopBarItemHidden(NSInteger itemType);
BOOL axs_hg999_canChangeTopBarItem(NSInteger itemType);
BOOL axs_hg999_setTopBarItemHidden(NSInteger itemType, BOOL hidden);
BOOL axs_hg999_isShortVideoAdFilterEnabled(void);
BOOL axs_hg999_setShortVideoAdFilterEnabled(BOOL enabled);
void axs_hg999_refreshShortVideoAdFilter(void);
BOOL axs_hg999_isLiveFilterEnabled(void);
BOOL axs_hg999_setLiveFilterEnabled(BOOL enabled);
BOOL axs_hg999_isStartupMuteEnabled(void);
BOOL axs_hg999_setStartupMuteEnabled(BOOL enabled);
BOOL axs_hg999_isDynamicIslandBlocked(void);
BOOL axs_hg999_setDynamicIslandBlocked(BOOL blocked);
BOOL axs_hg999_isWelfarePendantBlocked(void);
BOOL axs_hg999_setWelfarePendantBlocked(BOOL blocked);
BOOL axs_hg999_isSystemStatusBarHidden(void);
BOOL axs_hg999_setSystemStatusBarHidden(BOOL hidden);
void axs_hg999_refreshSystemStatusBar(void);
void axs_hg999_refreshVideoTabBarAppearance(void);
void axs_hg999_refreshLivePreviewControls(void);
void axs_hg999_refreshVideoFeedLayout(void);

// 由设置入口模块创建原生风格单元格并打开 HG999 一级页面。
UITableViewCell *axs_hg999_createSettingsEntryCell(SSSettingViewController *controller,
                                                   UITableView *tableView);
#if defined(__cplusplus)
}
#endif
