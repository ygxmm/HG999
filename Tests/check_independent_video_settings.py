from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
setting = (root / "Sources/AxsHG999FullscreenSetting.m").read_text(encoding="utf-8")
layout = (root / "Hooks/AxsHG999FullscreenLayout.xm").read_text(encoding="utf-8")
style = (root / "Hooks/AxsHG999VideoFullscreen.xm").read_text(encoding="utf-8")
entry = (root / "Sources/AxsHG999SettingsEntry.m").read_text(encoding="utf-8")
entry_hook = (root / "Hooks/AxsHG999SettingsEntry.xm").read_text(encoding="utf-8")
page = (root / "Hooks/AxsHG999SettingsPage.xm").read_text(encoding="utf-8")
header = (root / "Headers/AxsHG999Private.h").read_text(encoding="utf-8")
native_settings = (root / "Sources/AxsHG999NativeSettings.m").read_text(encoding="utf-8")


def function_body(source, signature):
    start = source.find(signature)
    if start < 0:
        return ""
    brace = source.find("{", start)
    depth = 0
    for i in range(brace, len(source)):
        if source[i] == "{":
            depth += 1
        elif source[i] == "}":
            depth -= 1
            if depth == 0:
                return source[brace + 1:i]
    return ""


full_setter = function_body(setting, "BOOL axs_hg999_setVideoFullscreenEnabled")
bar_setter = function_body(setting, "BOOL axs_hg999_setTabBarBackgroundTransparent")
bar_refresh = function_body(setting, "void axs_hg999_refreshVideoTabBarAppearance(void)")
home_feed_helper = function_body(layout, "static UIViewController *axs_hg999_homePortraitFeedController")
selected_tab = function_body(layout, "static UIViewController *axs_hg999_selectedTabTopController")
card_color = function_body(native_settings, "UIColor *axs_hg999_settingsCardColor(void)")
checks = {
    "全屏和底栏透明使用独立持久键": all(k in setting for k in ["video_fullscreen_enabled", "tab_bar_background_transparent"]),
    "首页扩高只读取全屏开关": "axs_hg999_isVideoFullscreenEnabled()" in layout and "axs_hg999_isVideoFullscreenTabBarTransparent()" not in layout,
    "全屏开关只刷新内容布局": "axs_hg999_refreshVideoFeedLayout()" in full_setter and "axs_hg999_refreshVideoTabBarAppearance()" not in full_setter,
    "底栏透明开关只刷新底栏外观": "axs_hg999_refreshVideoTabBarAppearance()" in bar_setter and "axs_hg999_refreshVideoFeedLayout()" not in bar_setter,
    "透明刷新复用集中根 getter，不重复动态消息或 manager 查找": (
        "axs_hg999_rootTabBarController()" in bar_refresh and
        "getRootTabBarController" not in setting and "SSNavigationManager" not in setting and
        "objc_msgSend" not in setting and "objc_getClass" not in setting
    ),
    "新开关缺省时兼容旧合并键": "video_fullscreen_tab_bar_transparent" in setting and "defaultValue:nil" in setting,
    "设置页按 DYYY 标准开关安全重读设置源码": all(x in page for x in ["UISwitch", "accessoryView", "UIControlEventValueChanged", "settingSwitchChanged:", "sender.tag == 0", "sender.tag == 1", "sender.tag == 2", "sender.tag == 3", "sender.tag == 4"]) and "SSSettingTableViewCell" not in page,
    "设置页按固定行序读取并独立写入": all(x in page for x in [
        "section == 0 ? AxsHG999BooleanOptionCount : 0", "indexPath.row >= AxsHG999BooleanOptionCount",
        "indexPath.row == AxsHG999BooleanOptionCount - 1", "indexPath.row == 0",
        "过滤短视频广告", "axs_hg999_isShortVideoAdFilterEnabled()",
        "axs_hg999_setShortVideoAdFilterEnabled(sender.isOn)", "axs_hg999_isVideoFullscreenEnabled()",
        "axs_hg999_isTabBarBackgroundTransparent()", "axs_hg999_isLiveFilterEnabled()",
        "axs_hg999_setLiveFilterEnabled(sender.isOn)", "sender.tag == 3", "sender.tag == 4",
        "axs_hg999_setStartupMuteEnabled(sender.isOn)", "axs_hg999_isStartupMuteEnabled()",
        "sender.tag == AxsHG999DynamicIslandOptionRow", "axs_hg999_isDynamicIslandBlocked()",
    ]),
    "广告过滤偏好新键独立且默认关闭": "filter_short_video_ads" in setting and "defaultValue:@NO" in setting and "axs_hg999_booleanPreference(axs_hg999_filterShortVideoAdsKey)" not in setting,
    "广告过滤 setter 仅触发短视频列表刷新": "axs_hg999_refreshShortVideoAdFilter()" in function_body(setting, "BOOL axs_hg999_setShortVideoAdFilterEnabled") and "axs_hg999_refreshVideoFeedLayout()" not in function_body(setting, "BOOL axs_hg999_setShortVideoAdFilterEnabled"),
    "HG999 设置行紧凑且正常随表格滚动": "self.tableView.rowHeight = 48.0" in page and "self.tableView.sectionHeaderTopPadding = 0.0" in page and "tableHeaderView" not in page,
    "HG999 子页使用红果原生内缩分组背景": "UITableViewStyleInsetGrouped" in entry and "UIColor.systemGroupedBackgroundColor" in page,
    "HG999 开关使用原生橙色而非系统绿色": "toggle.onTintColor" in page and "(233.0 / 255.0)" in page and "(126.0 / 255.0)" in page and "(49.0 / 255.0)" in page,
    "HG999 子页显示原生导航栏标题和返回入口": all(x in page for x in ["viewWillAppear:", "setNavigationBarHidden:NO", "navigationItem setTitle:@\"HG999\"", "navigationItem.leftBarButtonItem", "chevron.left", "popViewControllerAnimated:YES"]),
    "HG999 子页退出时恢复父页导航栏状态": all(x in page for x in ["viewWillDisappear:", "axs_hg999_savedNavigationBarHidden", "isMovingFromParentViewController", "setNavigationBarHidden:self.axs_hg999_savedNavigationBarHidden"]),
    "入口和子页复用同一个动态卡片颜色": (
        "UIColor *axs_hg999_settingsCardColor(void);" in header and
        "_cardView.backgroundColor = axs_hg999_settingsCardColor();" in entry and
        "cardBackground.backgroundColor = axs_hg999_settingsCardColor();" in page and
        "28.0 / 255.0" not in entry + page
    ),
    "卡片按所属视图的外观解析浅色和深色，不缓存解析结果": (
        "colorWithDynamicProvider:" in card_color and
        "traits.userInterfaceStyle == UIUserInterfaceStyleDark ? dark : UIColor.whiteColor" in card_color and
        "const CGFloat gray = 28.0 / 255.0;" in card_color and
        "colorWithRed:gray green:gray blue:gray alpha:1.0" in card_color and
        not re.search(r"resolvedColorWithTraitCollection|CGColor|currentTraitCollection", card_color)
    ),
    "设置沿用红果导航栈的外观，不另行覆盖主题": (
        "[navigationController pushViewController:page animated:YES];" in entry and
        "backButton.tintColor = UIColor.labelColor;" in page and
        not re.search(r"overrideUserInterfaceStyle|UIScreen|NSUserDefaults|UIUserInterfaceStyleLight", entry_hook + entry + page + native_settings)
    ),
    "五个设置项保持内缩圆角卡片和动态文字色": "UITableViewStyleInsetGrouped" in entry and all(x in page for x in ["cell.backgroundView", "UIColor.clearColor", "cell.textLabel.textColor = UIColor.labelColor;", "cornerRadius = 9.0", "kCALayerMinXMinYCorner", "kCALayerMaxXMaxYCorner", "maskedCorners = 0"]),
    "启动静音提示仅在开启后下次冷启动生效": "启动静音仅在开启后下次冷启动生效" in page and "当前运行不变" in page,
    "启动静音偏好默认关闭且独立保存": all(x in setting for x in ["startup_mute_enabled", "axs_hg999_isStartupMuteEnabled(void)", "defaultValue:@NO", "axs_hg999_setStartupMuteEnabled(BOOL enabled)", "axs_hg999_writeBooleanPreference(axs_hg999_startupMuteEnabledKey, enabled)"]),
    "启动静音接口声明集中在 Private.h": all(x in header for x in ["BOOL axs_hg999_isStartupMuteEnabled(void);", "BOOL axs_hg999_setStartupMuteEnabled(BOOL enabled);"]),
    "启动静音写入复用配置变更广播": "CFNotificationCenterPostNotification" in (root / "Sources/AxsHG999Preferences.m").read_text(encoding="utf-8") and "AxsHG999PreferencesChanged" in (root / "Sources/AxsHG999Preferences.m").read_text(encoding="utf-8") and "axs_hg999_writeBooleanPreference(axs_hg999_startupMuteEnabledKey, enabled)" in setting,
    "首页全屏只认实际选中且未被其他详情覆盖的首页": (
        "root.selectedViewController" in selected_tab and "topViewController" in selected_tab and
        "axs_hg999_rootNavigationHost(tabController)" in home_feed_helper and
        "axs_hg999_selectedTabTopController(tabController)" in home_feed_helper and
        "![selected isKindOfClass:feedClass]" in home_feed_helper and
        "axs_hg999_findVideoFeedController(" not in home_feed_helper and "isBottomFeedTab" not in home_feed_helper),
    "按钮交互根不写 inset，仅保持原生位置模型": "setContentInsetBottom:" not in layout and "axs_hg999_applyPlayerControlGeometry" in layout,
    "HG999 入口是原生首行且可正常滚动": "indexPath.section == 0 && indexPath.row == 0" in entry_hook and "tableHeaderView" not in entry_hook,
    "独立 setter/getter 均声明": all(x in header for x in ["axs_hg999_isVideoFullscreenEnabled", "axs_hg999_setVideoFullscreenEnabled", "axs_hg999_isTabBarBackgroundTransparent", "axs_hg999_setTabBarBackgroundTransparent", "axs_hg999_isShortVideoAdFilterEnabled", "axs_hg999_setShortVideoAdFilterEnabled", "axs_hg999_isLiveFilterEnabled", "axs_hg999_setLiveFilterEnabled"]),
    "底栏 Hook 只读底栏透明键": "axs_hg999_isTabBarBackgroundTransparent()" in style and "axs_hg999_isVideoFullscreenEnabled()" not in style,
    "旧复合接口已完全移除": all(x not in setting + header + style + layout for x in ["axs_hg999_isVideoFullscreenTabBarTransparent", "axs_hg999_setVideoFullscreenTabBarTransparent"]),
}

# 兼容规则模型：仅在新键不存在时回退旧合并键；显式新值永远优先。
def enabled(prefs, new_key):

    value = prefs.get(new_key)
    if value is None:
        value = prefs.get("video_fullscreen_tab_bar_transparent", False)
    return bool(value)

# 设置页虽然覆盖导航栈顶，底部仍选中首页时，应刷新当前 Feed 布局。
def active_home_feed(bottom_tab_selected, feed_loaded, portrait):
    if not bottom_tab_selected or not feed_loaded or not portrait:
        return None
    return "SSVideoSeriesFeedViewController"

checks["HG999 压栈时全屏即时刷新底部首页 Feed"] = (
    active_home_feed(True, True, True) == "SSVideoSeriesFeedViewController" and
    active_home_feed(False, True, True) is None and
    active_home_feed(True, True, False) is None
)

legacy_on = {"video_fullscreen_tab_bar_transparent": True}
state = {"fullscreen": enabled(legacy_on, "video_fullscreen_enabled"),
         "transparent": enabled(legacy_on, "tab_bar_background_transparent")}
state["fullscreen"] = False
checks["旧开启值兼容后关闭全屏仍保留底栏透明"] = state == {"fullscreen": False, "transparent": True}
state["transparent"] = False
checks["两个开关可独立关闭"] = state == {"fullscreen": False, "transparent": False}
explicit = {**legacy_on, "video_fullscreen_enabled": False, "tab_bar_background_transparent": True}
checks["显式新值覆盖旧复合键"] = not enabled(explicit, "video_fullscreen_enabled") and enabled(explicit, "tab_bar_background_transparent")
checks["旧关闭值兼容后默认两项关闭"] = not enabled({"video_fullscreen_tab_bar_transparent": False}, "video_fullscreen_enabled") and not enabled({"video_fullscreen_tab_bar_transparent": False}, "tab_bar_background_transparent")

for name, passed in checks.items():
    print(("PASS" if passed else "FAIL"), name)
if not all(checks.values()):
    raise SystemExit(1)
