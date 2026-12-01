from pathlib import Path
import re
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
layout = (root / "Hooks/AxsHG999FullscreenLayout.xm").read_text(encoding="utf-8")
setting = (root / "Sources/AxsHG999FullscreenSetting.m").read_text(encoding="utf-8")
page = (root / "Hooks/AxsHG999SettingsPage.xm").read_text(encoding="utf-8")
workflow = (root / ".github/workflows/build.yml").read_text(encoding="utf-8")
live_path = root / "Hooks/AxsHG999LiveFilter.xm"
live = live_path.read_text(encoding="utf-8") if live_path.is_file() else ""
native = (root / "Headers/AxsHG999NativeInterfaces.h").read_text(encoding="utf-8")
native_types = re.findall(r"(?m)^@interface\s+(\w+)\s*:", native)


def body(text, signature):
    start = text.find(signature)
    start = text.find("{", start) if start >= 0 else -1
    depth = 0
    for i in range(start, len(text)) if start >= 0 else ():
        depth += (text[i] == "{") - (text[i] == "}")
        if depth == 0:
            return text[start + 1:i]
    return ""


def hook(text, klass):
    return text.partition("%hook " + klass + "\n")[2].partition("%end")[0]


insert = hook(layout, "FQVShortVideoListPageSectionController")
feed = hook(live, "FQVShortVideoListFeedPageSectionController")
getter = body(setting, "BOOL axs_hg999_isLiveFilterEnabled(void)")
setter = body(setting, "BOOL axs_hg999_setLiveFilterEnabled(BOOL enabled)")
all_hooks = "\n".join(p.read_text(encoding="utf-8") for p in (root / "Hooks").glob("*.xm"))
checks = {
    "第四个独立开关默认关闭，关闭不读取旧全屏键": all((getter, setter)) and
        '"filter_live"' in setting and "defaultValue:@NO" in getter and
        "axs_hg999_booleanPreference(" not in getter and "过滤直播" in page and
        "axs_hg999_setLiveFilterEnabled(sender.isOn)" in page and
        "axs_hg999_isLiveFilterEnabled()" in page and
        all(x not in setter for x in ("refreshVideoFeedLayout", "refreshVideoTabBarAppearance", "refreshShortVideoAdFilter")),
    "广告展示入口保持原有逻辑，不用空直播分页":
        all_hooks.count("%hook FQVShortVideoListPageSectionController\n") == 1 and
        insert.count("%orig") == 1 and not feed and
        "return axs_hg999_isShortVideoAdInsertPage(self) ? 0 : originalCount;" in insert and
        "numberOfItems" not in live,
    "两种竖滑直播在原生建立分页之前过滤":
        "addInsertModel:(id)model afterVideoDataModel:(id)anchor" in
            hook(live, "SSShortVideoFeedLiveInsertManager") and
        "listModelArrayFromMixedDataModels:(id)models" in hook(live, "FQVShortVideoListViewModel") and
        all(x in live for x in ("SSShortVideoFeedLiveInsertModel", "FQVShortVideoListFeedPageModel",
            "SSShortVideoFeedLiveContentModel", "isFeedPageModel", "contentModel")) and
        "FQVShortVideoListViewController" not in live,
    "混合列表保留入场与在播锚点，只筛选展示副本":
        "axs_hg999_liveFilterMixedModels(self, native)" in hook(live, "FQVShortVideoListViewModel") and
        all(x in body(live, "static id axs_hg999_liveFilterMixedModels(") for x in
            ("viewModel.initialModel", "viewModel.listVCContext", "@selector(currentModel)",
             "context.currentModel", "model != entry", "model != active",
             "axs_hg999_liveFilterRemoveObjects")),
    "推荐网格和商城只处理已确认的直播卡片":
        "modelsWithUnlimitedCellViewData:" in hook(live, "SSVDLiveRoom2ColumnModel") and
        "axs_hg999_liveFilterTwoColumnRoom" in hook(live, "SSVDLiveRoom2ColumnModel") and
        "axs_hg999_liveFilterShopSection((FQDynamicCellSection *)section)" in hook(live, "FQDynamicCellSection") and
        all(x in live for x in ("SSBizShopLiveColumnCellData", "SSContainerColumnLiveSquare",
            "[section deleteCellDatasByCellIds:unique]", "[counts countForObject:key] == 1",
            "axs_hg999_liveFilterShopCellIdentifier(item)",
            "if (![key isKindOfClass:NSString.class] || key.length == 0) return;")) and
        'NSSelectorFromString(@"setDatas:")' not in live,
    "独立直播列表只过滤明确房间项，保留回放和原始数据":
        "axs_hg999_liveFilterObjectsForRoomList(self, adapter, nativeObjects)" in
            hook(live, "IESLiveSaaSFeedListViewModel") and
        all(x in live for x in ("IESLiveSaaSFeedRoomItem", "IESLiveSaaSFeedListViewController",
            "item.isLiveEnd", "!room.isReplay", "!room.replay",
            "axs_hg999_liveFilterRemoveObjects")),
    "我的页沿用两种原生直播模块显隐并按偏好刷新": all(
        "- (BOOL)isCanShowLiveFollowCell" in hook(live, klass) and
        hook(live, klass).count("%orig") == 1 and
        "axs_hg999_liveFilterShowProfileModule(self, original)" in hook(live, klass)
        for klass in ("SSMyUser621BaseViewController", "SSMyUser330CollectionViewController")) and
        "myUserLiveFollowCellShouldUpdate" in live,
    "搜索演员卡片使用显式直播模型，不过滤预约与普通剧集":
        "- (void)loadDramaData:(id)data" in hook(live, "SSSearchMainActorCollectionView") and
        "axs_hg999_liveFilterSearchDramaData(self, data)" in
            hook(live, "SSSearchMainActorCollectionView") and
        all(x in live for x in ("SSSearchMainActorCollectionViewModel", "item.isLiveRoomCard",
            "item.isSubscribeCard", "axs_hg999_searchLiveSourceKey")),
    "页面范围不依赖首页索引，未识别内容不改": bool(live) and
        all(x not in live for x in ("isBottomFeedTab", "selectedIndex", "setContentOffset",
            "removeDataModel", "removeVideoDataModel", "containsString:")) and
        not re.search(r"%hook (UICollectionView|IGListAdapter|UIView|UIViewController)\b", live),
    "已确认的适配器弱持有，偏好变更重新读取原生数据":
        all(x in live for x in ("weakToStrongObjectsMapTable", "AxsHG999PreferencesChanged",
            "reloadDataWithCompletion:", "[NSThread isMainThread]", "appliedEnabled",
            "dispatch_async(dispatch_get_main_queue()")),
    "搜索复用已发生时不回灌旧数据": all(x in live for x in (
        "displayedItems", "view.dramaList == source.displayedItems", "setModel:(id)model")),
    "所有私有类仅运行时精确查找且房间 ID ABI 分型":
        all(x not in live for x in ("NSSelectorFromString", "objc_msgSend")) and
        not any(re.search(rf"\b{name}\.class\b|\[\s*{name}\s+class\s*\]", live) for name in native_types) and
        all(x in live for x in ('objc_lookUpClass("SSLiveRoomModel")',
            'objc_lookUpClass("SSLiveRoomData")', 'objc_lookUpClass("SSLiveData")',
            "NSNumber *identifier = room.roomId", "long long identifier = 0")),
    "直播过滤回归接入原有 CI": "Tests/check_live_filter.py" in workflow,
}

policy = root / "Headers/AxsHG999LiveFilterPolicy.h"
checks["生产入口使用可单测的直播判定"] = policy.is_file() and live.count("axs_hg999_liveFilterShouldHide(") >= 2
for name, ok in checks.items():
    print("PASS" if ok else "FAIL", name)
if not all(checks.values()):
    raise SystemExit(1)

compiler = shutil.which("cc")
if not compiler:
    raise SystemExit("主机 cc 不可用，无法执行过滤策略回归")
harness = r'''
#include <assert.h>
#include "AxsHG999LiveFilterPolicy.h"

int main(void) {
    enum Kind { DRAMA, LIVE, AD, REPLAY, UNKNOWN, RESERVATION };
    const enum Kind input[] = { LIVE, DRAMA, LIVE, AD, REPLAY, UNKNOWN, RESERVATION, LIVE };
    const unsigned expected[][8] = {
        {0,1,2,3,4,5,6,7}, {0,1,2,4,5,6,7}, {1,3,4,5,6}, {1,4,5,6}
    };
    const unsigned counts[] = { 8, 7, 5, 4 };
    for (unsigned scenario = 0; scenario < 4; ++scenario) {
        bool filterAds = (scenario & 1) != 0;
        bool filterLive = (scenario & 2) != 0;
        unsigned shown = 0;
        for (unsigned item = 0; item < sizeof(input) / sizeof(*input); ++item) {
            // 广告开关仍由原有独立分页入口处理。
            bool hidden = axs_hg999_liveFilterShouldHide(filterLive, input[item] == LIVE) ||
                (filterAds && input[item] == AD);
            if (!hidden) {
                assert(shown < counts[scenario]);
                assert(expected[scenario][shown++] == item);
            }
        }
        assert(shown == counts[scenario]);
    }
    assert(!axs_hg999_liveFilterShouldHide(false, true));
    assert(axs_hg999_liveFilterShouldHide(true, true));
    assert(!axs_hg999_liveFilterShouldHide(false, true));
    return 0;
}
'''
with tempfile.TemporaryDirectory(prefix="hg999-live-policy-") as tmp:
    exe = Path(tmp) / "rules"
    subprocess.run([compiler, "-x", "c", "-std=c11", "-Werror", "-I", str(policy.parent),
                    "-o", str(exe), "-"], input=harness, text=True, check=True, timeout=30)
    subprocess.run([str(exe)], check=True, timeout=10)
print("PASS 生产规则：直播与广告四种组合、正常或未知项保留、关闭恢复原数量")
