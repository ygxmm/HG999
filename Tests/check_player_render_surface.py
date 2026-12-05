from pathlib import Path
import re
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
layout = (root / "Hooks/AxsHG999FullscreenLayout.xm").read_text(encoding="utf-8")


def body(signature, source=layout):
    start = source.find(signature)
    if start < 0:
        return ""
    start = source.index("{", start)
    depth = 1
    for i in range(start + 1, len(source)):
        depth += (source[i] == "{") - (source[i] == "}")
        if depth == 0:
            return source[start + 1:i]
    return ""


def ordered(source, *patterns):
    positions = [source.find(pattern) for pattern in patterns]
    return all(i >= 0 for i in positions) and positions == sorted(set(positions))


player_hook = layout.partition("%hook FQVShortVideoPlayerCellView\n")[2].partition("%end")[0]
apply = body("static void axs_hg999_applyBoundPlayerRenderGeometry(")
restore = body("static void axs_hg999_restorePlayerRenderGeometry(")
recycle = body("- (void)resetToRecycle", player_hook)
cell_layout = body("- (void)layoutSubviews", player_hook)
cell_controls = body("static void axs_hg999_reconcilePlayerCellControls(")
cell_reconcile = body("static void axs_hg999_reconcilePlayerCellLayout(").replace(
    "axs_hg999_reconcilePlayerCellControls(cellView);", cell_controls)
native_player_hook = layout.partition("%hook FQVPlayer\n")[2].partition("%end")[0]
native_layout = body("- (void)layoutSubviews", native_player_hook)
coordinate = body("static void axs_hg999_coordinateCellPlayerRender(")
binding_helper = body("static AxsHG999PlayerRenderBinding *axs_hg999_bindPlayerRender(")
surface_match = body("static BOOL axs_hg999_playerRenderSurfaceMatches(")
apply_control = body("static void axs_hg999_applyPlayerControlGeometry(")
restore_control = body("static void axs_hg999_restoreCellControlGeometry(")
render_policy = body("static CGRect axs_hg999_fullscreenRenderRect(")
control_policy = body("static CGRect axs_hg999_playerControlRect(")
restore_policy = body("static BOOL axs_hg999_shouldRestorePlayerControlRect(")
landscape_policy = body("static CGFloat axs_hg999_landscapeControlHeightLimit(")
landscape_route = body("static CGFloat axs_hg999_homeLandscapeControlHeight(")
owned_control = body("static BOOL axs_hg999_ownsPlayerControlFrame(")
policy = body("static CGRect axs_hg999_originalPlayerRect(")
scope = body("static UIViewController *axs_hg999_fullscreenHomeListForCell(")
native_height = body("static CGFloat axs_hg999_savedNativeViewportHeight(")
refresh = body("void axs_hg999_refreshVideoFeedLayout(")
viewport = body("static void axs_hg999_updateVideoListViewport(")

# ObjC 接线只能静态核对；随后用主机 C 编译器执行生产源码中的几何归属规则。
checks = {
    "原生播放器完成 layout 后与 cell 共用协调入口":
        ordered(native_layout, "%orig", "axs_hg999_playerRenderBinding(", "axs_hg999_coordinateCellPlayerRender(owner, NO, YES)")
        and ordered(cell_layout, "%orig", "axs_hg999_reconcilePlayerCellLayout((UIView *)self)")
        and "axs_hg999_coordinateCellPlayerRender(cellView, NO, NO)" in cell_reconcile,
    "先安装弱 owner/player 绑定，再查询可能尚未挂载的渲染表面":
        ordered(coordinate, "axs_hg999_bindPlayerRender(cellView, mediaContainer, playerView)",
                "axs_hg999_applyBoundPlayerRenderGeometry(binding, playerLayoutCompleted)")
        and ordered(apply, "axs_hg999_playerContainer(playerView)", "axs_hg999_playerSurface(playerView)"),
    "完全匹配时不创建可选几何快照但保留弱归属":
        ordered(apply, "if (!needsChange && !state)", "state = [AxsHG999PlayerRenderGeometry new]",
                "if (!needsChange)", "mediaContainer.frame = cellView.bounds")
        and "objc_setAssociatedObject(cellView, &axs_hg999_playerRenderBindingKey" in binding_helper,
    "先读取六项原生几何再调整外层": ordered(apply, "AxsHG999PlayerRects current", "state.baseline = current", "mediaContainer.frame = cellView.bounds"),
    "先同步缓存，再让实际视频容器与渲染视图布局": ordered(
        apply, "axs_hg999_writePlayerCaches(", "[(FQVPlayer *)playerView updatePlayerLayout]",
        "containerView.frame = targetFrame", "[containerView layoutIfNeeded]", "[renderView layoutIfNeeded]"),
    "post-layout协调不重复触发原生播放器更新": ordered(
        apply, "if (!playerLayoutCompleted)", "[(FQVPlayer *)playerView updatePlayerLayout]",
        "containerView.frame = targetFrame"),
    "弱绑定区分owner/player，几何快照弱持有surface且双向关联": all(
        token in layout for token in ["weak) UIView *owner", "weak) UIView *player",
                                      "weak) UIView *mediaContainer", "weak) UIView *containerView", "weak) UIView *renderView"])
        and all(f"objc_setAssociatedObject({obj}, &axs_hg999_playerRenderBindingKey" in binding_helper
                for obj in ("cellView", "playerView")),
    "surface脱离时仅恢复仍关联player的私有缓存，旧owner frame按身份跳过": ordered(
        restore, "binding.geometry = nil", "axs_hg999_playerRenderBinding(playerView) != binding",
        "axs_hg999_playerCacheSelectorsAvailable(playerView)", "axs_hg999_writePlayerCaches(",
        "axs_hg999_playerRenderBinding(owner) != binding", "axs_hg999_restorePlayerRenderFrame(binding.mediaContainer")
        and "axs_hg999_playerRenderSurfaceMatches(state, containerView, renderView)" in restore,
    "退役时在清双向owner/player关联前恢复其仍拥有的缓存": ordered(
        body("static void axs_hg999_retirePlayerRenderBinding(",layout),
        "if (ownsPlayer)", "axs_hg999_restorePlayerRenderGeometry(binding)",
        "if (!keepRecyclingBinding)", "axs_hg999_clearPlayerRenderBinding(binding)"),
    "恢复核对当前owner与surface身份及父视图，避免旧快照跨绑定":
        "axs_hg999_playerRenderBindingMatches(binding)" in restore
        and "axs_hg999_playerRenderSurfaceMatches(state, containerView, renderView)" in restore
        and "containerView.superview == state.containerSuperview" in surface_match
        and "renderView.superview == state.renderSuperview" in surface_match
        and "axs_hg999_originalPlayerRect(" in restore,
    "回收统一协调恢复、原生拆卸期间阻断并最终清旧关联": ordered(
        recycle, "axs_hg999_coordinateCellPlayerRender(cellView, YES, NO)",
        "axs_hg999_restoreCellControlGeometry(cellView)", "%orig",
        "axs_hg999_clearPlayerRenderBinding(recyclingBinding)"),
    "两个分类并存时，画面和交互根使用同一个实际选中列表": all(
        "axs_hg999_fullscreenHomeListForCell(cellView)" in method
        for method in (cell_reconcile, coordinate))
        and "axs_hg999_findHomeFeedListController" not in cell_reconcile
        and "axs_hg999_findActiveHomeFeedListController(" in scope
        and "[cellView isDescendantOfView:listController.view]" in scope,
    "画面只扩竖屏；横屏与未知方向不进入扩画面路径": all(
        token in scope for token in ["axs_hg999_isEnabled", "axs_hg999_isVideoFullscreenEnabled",
                                    "axs_hg999_homePortraitFeedController"])
        and "axs_hg999_videoPlayerCellIsPortrait" not in scope
        and re.search(r"axs_hg999_fullscreenHomeListForCell\(cellView\)\s*&&\s*axs_hg999_videoPlayerCellIsPortrait\(cellView\)", coordinate) is not None,
    "横屏控件只在原生同窗底栏和当前卡片归属都确认时限高": bool(landscape_policy)
        and all(token in landscape_route for token in (
            "cell.listVCContext", "listPlayer.currentVideoDataModel", "[listPlayer isFullScreen]",
            "axs_hg999_videoModelSize(model", "width > height", "root.customTabBar", "bar.window != window",
            "[bar convertRect:bar.bounds toView:parent]", "[collection convertRect:nativeViewport toView:parent]",
            "axs_hg999_landscapeControlHeightLimit"))
        and "axs_hg999_homeLandscapeControlHeight(" in cell_reconcile
        and cell_reconcile.count("axs_hg999_applyPlayerControlGeometry(") == 1,
    "控制根重排用尚属本次写入的原生基线，换作品不恢复旧几何": all(token in owned_control for token in (
            "state.model == model", "state.owner == cellView", "controlView.superview == state.superview",
            "axs_hg999_shouldRestorePlayerControlRect(state.cellBounds, cellView.bounds"))
        and "state.baseline" in cell_reconcile and "axs_hg999_ownsPlayerControlFrame(" in cell_reconcile
        and ordered(recycle, "&axs_hg999_recyclingPlayerCellKey, @YES", "%orig", "&axs_hg999_recyclingPlayerCellKey, nil"),
    "控件只读取当前列表真正记录过的原生高度，不建立其它列表快照":
        "axs_hg999_savedNativeViewportHeight(listController)" in cell_reconcile
        and "axs_hg999_viewportHeightMap(" not in cell_reconcile + native_height
        and "objc_getAssociatedObject(listController" in native_height
        and "axs_hg999_viewportHeightKey(" in native_height and "axs_hg999_viewportHeightKey(" in viewport,
    "即使首页当前离屏，开关刷新也不误取第一个缓存列表":
        "axs_hg999_findActiveHomeFeedListController(feedController)" in refresh
        and "axs_hg999_retainedHomeFeedController(root)" in refresh,
    "回切和关闭全屏都同步协调可见控件，不依赖 cell 再收到原生布局":
        "axs_hg999_reconcilePlayerCellLayout(cell)" in layout
        and "[cell isDescendantOfView:outer]" in layout
        and "axs_hg999_refreshVisiblePlayerRenderCells(listController)" in refresh
        and "axs_hg999_refreshVisiblePlayerRenderCells(listController)" not in
            body("if (fullscreenPortraitFeed)", refresh),
    "媒体完整覆盖cell且实际控制根限在原生viewport高度": ordered(
        cell_reconcile, "axs_hg999_coordinateCellPlayerRender(cellView, NO, NO)",
        "axs_hg999_cellControls(cellView)", "axs_hg999_applyPlayerControlGeometry(cellView, controlView, model, baseline, heightLimit)")
        and all(token in render_policy for token in ["cellBounds.size.width", "cellBounds.size.height"])
        and "target.renderFrame = targetFrame;" in apply
        and "containerView.frame = targetFrame;" in apply
        and "[renderView layoutIfNeeded]" in apply,
    "仅调整本 cell 控件根高度，保留原生 inset 和内部控件几何": ordered(
        apply_control, "axs_hg999_playerControlRect(baseline, heightLimit)",
        "controlView.frame = target", "[controlView setNeedsLayout]", "[controlView layoutIfNeeded]")
        and "[controlView isDescendantOfView:cellView]" in cell_reconcile + apply_control
        and "setContentInsetBottom:" not in layout
        and not any(token in apply_control for token in ["infoView.frame =", "rightInteraction.frame =", "progress.frame =", "distribution.frame ="]),
    "仅同一 cell、根视图和父视图且 plugin frame 未变才恢复": ordered(
        restore_control, "axs_hg999_ownsPlayerControlFrame(", "axs_hg999_clearPlayerControlGeometry(cellView, state)",
        "axs_hg999_originalPlayerRect(state.baseline, state.applied",
        "controlView.frame = restored")
        and "state.controlView == controlView" in owned_control
        and "return CGRectEqualToRect(cellBoundsAtApply, currentCellBounds)" in restore_policy
        and "CGRectEqualToRect(currentControl, appliedControl)" in restore_policy,
    "播放器缓存按集中头的 CGRect 类型读写": all(token in
        (root / "Headers/AxsHG999NativeInterfaces.h").read_text(encoding="utf-8") for token in (
            "CGRect playerViewFrame;", "CGRect containerViewFrame;"))
        and all(token in layout for token in (
            "rects->playerCache = player.playerViewFrame;", "rects->containerCache = player.containerViewFrame;",
            "player.playerViewFrame = rects.playerCache;", "player.containerViewFrame = rects.containerCache;"))
        and "objc_msgSend" not in layout,
    "只有一个 PlayerCell Hook，不切换系统全屏": len(re.findall(r"(?m)^%hook FQVShortVideoPlayerCellView$", layout)) == 1
        and not re.search(r"(?:setIsFullScreen\s*:|\.isFullScreen\s*=(?!=))", layout),
}

for name, ok in checks.items():
    print(("PASS" if ok else "FAIL"), name)
if not all(checks.values()):
    raise SystemExit(1)

compiler = shutil.which("cc")
if not compiler:
    print("SKIP 主机 cc 不可用；未执行生产几何规则测试")
else:
    # CoreGraphics 仅以 host 结构体替代；所有被测决策函数均直接提取自生产源码。
    c_source = """
#include <assert.h>
#include <math.h>
typedef double CGFloat;
typedef int BOOL;
#define MIN(a, b) ((a) < (b) ? (a) : (b))
typedef struct { struct { double x, y; } origin; struct { double width, height; } size; } CGRect;
static CGRect CGRectMake(double x, double y, double w, double h) {
    CGRect r = {{x, y}, {w, h}}; return r;
}
static int CGRectEqualToRect(CGRect a, CGRect b) {
    return a.origin.x == b.origin.x && a.origin.y == b.origin.y &&
           a.size.width == b.size.width && a.size.height == b.size.height;
}
static CGFloat CGRectGetMaxY(CGRect r) { return r.origin.y + r.size.height; }
static CGRect original(CGRect native, CGRect applied, CGRect current) {
""" + policy + """
}
static CGRect renderTarget(CGRect cellBounds) {
""" + render_policy + """
}
static CGRect controlTarget(CGRect native, double originalHeight) {
""" + control_policy + """
}
static CGFloat landscapeLimit(CGRect nativeControl, CGRect barFrame, CGFloat nativeBottom) {
""" + landscape_policy + """
}
static int canRestore(CGRect cellBoundsAtApply, CGRect currentCellBounds,
                      CGRect currentControl, CGRect appliedControl) {
""" + restore_policy + """
}
int main(void) {
    const CGRect cell = {{0, 0}, {393, 852}};
    const CGRect nativeOverlay = {{0, 0}, {393, 852}};
    const CGRect originalOverlay = {{0, 0}, {393, 762}};
    const CGRect shortOverlay = {{5, 8}, {380, 700}};
    const CGRect shrunkCell = {{0, 0}, {393, 762}};
    const CGRect changedOverlay = {{0, 4}, {393, 760}};
    const CGRect renderer = renderTarget(cell);
    const CGRect clamped = controlTarget(nativeOverlay, 762);
    assert(renderer.size.width == 393 && renderer.size.height == 852);
    assert(clamped.origin.x == 0 && clamped.origin.y == 0 &&
           clamped.size.width == 393 && clamped.size.height == 762);
    assert(CGRectEqualToRect(controlTarget(clamped, 762), clamped));
    assert(CGRectEqualToRect(controlTarget(originalOverlay, 762), originalOverlay));
    assert(CGRectEqualToRect(controlTarget(shortOverlay, 762), shortOverlay));
    assert(canRestore(cell, cell, clamped, clamped));
    assert(CGRectEqualToRect(original(nativeOverlay, clamped, clamped), nativeOverlay));
    assert(!canRestore(cell, shrunkCell, clamped, clamped));
    assert(CGRectEqualToRect(original(nativeOverlay, clamped, changedOverlay), changedOverlay));
    const CGRect bar = {{0, 768}, {393, 84}};
    assert(landscapeLimit(nativeOverlay, bar, 762) == 762);
    assert(landscapeLimit(originalOverlay, bar, 762) == 0);
    assert(landscapeLimit(shortOverlay, bar, 762) == 0);
    assert(landscapeLimit(nativeOverlay, bar, 790) == 768);
    const CGRect offsetControl = {{0, 20}, {393, 830}};
    const CGRect offsetBar = {{0, 712}, {393, 92}};
    const CGFloat limit = landscapeLimit(offsetControl, offsetBar, 706);
    const CGRect offsetClamped = controlTarget(offsetControl, limit);
    assert(limit == 686 && offsetClamped.origin.y == 20 && offsetClamped.size.width == 393);
    assert(landscapeLimit(nativeOverlay, (CGRect){{410,768},{20,84}}, 762) == 0);
    assert(landscapeLimit(nativeOverlay, bar, NAN) == 0);
    assert(landscapeLimit(original(offsetControl, offsetClamped, offsetClamped), offsetBar, 706) == limit);
    return 0;
}
"""
    with tempfile.TemporaryDirectory(prefix="hg999-geometry-") as tmp:
        exe = Path(tmp) / "geometry"
        subprocess.run([compiler, "-x", "c", "-std=c11", "-Werror", "-o", str(exe), "-"],
                       input=c_source, text=True, check=True, timeout=30)
        subprocess.run([str(exe)], check=True, timeout=10)
    print("PASS 生产几何归属规则：回收插件值、保留后续原生值、再次启用")
