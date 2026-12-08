#pragma once

#import "HG999NativeInterfaces.h"
#import "HG999SystemStatusBarPolicy.h"

// 插件自身的类、配置和模块入口；红果接口只在集中头中声明。
@interface HG999Config : NSObject
+ (instancetype)hg999_shared;
- (BOOL)hg999_isEnabled;
- (id)hg999_valueForKey:(NSString *)key defaultValue:(id)defaultValue;
- (void)hg999_reload;
@end

FOUNDATION_EXPORT NSString * const HG999PreferencesDomain;
FOUNDATION_EXPORT NSString * const HG999PreferencesChanged;

#if defined(__cplusplus)
extern "C" {
#endif

NSString *hg999_preferencesPath(void);
NSDictionary *hg999_readPreferences(void);
BOOL hg999_writePreference(NSString *key, id value, NSError **error);
#if defined(__cplusplus)
}
#endif

// 仅通过运行时查找创建红果私有设置行，避免生成私有类链接符号。
#if defined(__cplusplus)
extern "C" {
#endif
UITableViewCell *hg999_dequeueNativeSettingCell(UITableView *tableView,
                                                     NSString *reuseIdentifier);
UIColor *hg999_settingsCardColor(void);
NSString *hg999_packageVersion(void);
void hg999_showAboutDialog(UIViewController *presenter, BOOL showLicense);
#if defined(__cplusplus)
}
#endif

@interface HG999SettingsViewController : UITableViewController
@end

// 共用既有导航/返回行为，也保持现有全屏模块对 HG999 设置页的识别。
@interface HG999TabBarSettingsViewController : HG999SettingsViewController
@end

@interface HG999TopBarSettingsViewController : HG999TabBarSettingsViewController
@end

@interface HG999HomeSettingsViewController : HG999SettingsViewController
@end

#if defined(__cplusplus)
extern "C" {
#endif

// 原始配置供设置页回显；不带 is 的有效函数同时检查插件主开关。
BOOL hg999_isHideHomeAuthorDeclarationEnabled(void);
BOOL hg999_hideHomeAuthorDeclarationEnabled(void);
BOOL hg999_setHideHomeAuthorDeclarationEnabled(BOOL enabled);
BOOL hg999_isHideHomeRankBannerEnabled(void);
BOOL hg999_hideHomeRankBannerEnabled(void);
BOOL hg999_setHideHomeRankBannerEnabled(BOOL enabled);
BOOL hg999_isHideHomeSeriesBannerEnabled(void);
BOOL hg999_hideHomeSeriesBannerEnabled(void);
BOOL hg999_setHideHomeSeriesBannerEnabled(BOOL enabled);
BOOL hg999_isHideHomeCircleEntryEnabled(void);
BOOL hg999_hideHomeCircleEntryEnabled(void);
BOOL hg999_setHideHomeCircleEntryEnabled(BOOL enabled);
void hg999_refreshHomeElementVisibility(void);
// 共用既有首页选中列表归属，不依赖全屏开关。
BOOL hg999_homeElementContextIsSelected(id context);

BOOL hg999_isVideoFullscreenEnabled(void);
BOOL hg999_setVideoFullscreenEnabled(BOOL enabled);
BOOL hg999_isTabBarBackgroundTransparent(void);
BOOL hg999_setTabBarBackgroundTransparent(BOOL enabled);
// 用原生 SSTabBarButtonItem.type 持久化，不依赖按钮下标或本地化文案。
void hg999_refreshTabBarItems(void);
BOOL hg999_isTabBarItemHidden(NSInteger itemType);
BOOL hg999_setTabBarItemHidden(NSInteger itemType, BOOL hidden);
NSArray<NSDictionary *> *hg999_tabBarItemOptions(void);
void hg999_prepareTabBarItemsForRebuild(SSTabBar *tabBar);
void hg999_applyTabBarItems(SSTabBar *tabBar);
NSArray<NSDictionary *> *hg999_topBarItemOptions(void);
BOOL hg999_isTopBarItemHidden(NSInteger itemType);
BOOL hg999_canChangeTopBarItem(NSInteger itemType);
BOOL hg999_setTopBarItemHidden(NSInteger itemType, BOOL hidden);
BOOL hg999_isShortVideoAdFilterEnabled(void);
BOOL hg999_setShortVideoAdFilterEnabled(BOOL enabled);
void hg999_refreshShortVideoAdFilter(void);
BOOL hg999_isLiveFilterEnabled(void);
BOOL hg999_setLiveFilterEnabled(BOOL enabled);
BOOL hg999_isStartupMuteEnabled(void);
BOOL hg999_setStartupMuteEnabled(BOOL enabled);
BOOL hg999_isDynamicIslandBlocked(void);
BOOL hg999_setDynamicIslandBlocked(BOOL blocked);
BOOL hg999_isWelfarePendantBlocked(void);
BOOL hg999_setWelfarePendantBlocked(BOOL blocked);
BOOL hg999_isSystemStatusBarHidden(void);
BOOL hg999_setSystemStatusBarHidden(BOOL hidden);
void hg999_refreshSystemStatusBar(void);
void hg999_refreshVideoTabBarAppearance(void);
void hg999_refreshLivePreviewControls(void);
void hg999_refreshVideoFeedLayout(void);
void hg999_reconcileHomeControlsOnRootAppearance(SSTabBarController *root);

// 由设置入口模块创建原生风格单元格并打开 HG999 一级页面。
UITableViewCell *hg999_createSettingsEntryCell(SSSettingViewController *controller,
                                                   UITableView *tableView);
#if defined(__cplusplus)
}
#endif
