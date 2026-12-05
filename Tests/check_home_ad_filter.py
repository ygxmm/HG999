from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
layout = (root / "Hooks/AxsHG999FullscreenLayout.xm").read_text(encoding="utf-8")
setting = (root / "Sources/AxsHG999FullscreenSetting.m").read_text(encoding="utf-8")
page = (root / "Hooks/AxsHG999SettingsPage.xm").read_text(encoding="utf-8")
header = (root / "Headers/AxsHG999Private.h").read_text(encoding="utf-8")
workflow = (root / ".github/workflows/build.yml").read_text(encoding="utf-8")


def body(source, signature):
    # 同名函数可能先被声明；分号不是函数体，不能跨过它找下一对花括号。
    definition = re.search(re.escape(signature) + r"[^;{}]*\{", source)
    if definition is None:
        return ""
    brace = definition.end() - 1
    depth = 0
    for i in range(brace, len(source)):
        if source[i] == "{":
            depth += 1
        elif source[i] == "}":
            depth -= 1
            if depth == 0:
                return source[brace + 1:i]
    return ""


predicate = body(layout, "static BOOL axs_hg999_isShortVideoAdInsertPage")
section_owner = body(layout, "static UIViewController *axs_hg999_listOwningSection")
reload_adapter = body(layout, "static BOOL axs_hg999_reloadShortVideoAdSectionsInList(")
section = layout.partition("%hook FQVShortVideoListPageSectionController")[2].partition("%end")[0]
refresh = body(layout, "void axs_hg999_refreshShortVideoAdFilter")
route = body(layout, "static UIViewController *axs_hg999_visibleShortVideoListForAdRefresh(")
selected_tab = body(layout, "static UIViewController *axs_hg999_selectedTabTopController(")
sync_list = body(layout, "static void axs_hg999_refreshShortVideoAdSectionsIfNeeded(")
setter = body(setting, "BOOL axs_hg999_setShortVideoAdFilterEnabled")
checks = {}
expected_window = body(layout, "static UIWindow *axs_hg999_expectedVideoWindow(")
visible_list = body(layout, "static BOOL axs_hg999_isVisibleShortVideoList(")
checks["广告刷新只接受宿主窗口，窗口未知或不匹配时跳过"] = (
    "root.navigationController.viewIfLoaded.window" in expected_window
    and "root.viewIfLoaded.window" in expected_window
    and not re.search(r"\b(?:UIApplication|keyWindow|connectedScenes)\b", expected_window)
    and "axs_hg999_expectedVideoWindow(root)" in visible_list
    and re.search(r"!window\s*\|\|\s*view\.window\s*!=\s*window\)\s*\{\s*return NO;", visible_list)
)
checks["显式广告标记只识别 BDAD 插入页"] = all(
    token in predicate for token in [
        "FQVShortVideoListPageModel", "isInsertPageModel", "SSShortVideoInsertModel",
        "BDADShortVideoAdMaterielData", "isEmpty", "axs_hg999_listOwningSection(section)"
    ]) and all(token in section_owner for token in (
        "collectionContext", "IGListAdapter", "viewController", "FQVShortVideoListViewController"))
checks["判定失败开放，普通插页不误删"] = (
    'isKindOfClass:objc_lookUpClass("BDADShortVideoAdMaterielData")' in predicate
    and "![material isEmpty]" in predicate and "return NO;" in predicate
)
checks["广告分页单点返回零，不删除任何数据模型"] = (
    "- (long long)numberOfItems" in section and "%orig" in section
    and "axs_hg999_isShortVideoAdInsertPage(self) ? 0 : originalCount" in section
    and "dataModels" not in section and "removeObject" not in section
)
checks["开关命名覆盖所有短视频广告且默认关闭"] = all(
    token in setting + page + header for token in [
        "filter_short_video_ads", "axs_hg999_isShortVideoAdFilterEnabled",
        "axs_hg999_setShortVideoAdFilterEnabled", "过滤短视频广告", "sender.tag == 2"
    ]
) and "defaultValue:@NO" in setting
checks["设置切换刷新当前页面短视频列表 adapter"] = (
    "axs_hg999_refreshShortVideoAdFilter()" in setter
    and "reloadDataWithCompletion:" in layout
    and "axs_hg999_refreshShortVideoAdSectionsIfNeeded(list)" in refresh
    and sync_list.count("axs_hg999_reloadShortVideoAdSectionsInList(listController)") == 1
)
checks["广告刷新仅操作列表原生持有且归属一致的 adapter"] = all(
    token in reload_adapter for token in (
        "scrollComponent", "scroll.collectionView != collection", "scroll.listAdapter",
        "adapter.viewController != listController", "[adapter collectionView] != collection"))
checks["广告刷新只从栈顶或真实选中页面定位可见列表"] = (
    "axs_hg999_visibleShortVideoListForAdRefresh(root)" in refresh
    and "axs_hg999_rootNavigationHost(root)" in route
    and "axs_hg999_selectedTabTopController(root)" in route
    and "root.selectedViewController" in selected_tab
    and "axs_hg999_findActiveHomeFeedListController(selected)" in route
    and "axs_hg999_isVisibleShortVideoList(" in route
    and "isBottomFeedTab" not in route + refresh
)
appear = body(layout.partition("%hook FQVShortVideoListViewController\n")[2].partition("%end")[0],
              "- (void)viewDidAppear:(BOOL)animated")
checks["列表重现时只在需要时刷新，开启和关闭均能重新查询"] = (
    appear.count("%orig;") == appear.count("axs_hg999_refreshShortVideoAdSectionsIfNeeded(") == 1
    and "axs_hg999_isShortVideoAdFilterEnabled()" in sync_list
    and "previous.boolValue == enabled" in sync_list
    and "!previous && !enabled" in sync_list
    and "@(enabled)" in sync_list and "listController.view.window" in sync_list
)
checks["过滤不改动 dataModels 数组"] = "dataModels" not in section and "removeObject" not in section
checks["新过滤回归加入 Rootless CI"] = "Tests/check_home_ad_filter.py" in workflow
home = (root / "Hooks/AxsHG999HomeElements.xm").read_text(encoding="utf-8")
reason_gate = body(home, "- (BOOL)shouldDisplayRcmdReasonView")
reason_match = body(home, "static BOOL axs_hg999_homeReasonMatchesFilters")
circle_tab = body(home, "static BOOL axs_hg999_homeHasCircleTab")
reason_refresh = body(home, "static void axs_hg999_refreshHomeElementOwner")
checks["红果圈推广由短视频广告开关接入推荐横条的原生显示入口"] = (
    home.count("- (BOOL)shouldDisplayRcmdReasonView") == 1 and reason_gate.count("%orig") == 1
    and "filterCircle = axs_hg999_isShortVideoAdFilterEnabled()" in reason_gate
    and "axs_hg999_homeElementContextIsSelected(owner.vcContext)" in reason_gate
    and "self.rcmdReasonModel, owner.videoDataModel, hideRank, filterCircle, hideSeries" in " ".join(reason_gate.split()))
checks["用同卡模型和圈子标签页区分普通演员资料入口"] = (
    'axs_hg999_homeReasonBelongsToCard(' in reason_match
    and '[host isEqualToString:@"guest_profile"] && axs_hg999_homeHasCircleTab(route)' in reason_match
    and 'axs_hg999_homeReasonMatchesEnabledFilter(model.recType, model.dataType' in reason_match
    and all(token in circle_tab for token in ('route.queryItems', '@"hightlight_tab_type"',
                                              'if (found || ![item.value isEqualToString:@"7"])')))
checks["圈子推广和榜单共享推荐条布局刷新及待恢复位"] = (
    "old & AxsHG999HomeReasonBit" in reason_refresh
    and "axs_hg999_isShortVideoAdFilterEnabled()" in reason_refresh
    and "axs_hg999_homeReasonMatchesFilters(reason.rcmdReasonModel, owner.videoDataModel, NO, filterCircle, hideSeries)"
    in " ".join(reason_refresh.split())
    and reason_refresh.count("[above refreshRcmdReasonView]") == 1
    and "axs_hg999_reload]" in body(setting, "static BOOL axs_hg999_writeBooleanPreference")
    and "axs_hg999_refreshHomeElementVisibility()" in (root / "Sources/AxsHG999Config.m").read_text())


def filtered(enabled, is_short_video_list, page_model, inserted, insert_class, material_class, empty):
    return (enabled and is_short_video_list and page_model and inserted and
            insert_class == "SSShortVideoInsertModel" and
            material_class == "BDADShortVideoAdMaterielData" and not empty)

checks["模型：所有页面中的 BDAD 插页开启时被过滤"] = filtered(
    True, True, True, True, "SSShortVideoInsertModel", "BDADShortVideoAdMaterielData", False)
checks["模型：广告开关关闭时保留插页"] = not filtered(
    False, True, True, True, "SSShortVideoInsertModel", "BDADShortVideoAdMaterielData", False)
checks["模型：普通视频和普通插页始终保留"] = not filtered(
    True, True, False, False, "OtherInsertModel", "OtherMaterial", False)
checks["模型：非 BDAD 插入模型不受影响"] = not filtered(
    True, True, True, True, "SSShortVideoInsertModel", "OtherMaterial", False)
checks["模型：空广告载荷 fail-open"] = not filtered(
    True, True, True, True, "SSShortVideoInsertModel", "BDADShortVideoAdMaterielData", True)
checks["模型：其他短视频页面的 BDAD 插页同样过滤"] = filtered(
    True, True, True, True, "SSShortVideoInsertModel", "BDADShortVideoAdMaterielData", False)
checks["模型：非短视频列表页面保持原行为"] = not filtered(
    True, False, True, True, "SSShortVideoInsertModel", "BDADShortVideoAdMaterielData", False)

for name, passed in checks.items():
    print(("PASS" if passed else "FAIL"), name)
if not all(checks.values()):
    raise SystemExit(1)
