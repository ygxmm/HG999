from pathlib import Path
import re
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
layout = (root / "Hooks/AxsHG999FullscreenLayout.xm").read_text(encoding="utf-8")


def function(signature, source=layout):
    start = source.find(signature)
    if start < 0:
        return ""
    opening = source.index("{", start)
    depth = 1
    for i in range(opening + 1, len(source)):
        depth += (source[i] == "{") - (source[i] == "}")
        if depth == 0:
            return source[start:i + 1]
    return ""


list_hook = layout.partition("%hook FQVShortVideoListViewController\n")[2].partition("%end")[0]
cell_hook = layout.partition("%hook FQVShortVideoPlayerCellView\n")[2].partition("%end")[0]
player_hook = layout.partition("%hook FQVPlayer\n")[2].partition("%end")[0]
appear = function("- (void)viewDidAppear:", list_hook)
owner = function("static BOOL axs_hg999_isActiveEpisodeCell(")
list_player = function("static FQVShortVideoListPlayer *axs_hg999_listPlayerForController(")
mounted_owner = function("static UIView *axs_hg999_mountedEpisodeCellForPlayer(")
player_layout = function("- (void)layoutSubviews", player_hook)
present_cell = function("static void axs_hg999_reconcilePlayerCellPresentation(")
apply = function("static void axs_hg999_applyEpisodeRenderGeometry(")
restore = function("static void axs_hg999_restoreEpisodeRenderGeometry(")
coordinate = function("static void axs_hg999_coordinateCellPlayerRender(")
home_gradient = function("static void axs_hg999_reconcileHomeBottomGradient(")
cell_layout = function("static void axs_hg999_reconcilePlayerCellLayout(")
policy = function("static CGRect axs_hg999_episodeSurfaceRect(")
corner_edge = function("static BOOL axs_hg999_episodeCornerAtOldEdge(")
gradient_edge = function("static BOOL axs_hg999_bottomGradientAtOldEdge(")
corner_source = function("static UIImageView *axs_hg999_episodeCorner(")
corner = function("static AxsHG999EpisodeCorner *axs_hg999_reconcileEpisodeCorner(")
gradient_source = function("static FQVShortVideoGradientLayerView *axs_hg999_cellBottomGradient(")
gradient = function("static AxsHG999BottomGradientFade *axs_hg999_reconcileBottomGradientFade(")
gradient_restore = function("static void axs_hg999_restoreBottomGradientFade(")
clear_binding = function("static void axs_hg999_clearPlayerRenderBinding(")
restore_geometry = function("static void axs_hg999_restorePlayerRenderGeometry(")
restore_policy = function("static BOOL axs_hg999_canRestoreEpisodeSurface(")
original_rect = function("static CGRect axs_hg999_originalPlayerRect(")
viewport = function("static void axs_hg999_updateVideoListViewport(")
ad_route = function("static UIViewController *axs_hg999_visibleShortVideoListForAdRefresh(\n    SSTabBarController *root) {")
ad_sync = function("static void axs_hg999_refreshShortVideoAdSectionsIfNeeded(\n    UIViewController *listController) {")
checks = {
    "导航栈顶分集列表及当前模型匹配才生效": all(x in owner for x in (
        "axs_hg999_rootNavigationHost", "FQVShortVideoListViewController",
        "context == listPlayer", "axs_hg999_listPlayerForController(list)",
        "currentVideoDataModel", "isEpisodeModel", "listVCContext", "isFullScreen", "cellView.window",
        "axs_hg999_videoModelIsPortrait", "isDescendantOfView:"))
        and all(x in list_player for x in (".listPlayer", "player.viewController == controller")),
    "首屏分集归属不等待控件挂载或依赖控件类型": bool(owner)
        and not any(token in owner for token in ("@selector(vPlayerControlView)", "ControlView", "control.superview")),
    "分集首次入窗和原生展示复用同一入口，不等待手势":
        all("axs_hg999_reconcilePlayerCellPresentation(" in function(selector, cell_hook)
            for selector in ("- (void)didMoveToWindow", "- (void)modelDidDisplay"))
        and all(token in present_cell for token in (
            "axs_hg999_playerRenderBinding", "axs_hg999_isActiveEpisodeCell",
            "axs_hg999_reconcilePlayerCellLayout"))
        and "axs_hg999_isVideoFullscreenEnabled()" in owner,
    "播放器先布局或旧绑定失效时，只认实际挂载的当前分集 cell":
        "%orig;" in player_layout and "axs_hg999_mountedEpisodeCellForPlayer(" in player_layout
        and player_layout.index("%orig;") < player_layout.index("axs_hg999_mountedEpisodeCellForPlayer(")
        and "axs_hg999_coordinateCellPlayerRender(owner, NO, YES)" in player_layout
        and all(token in mounted_owner for token in ("playerView.window", "playerView.superview",
            "ancestor = ancestor.superview", "axs_hg999_cellPlayer(ancestor) == playerView",
            "axs_hg999_cellMediaContainer(ancestor) == mediaContainer", "axs_hg999_isActiveEpisodeCell(ancestor)")),
    "只对变化的分集画面无动画写入，不同步强制布局或重启播放":
        "if (!CGRectEqualToRect(current, target))" in apply and "performWithoutAnimation" in apply
        and not any(token in apply for token in ("layoutIfNeeded", "dispatch_", "updatePlayerLayout")),
    "分集复用同一 binding，不调用首页控件布局": all(x in coordinate for x in (
        "axs_hg999_isActiveEpisodeCell", "axs_hg999_bindPlayerRender", "axs_hg999_applyEpisodeRenderGeometry"))
        and "axs_hg999_applyPlayerControlGeometry" not in coordinate,
    "只扩实际渲染面，不写外层、控件或背景": bool(apply)
        and "renderView.frame = target" in apply
        and not re.search(r"(?:backgroundColor|alpha|hidden|clipsToBounds|contentInset)\s*=", apply)
        and re.findall(r"\b(\w+)\.frame\s*=(?!=)", apply) == ["renderView"]
        and "TTPlayerView" in apply and "renderView.superview != playerView" in apply,
    "恢复核对 renderer、父层与 player binding 所有权": all(x in restore for x in (
        "axs_hg999_playerRenderBinding(cell) == binding", "[left isDescendantOfView:cell]", "[right isDescendantOfView:cell]",
        "axs_hg999_restoreEpisodeCorner",
        "state.surfaceOnly", "axs_hg999_canRestoreEpisodeSurface", "state.renderView"))
        and all(x in restore_policy for x in ("ownsBinding", "surfaceOnly", "sameRenderer", "sameSuperview")),
    "底角按已声明的两个 getter 及旧画面边界识别": bool(corner_edge)
        and all(x in corner_source for x in ("@selector(leftBottomCorRadiusImageView)", "@selector(rightBottomCorRadiusImageView)"))
        and all(x in corner for x in ("view.userInteractionEnabled", "isDescendantOfView:player", "axs_hg999_episodeCornerAtOldEdge"))
        and apply.count("axs_hg999_reconcileEpisodeCorner(") == 2,
    "只对旧底渐变应用自有淡出遮罩，不改原生色标或控件命中区域": bool(gradient_edge)
        and all(x in gradient_source for x in ("@selector(bottomGradientView)", "FQVShortVideoGradientLayerView", "view.superview == control"))
        and all(x in gradient for x in ("layer != view.layer", "if (layer.mask) return nil;",
                                        "mask.colors = @[opaque, opaque, clear]", "mask.locations = @[@0.0, @0.82, @1.0]",
                                        "layer.mask = mask", "setDisableActions:YES"))
        and re.findall(r"\b(\w+)\.frame\s*=(?!=)", gradient + corner) == ["mask"]
        and not re.search(r"\.(?:bounds|userInteractionEnabled|backgroundColor|hidden)\s*=(?!=)", gradient + corner)
        and not re.search(r"layer\.(?:colors|locations)\s*=(?!=)", gradient)
        and apply.count("axs_hg999_reconcileBottomGradientFade(") == 1
        and home_gradient.count("axs_hg999_reconcileBottomGradientFade(") == 1
        and layout.count("axs_hg999_reconcileBottomGradientFade(") == 3
        and "axs_hg999_reconcileEpisodeGradient(" not in layout,
    "退出只拆除仍由本次安装的遮罩，不覆盖原生新遮罩": all(x in gradient_restore for x in (
        "state.fadeMask", "!mask || layer.mask != mask", "layer.mask = nil"))
        and all("axs_hg999_clearBindingBottomGradient(binding)" in x for x in (clear_binding, restore_geometry))
        and re.search(r"if \(!mask \|\| layer.mask != mask\) return;[\s\S]*?layer.mask = nil", gradient_restore) is not None
        and "view.superview == state.parent && view.alpha == 0.0" in function("static void axs_hg999_restoreEpisodeCorner("),
    "首页色差只由已铺高的同卡底渐变参与处理": all(x in home_gradient for x in (
        "axs_hg999_fullscreenHomeListForCell(cellView)", "axs_hg999_savedNativeViewportHeight",
        "axs_hg999_playerRenderBinding(cellView) != binding",
        "axs_hg999_playerRenderBinding(binding.player) != binding",
        "axs_hg999_playerRenderBindingMatches(binding)", "binding.geometry.surfaceOnly",
        "axs_hg999_videoPlayerCellIsPortrait(cellView)", "TTPlayerView",
        "renderer.superview != player", "renderer.window != window",
        "CGRectEqualToRect(video, viewport)", "axs_hg999_cellBottomGradient",
        "axs_hg999_reconcileBottomGradientFade("))
        and not re.search(r"\.(?:frame|bounds|colors|locations|alpha|hidden|contentInset)\s*=(?!=)", home_gradient),
    "现有首页 cell 和播放器布局收尾均刷新同一旧边界淡出": (
        cell_layout.count("axs_hg999_reconcileHomeBottomGradient(") == 1
        and cell_layout.count("axs_hg999_reconcilePlayerCellControls(") == 1
        and cell_layout.index("axs_hg999_reconcilePlayerCellControls(") <
            cell_layout.index("axs_hg999_reconcileHomeBottomGradient(")
        and all(call in function("static void axs_hg999_reconcilePlayerCellControls(") for call in (
            "axs_hg999_applyPlayerControlGeometry(", "axs_hg999_restoreCellControlGeometry("))
        and "return;" not in cell_layout.split("axs_hg999_coordinateCellPlayerRender(cellView, NO, NO);", 1)[-1]
        and "if (playerLayoutCompleted) axs_hg999_reconcileHomeBottomGradient(binding);" in coordinate
        and coordinate.index("axs_hg999_applyBoundPlayerRenderGeometry(binding, playerLayoutCompleted)") <
            coordinate.index("axs_hg999_reconcileHomeBottomGradient(binding)")),
    "单一列表出现回调同步广告与 episode 画面": (
        appear.count("%orig") == 1 and appear.count("axs_hg999_refreshShortVideoAdSectionsIfNeeded(") == 1
        and "axs_hg999_visibleShortVideoListForAdRefresh(root) == listController" in appear
        and "axs_hg999_refreshVisiblePlayerRenderCells(listController)" in appear
        and "axs_hg999_refreshVideoFeedLayout()" in appear),
    "换集离窗回收及离页复用协调恢复": all(token in cell_hook for token in (
        "modelDidDisplay", "didMoveToWindow", "resetToRecycle",
        "axs_hg999_reconcilePlayerCellLayout")) and "viewDidDisappear" in list_hook,
    "episode/home mode 切换先恢复旧几何": "binding.geometry.surfaceOnly != episode" in coordinate
        and "axs_hg999_restorePlayerRenderGeometry(binding)" in coordinate,
    "关闭时跨标签仅恢复有快照且仍归插件所有的高度": all(token in viewport for token in (
        "activeFeedController ?:", "axs_hg999_nativeViewportHeightsKey",
        "axs_hg999_nativeViewportAppliedHeightsKey", "if (!isActiveList)",
        "!ownedHeight", "modelAtResize = isActiveList")),
    "广告按 top/selected 路由且商城只接受唯一可见子列表": all(token in ad_route for token in (
        "axs_hg999_rootNavigationHost", "axs_hg999_selectedTabTopController",
        "axs_hg999_uniqueVisibleShortVideoList", "axs_hg999_isVisibleShortVideoList"))
        and "isBottomFeedTab" not in ad_route and "viewControllers" not in ad_route
        and layout.count("static BOOL axs_hg999_isVisibleShortVideoList(") == 1,
    "缓存列表日后出现只补做必要广告 reload": all(token in ad_sync for token in (
        "shortVideoAdAppliedStateKey", "previous.boolValue == enabled",
        "axs_hg999_reloadShortVideoAdSectionsInList(listController)")),
    "设置刷新同时协调 episode 与首页缓存恢复": all(token in function(
        "void axs_hg999_refreshVideoFeedLayout(") for token in (
            "axs_hg999_activeEpisodeListController", "axs_hg999_retainedHomeFeedController(root)",
            "axs_hg999_updateVideoListViewport", "if (activeFeedController)")),
    "旧 inset 写入已移除，其他路径不得伸缩选集栏": "setContentInsetBottom:" not in layout,
}

for name, passed in checks.items():
    print("PASS" if passed else "FAIL", name)
if not all(checks.values()):
    raise SystemExit(1)

cc = shutil.which("cc")
if not cc:
    raise SystemExit("FAIL no host C compiler")
header = r'''#include <assert.h>
#include <math.h>
typedef double CGFloat;
typedef int BOOL;
typedef struct { struct { double x, y; } origin; struct { double width, height; } size; } CGRect;
static double CGRectGetMinY(CGRect r) { return r.origin.y; }
static double CGRectGetMaxY(CGRect r) { return r.origin.y + r.size.height; }
static int CGRectEqualToRect(CGRect a, CGRect b) {
    return a.origin.x == b.origin.x && a.origin.y == b.origin.y &&
        a.size.width == b.size.width && a.size.height == b.size.height;
}
'''
model = r'''
typedef struct {
    int bindingOwner, playerOwner, surfaceOnly, sameRenderer, sameSuperview;
    CGRect baseline, applied, current;
} EpisodeBinding;
static void restoreModel(EpisodeBinding *b) {
    BOOL ownsBinding = b->bindingOwner == b->playerOwner;
    if (axs_hg999_canRestoreEpisodeSurface(ownsBinding, b->surfaceOnly,
                                           b->sameRenderer, b->sameSuperview))
        b->current = axs_hg999_originalPlayerRect(b->baseline, b->applied, b->current);
}
int main(void) {
    CGRect native = {{0,0},{393,763}}, viewport = {{0,0},{393,852}};
    CGRect expanded = axs_hg999_episodeSurfaceRect(native, viewport);
    assert(expanded.size.height == 852 && expanded.origin.y == native.origin.y);
    assert(expanded.size.width == native.size.width);
    assert(axs_hg999_episodeSurfaceRect(expanded, viewport).size.height == 852);
    assert(axs_hg999_episodeSurfaceRect(native, (CGRect){{0,0},{393,700}}).size.height == 763);
    assert(axs_hg999_episodeSurfaceRect(native, (CGRect){{0,0},{852,393}}).size.height == 763);
    assert(axs_hg999_episodeSurfaceRect((CGRect){{0,270},{393,221}}, viewport).size.height == 221);
    assert(axs_hg999_episodeSurfaceRect((CGRect){{0,0},{393,0}}, viewport).size.height == 0);
    assert(axs_hg999_episodeCornerAtOldEdge((CGRect){{0,751},{12,12}}, native, 0));
    assert(axs_hg999_episodeCornerAtOldEdge((CGRect){{381,751},{12,12}}, native, 1));
    assert(!axs_hg999_episodeCornerAtOldEdge((CGRect){{381,751},{12,12}}, native, 0));
    assert(!axs_hg999_episodeCornerAtOldEdge((CGRect){{0,840},{12,12}}, native, 0));
    assert(!axs_hg999_episodeCornerAtOldEdge((CGRect){{0,0},{12,12}}, native, 0));
    assert(axs_hg999_bottomGradientAtOldEdge((CGRect){{0,483},{393,280}}, native, expanded));
    assert(!axs_hg999_bottomGradientAtOldEdge((CGRect){{0,483},{393,280}}, native, native));
    assert(!axs_hg999_bottomGradientAtOldEdge((CGRect){{0,0},{393,108}}, native, expanded));
    // Captured homepage case: the gradient stops at 762 while video reaches 852.
    CGRect homeNative = {{0,0},{393,762}}, homeShade = {{0,482},{393,280}};
    assert(axs_hg999_bottomGradientAtOldEdge(homeShade, homeNative, viewport));
    assert(!axs_hg999_bottomGradientAtOldEdge(homeShade, homeNative, homeNative));
    assert(!axs_hg999_bottomGradientAtOldEdge((CGRect){{0,572},{393,280}}, homeNative, viewport));
    assert(!axs_hg999_bottomGradientAtOldEdge((CGRect){{0,482},{300,280}}, homeNative, viewport));
    assert(!axs_hg999_bottomGradientAtOldEdge((CGRect){{0,488},{393,280}}, homeNative, viewport));
    EpisodeBinding b = {1,1,1,1,1,native,expanded,expanded};
    restoreModel(&b);
    assert(b.current.size.height == 763); // 정상关闭/换集恢复原高度
    b.current = expanded; b.playerOwner = 2;
    restoreModel(&b);
    assert(b.current.size.height == 852); // 旧 owner 不得覆盖新 owner 即使 frame 相同
    b.playerOwner = 1; b.current = (CGRect){{0,0},{393,900}};
    restoreModel(&b);
    assert(b.current.size.height == 900); // 原生晚写值不被回滚
    b.current = expanded; b.sameSuperview = 0;
    restoreModel(&b);
    assert(b.current.size.height == 852); // parent 换绑不回放旧 frame
    b.sameSuperview = 1; b.surfaceOnly = 0;
    restoreModel(&b);
    assert(b.current.size.height == 852); // mode 不符不走 surface restore
    return 0;
}
'''
policies = header + policy + corner_edge + gradient_edge + original_rect
code = policies + restore_policy + model
with tempfile.TemporaryDirectory(prefix="hg999-episode-") as temp:
    exe = str(Path(temp) / "episode")
    subprocess.run([cc, "-std=c11", "-Wall", "-Werror", "-x", "c", "-", "-lm", "-o", exe],
                   input=code, text=True, check=True)
    subprocess.run([exe], check=True)
    mutant = restore_policy.replace(
        "return ownsBinding && surfaceOnly && sameRenderer && sameSuperview;",
        "return surfaceOnly && sameRenderer && sameSuperview;")
    if mutant == restore_policy:
        raise SystemExit("FAIL mutation target not found")
    mutant_exe = str(Path(temp) / "episode-mutant")
    mutant_code = policies + mutant + model
    subprocess.run([cc, "-std=c11", "-Wall", "-Werror", "-x", "c", "-", "-lm", "-o", mutant_exe],
                   input=mutant_code, text=True, check=True)
    result = subprocess.run([mutant_exe], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if result.returncode == 0:
        raise SystemExit("FAIL owner-check mutation survived lifecycle assertions")
print("PASS production geometry and restore lifecycle; owner mutation killed")
