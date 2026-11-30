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
    "回收通过 cell 查旧快照并在原生拆卸之前还原": ordered(
        recycle, "axs_hg999_restoreCellRenderGeometry(", "axs_hg999_restorePlayerControlInset(controlView)", "%orig"),
    "关态或离开目标列表释放快照，控件不改 frame": "axs_hg999_restoreCellRenderGeometry(cellView)" in player_hook
        and "[cellView isDescendantOfView:listController.view]" in player_hook
        and "bottomInset = enabled && originalHeight > 0.0" in player_hook
        and "setContentInsetBottom:" in player_hook and "controlView.frame" not in layout,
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
    # 这里代替 CoreGraphics 的只是 CGRect 与比较函数，决策函数体直接取自生产代码。
    c_source = """
#include <assert.h>
typedef struct { double x, y, w, h; } CGRect;
static int CGRectEqualToRect(CGRect a, CGRect b) {
    return a.x == b.x && a.y == b.y && a.w == b.w && a.h == b.h;
}
static CGRect original(CGRect native, CGRect applied, CGRect current) {
""" + policy + """
}
int main(void) {
    const CGRect native = {0, 0, 393, 762}, applied = {0, 0, 393, 852};
    const CGRect changed = {0, 10, 393, 784};
    assert(CGRectEqualToRect(original(native, applied, applied), native));
    assert(CGRectEqualToRect(original(native, applied, changed), changed));
    assert(CGRectEqualToRect(original(changed, applied, applied), changed));
    assert(CGRectEqualToRect(original(native, native, applied), applied));
    return 0;
}
"""
    with tempfile.TemporaryDirectory(prefix="hg999-geometry-") as tmp:
        exe = Path(tmp) / "geometry"
        subprocess.run([compiler, "-x", "c", "-std=c11", "-Werror", "-o", str(exe), "-"],
                       input=c_source, text=True, check=True, timeout=30)
        subprocess.run([str(exe)], check=True, timeout=10)
    print("PASS 生产几何归属规则：回收插件值、保留后续原生值、再次启用")
