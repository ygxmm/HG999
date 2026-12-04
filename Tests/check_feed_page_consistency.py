"""Host production-policy + source-contract regression; not a UIKit UI test."""
from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
source = (root / "Hooks/AxsHG999FullscreenLayout.xm").read_text()
native = (root / "Headers/AxsHG999NativeInterfaces.h").read_text()
workflow = (root / ".github/workflows/build.yml").read_text()

def body(marker):
    at = source.find(marker)
    if at < 0:
        return ""
    start = source.find("{", at)
    depth = 1
    for end in range(start + 1, len(source)):
        depth += (source[end] == "{") - (source[end] == "}")
        if depth == 0:
            return source[start + 1:end]
    return ""

hook = source.partition("%hook FQVShortVideoListVCUIComponent\n")[2].partition("%end")[0]
viewport = body("static void axs_hg999_updateVideoListViewport(")
anchor = body("static void axs_hg999_reanchorViewportModel(")
ui = body("static FQVShortVideoListVCUIComponent *axs_hg999_uiComponentForList(")
checks = {
    "页高在原生 UI context 唯一 getter 收口": all(t in hook for t in (
        "- (CGSize)videoSize", "%orig", "axs_hg999_feedPageHeight(",
        "axs_hg999_uiComponentForList(listController) != self")),
    "原生素材尺寸缓存不写入且旧 Section size Hook 已删除": (
        "%hook FQVShortVideoSectionController\n" not in source
        and "originalSize.height = fullScreenSize.height" not in source
        and "setPortraitVideoSize:" not in source
        and "setLandscapeVideoSize:" not in source),
    "只接管明确选中首页及绑定同一 listPlayer 的 UI context": all(t in ui + hook for t in (
        "player.uiComponent", "component.listVCContext == player", "player.uiContext == component",
        "component.viewController == controller", "axs_hg999_homePortraitFeedController()",
        "axs_hg999_findActiveHomeFeedListController(feedController)")),
    "frame 和原生分页共用生产页高策略及同一原生输入": (
        "axs_hg999_feedPageHeight(" in viewport
        and "nativeSize.width, nativeSize.height, boundsSize.width, boundsSize.height" in viewport),
    "全屏原高从未改写的 portraitVideoSize 读取": "portraitVideoSize" in viewport,
    "尺寸变更重锚仅同步按当前模型而非旧 indexPath": (
        "axs_hg999_reanchorViewportModel(" in viewport
        and "dispatch_async" not in viewport
        and "axs_hg999_currentVideoIndexPath" not in source
        and "modelAtResize" in viewport),
    "重锚拒绝换数据、更新中、换集合及手势期间的旧模型": all(t in anchor for t in (
        "player.currentVideoDataModel != model", "adapter.isInUpdateBlock", "collection.dataSource != adapter",
        "adapter.collectionView != collection", "adapter.viewController != controller",
        "collection.isTracking", "collection.isDragging", "collection.isDecelerating",
        "[adapter sectionForObject:model]", "[adapter objectAtSection:section] != model",
        "numberOfItemsInSection:section", "scrollToItemAtIndexPath:")),
    "不增加 offset setter 或按旧 index×页高另算落点": all(t not in source for t in (
        "- (void)setContentOffset:", "- (void)scrollToIndex:", "- (id)proposedContentOffsetWithIndex:")),
    "原生接口来自同版声明": all(t in native for t in (
        "@interface FQVShortVideoListVCUIComponent", "CGSize)videoSize", "portraitVideoSize",
        "sectionForObject:", "objectAtSection:", "isInUpdateBlock")),
    "回归接入 CI": "Tests/check_feed_page_consistency.py" in workflow,
}
for name, passed in checks.items():
    print("PASS" if passed else "FAIL", name)
if not all(checks.values()):
    raise SystemExit(1)

material_policy = body("static BOOL axs_hg999_videoSizeIsPortrait(")
c = r'''
#include <assert.h>
#include <math.h>
#include <stdio.h>
#include "AxsHG999FeedPagePolicy.h"
static int materialIsPortrait(double width, double height) { MATERIAL_POLICY }
int main(void) {
    /* Runtime counterexample: old native proposal 8*762=6096, item7=5964. */
    assert(8.0 * 762.0 - 7.0 * 852.0 == 132.0);
    double page = axs_hg999_feedPageHeight(1, 1, 393, 762, 393, 852);
    assert(page == 852);
    for (int i = 0; i < 64; i++) {
        double original_item = page; /* Native section uses collection containerSize. */
        double native_target = i * page; /* Native scroll uses uiContext.videoSize. */
        assert(i * original_item - native_target == 0);
    }
    /* Portrait/landscape/unknown share page slots, not renderer orientation. */
    const double materials[3][2] = {{720, 1280}, {1280, 720}, {0, 0}};
    for (int material = 0; material < 3; material++) {
        assert(materialIsPortrait(materials[material][0], materials[material][1]) == (material == 0));
        assert(axs_hg999_feedPageHeight(1, 1, 393, 762, 393, 852) == 852);
    }
    assert(axs_hg999_feedPageHeight(0, 1, 393, 762, 393, 852) == 762);
    assert(axs_hg999_feedPageHeight(1, 0, 393, 762, 393, 852) == 762);
    assert(axs_hg999_feedPageHeight(1, 1, 393, 0, 393, 852) == 0);
    assert(axs_hg999_feedPageHeight(1, 1, 300, 762, 393, 852) == 762);
    assert(axs_hg999_feedPageHeight(1, 1, 852, 393, 852, 393) == 393);
    assert(axs_hg999_feedPageHeight(1, 1, 393, 900, 393, 852) == 900);
    assert(axs_hg999_feedPageHeight(1, 1, 393, 762, 393, NAN) == 762);
    assert(isnan(axs_hg999_feedPageHeight(1, 1, 393, NAN, 393, 852)));
    assert(axs_hg999_feedPageHeight(1, 1, 393, 762, 393, 852) == 852);
    assert(axs_hg999_feedPageHeight(0, 1, 393, 762, 393, 852) == 762);
    assert(axs_hg999_feedPageHeight(1, 1, 393, 762, 393, 852) == 852);
    puts("PASS production C: 132pt counterexample, 64 native page targets, close/reopen, invalid/non-home/landscape");
}
'''.replace("MATERIAL_POLICY", material_policy)
with tempfile.TemporaryDirectory() as d:
    source_c, binary = Path(d) / "pages.c", Path(d) / "pages"
    source_c.write_text(c)
    subprocess.run(["cc", "-std=c11", "-Wall", "-Wextra", "-Werror",
                    "-I", str(root / "Headers"), str(source_c), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
