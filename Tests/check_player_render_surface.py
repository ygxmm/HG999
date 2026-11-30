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
apply = body("static void axs_hg999_applyPlayerRenderGeometry(")
restore = body("static void axs_hg999_restorePlayerRenderGeometry(")
recycle = body("- (void)resetToRecycle", player_hook)
cell_layout = body("- (void)layoutSubviews", player_hook)
apply_control = body("static void axs_hg999_applyPlayerControlGeometry(")
restore_control = body("static void axs_hg999_restoreCellControlGeometry(")
render_policy = body("static CGRect axs_hg999_fullscreenRenderRect(")
control_policy = body("static CGRect axs_hg999_playerControlRect(")
restore_policy = body("static BOOL axs_hg999_shouldRestorePlayerControlRect(")
policy = body("static CGRect axs_hg999_originalPlayerRect(")

# ObjC 接线只能静态核对；随后用主机 C 编译器执行生产源码中的几何归属规则。
checks = {
    "完全匹配时不登记恢复状态":
        "if (!needsChange)" in apply
        and "return;" in apply.partition("if (!needsChange)")[2].partition("if (state)")[0]
        and apply.find("if (!needsChange)") < apply.find("state = [AxsHG999PlayerRenderGeometry new]")
        and apply.find("if (!needsChange)") < apply.find("objc_setAssociatedObject(cellView"),
    "先读取六项原生几何再调整外层": ordered(apply, "AxsHG999PlayerRects current", "state.baseline =", "mediaContainer.frame = cellView.bounds"),
    "先同步缓存，再让实际视频容器与渲染视图布局": ordered(
        apply, "axs_hg999_writePlayerCaches(", "@selector(updatePlayerLayout)",
        "containerView.frame = target", "[containerView layoutIfNeeded]", "[renderView layoutIfNeeded]"),
    "快照绑定旧 cell 和播放器，并以弱引用区分容器和渲染视图": all(
        token in layout for token in ["weak) UIView *owner", "weak) UIView *player",
                                      "weak) UIView *containerView", "weak) UIView *renderView"])
        and all(f"objc_setAssociatedObject({obj}, &axs_hg999_playerRenderGeometryKey" in apply
                for obj in ("cellView", "playerView")),
    "子视图不存在仍先解除旧绑定并独立处理缓存": ordered(
        restore, "axs_hg999_clearPlayerRenderGeometry(state)", "axs_hg999_playerCacheSelectorsAvailable(playerView)",
        "axs_hg999_writePlayerCaches("),
    "视图写回要求相同绑定，换绑不写入新容器或新渲染视图": all(
        token in restore for token in ["containerView == state.containerView", "renderView == state.renderView",
                                       "axs_hg999_originalPlayerRect("])
        and "state.player != playerView" in apply,
    "回收在原生拆卸之前清除媒体和控件快照": ordered(
        recycle, "axs_hg999_restoreCellRenderGeometry(cellView)",
        "axs_hg999_restoreCellControlGeometry(cellView)", "%orig"),
    "非目标 cell 或关闭时先释放控件快照再交给原生布局": ordered(
        cell_layout, "%orig", "[cellView isDescendantOfView:listController.view]", "if (!enabled)",
        "axs_hg999_restoreCellControlGeometry(cellView)"),
    "媒体完整覆盖 cell 且实际控制根限在原生 viewport 高度": ordered(
        cell_layout, "%orig", "axs_hg999_fullscreenRenderRect(cellView.bounds)",
        "axs_hg999_applyPlayerRenderGeometry(", "@selector(vPlayerControlView)",
        "originalHeight = [heightMap[key] doubleValue];",
        "axs_hg999_applyPlayerControlGeometry(cellView, controlView, originalHeight)")
        and all(token in render_policy for token in ["cellBounds.size.width", "cellBounds.size.height"])
        and "target.renderFrame = targetFrame;" in apply,
    "控件根只限高并在布局后清除旧 90pt inset": ordered(
        apply_control, "axs_hg999_playerControlRect(baseline, originalHeight)",
        "target.origin = current.origin", "target.size.width = current.size.width",
        "controlView.frame = target", "[controlView setNeedsLayout]", "[controlView layoutIfNeeded]")
        and "bottomInset = enabled && originalHeight > 0.0" in cell_layout
        and "bottomInset = 0.0;" in cell_layout
        and "@selector(setContentInsetBottom:), bottomInset" in cell_layout
        and not any(token in apply_control for token in ["infoView.frame =", "rightInteraction.frame =", "progress.frame =", "distribution.frame ="]),
    "仅同一 cell、根视图和父视图且 plugin frame 未变才恢复": ordered(
        restore_control, "state.owner == cellView", "controlView.superview == state.superview",
        "if (state.hasApplied && sameBinding",
        "axs_hg999_shouldRestorePlayerControlRect(state.cellBounds, cellView.bounds",
        "axs_hg999_originalPlayerRect(state.baseline, state.applied",
        "controlView.frame = restored")
        and "state.controlView != controlView" in apply_control
        and "return CGRectEqualToRect(cellBoundsAtApply, currentCellBounds)" in restore_policy
        and "CGRectEqualToRect(currentControl, appliedControl)" in restore_policy,
    "播放器缓存 setter 使用正确的 CGRect 调用签名": "void (*)(id, SEL, CGRect)" in layout
        and "CGRect (*)(id, SEL)" in layout,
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
static CGRect original(CGRect native, CGRect applied, CGRect current) {
""" + policy + """
}
static CGRect renderTarget(CGRect cellBounds) {
""" + render_policy + """
}
static CGRect controlTarget(CGRect native, double originalHeight) {
""" + control_policy + """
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
    return 0;
}
"""
    with tempfile.TemporaryDirectory(prefix="hg999-geometry-") as tmp:
        exe = Path(tmp) / "geometry"
        subprocess.run([compiler, "-x", "c", "-std=c11", "-Werror", "-o", str(exe), "-"],
                       input=c_source, text=True, check=True, timeout=30)
        subprocess.run([str(exe)], check=True, timeout=10)
    print("PASS 生产几何归属规则：回收插件值、保留后续原生值、再次启用")
