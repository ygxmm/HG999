from pathlib import Path
import re
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
source = (root / "Hooks/AxsHG999FullscreenLayout.xm").read_text(encoding="utf-8")
failures = []


def check(name, condition, detail=""):
    if condition:
        print("PASS", name)
    else:
        print("FAIL", name, ("— " + detail) if detail else "")
        failures.append(name)


def block_span(text, opening):
    start = text.find("{", opening)
    if start < 0:
        return "", -1
    depth = 1
    for index in range(start + 1, len(text)):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return text[start + 1:index], index + 1
    return "", -1


def body_for(pattern, text=source):
    match = re.search(pattern, text, re.S)
    if not match:
        return ""
    return block_span(text, match.start())[0]


def hook_body(class_name):
    matches = list(re.finditer(rf"(?m)^%hook\s+{re.escape(class_name)}\s*$", source))
    if len(matches) != 1:
        return ""
    end = source.find("%end", matches[0].end())
    return source[matches[0].end():end] if end >= 0 else ""


# 收集静态 C/Objective-C helper，用函数内容和调用关系辨认角色，不依赖 helper 名称。
function_pattern = re.compile(
    r"(?m)^static\s+[\w\s\*]+?\b([A-Za-z_]\w*)\s*\((?:[^;{}]|\n)*?\)\s*\{"
)
functions = {}
for match in function_pattern.finditer(source):
    body, end = block_span(source, match.start())
    if end >= 0:
        functions[match.group(1)] = (body, source[match.start():end])


def functions_matching(predicate):
    return [(name, body, full) for name, (body, full) in functions.items() if predicate(name, body, full)]


def extract_action_enum():
    constants = (
        "AxsHG999PlayerRenderActionIgnore",
        "AxsHG999PlayerRenderActionRestore",
        "AxsHG999PlayerRenderActionApply",
    )
    heads = re.finditer(
        r"\b(?:typedef\s+)?(?:NS_ENUM\s*\([^)]*\)|enum(?:\s+[A-Za-z_]\w*)?)\s*\{",
        source,
    )
    for match in heads:
        body, _ = block_span(source, match.start())
        if body and all(item in body for item in constants):
            return "typedef enum {" + body + "} AxsHG999PlayerRenderAction;"
    return ""


action_enum = extract_action_enum()
action_pattern = (
    r"static\s+AxsHG999PlayerRenderAction\s+axs_hg999_playerRenderAction\s*"
    r"\(\s*BOOL\s+active\s*,\s*BOOL\s+bound\s*,\s*BOOL\s+applying\s*,"
    r"\s*BOOL\s+recycling\s*\)"
)
action_match = re.search(action_pattern, source)
action_function = ""
if action_match:
    body, end = block_span(source, action_match.start())
    if end >= 0:
        action_function = source[action_match.start():end]

coordinator_pattern = (
    r"static\s+void\s+axs_hg999_coordinateCellPlayerRender\s*"
    r"\(\s*UIView\s*\*\s*cellView\s*,\s*BOOL\s+forceRestore\s*,"
    r"\s*BOOL\s+playerLayoutCompleted\s*\)"
)
coordinator_matches = list(re.finditer(coordinator_pattern, source))
coordinator = body_for(coordinator_pattern)
cell_hook = hook_body("FQVShortVideoPlayerCellView")
player_hook = hook_body("FQVPlayer")
cell_layout = body_for(r"-\s*\(\s*void\s*\)\s*layoutSubviews\s*\{", cell_hook)
cell_reconcile = body_for(r"static\s+void\s+axs_hg999_reconcilePlayerCellLayout\s*\(")
player_layout = body_for(r"-\s*\(\s*void\s*\)\s*layoutSubviews\s*\{", player_hook)
recycle = body_for(r"-\s*\(\s*void\s*\)\s*resetToRecycle\s*\{", cell_hook)
active_list_helper = body_for(r"static\s+UIViewController\s*\*\s*axs_hg999_findActiveHomeFeedListController\s*\(")
portrait_helper = body_for(r"static\s+BOOL\s+axs_hg999_videoModelIsPortrait\s*\(")
video_size_helper = body_for(r"static\s+BOOL\s+axs_hg999_videoModelSize\s*\(")
cell_active_helper = body_for(r"static\s+UIViewController\s*\*\s*axs_hg999_fullscreenHomeListForCell\s*\(")
section_hook = hook_body("FQVShortVideoSectionController")
section_size = body_for(r"-\s*\(\s*CGSize\s*\)\s*sizeForItemAtIndex:", section_hook)
refresh_feed = body_for(r"void\s+axs_hg999_refreshVideoFeedLayout\s*\(")
refresh_visible_cells = functions.get("axs_hg999_refreshVisiblePlayerRenderCells", ("", ""))[0]
reconcile_visible_cell = functions.get("axs_hg999_reconcileVisiblePlayerCell", ("", ""))[0]

check("生产动作策略 enum 和函数存在", bool(action_enum) and bool(action_match),
      "未找到约定的生产策略及纯函数")
check("唯一 cell/player 共用协调入口",
      len(coordinator_matches) == 1 and "axs_hg999_reconcilePlayerCellLayout" in cell_layout
      and "axs_hg999_coordinateCellPlayerRender" in cell_reconcile
      and "axs_hg999_coordinateCellPlayerRender" in player_layout,
      "协调入口须恰有一个定义，且两个事件均接入")
check("唯一 FQVPlayer hook 在 %orig 后协调",
      len(re.findall(r"(?m)^%hook\s+FQVPlayer\s*$", source)) == 1
      and player_layout.find("%orig") >= 0
      and player_layout.find("%orig") < player_layout.find("axs_hg999_coordinateCellPlayerRender(owner, NO, YES)")
      and "axs_hg999_coordinateCellPlayerRender(owner, NO, YES)" in player_layout
      and "if (!playerLayoutCompleted)" in source,
      "post-layout事件需在%orig之后进入共享协调，且禁止重复updatePlayerLayout" )
check("cell hook 在 %orig 后使用同一入口",
      cell_layout.find("%orig") >= 0
      and cell_layout.find("%orig") < cell_layout.find("axs_hg999_reconcilePlayerCellLayout((UIView *)self)")
      and "axs_hg999_coordinateCellPlayerRender(cellView, NO, NO)" in cell_reconcile,
      "cell layout 未复用晚布局协调入口")
check("活动视频列表按当前 CategoryListContainer 选择，不取 DFS 第一个",
      all(x in active_list_helper for x in ("feed.containerView", "currentSelectedListViewController",
          "selected.childViewControllers", "if (match) return nil;", "isDescendantOfView:selectedView"))
      and "axs_hg999_findCategoryListContainerView" not in source
      and "axs_hg999_findHomeFeedListController" not in source,
      "两个缓存 list 并存时必须按容器当前选中子控制器定位")
check("推荐页通过已选中容器的原生 getter 核对列表身份",
      all(x in active_list_helper for x in ('"SSVideoFeedContainerViewController"', 'host.listViewController',
          'list.parentViewController == host', '[list.viewIfLoaded isDescendantOfView:selectedView]'))
      and active_list_helper.index("host.listViewController") < active_list_helper.index("selected.childViewControllers"))
check("竖屏方向从短视频 model 宽高和统一尺寸策略判定",
      bool(portrait_helper) and "axs_hg999_videoModelSize(dataModel" in portrait_helper
      and bool(video_size_helper) and all(x in video_size_helper for x in ["videoInfo", "shortVideoModel", "videoWidth", "videoHeight"])
      and "height > width" in source and "width > 0.0" in source)
check("Section sizing 横屏保留 native，竖屏才扩至 viewport",
      bool(section_size) and "axs_hg999_videoModelIsPortrait(dataModel)" in section_size
      and "respondsToSelector:@selector(model)" in section_size
      and section_size.find("axs_hg999_videoModelIsPortrait(dataModel)") < section_size.find("originalSize.height = fullScreenSize.height")
      and "return originalSize;" in section_size)
check("section 异步回滚仅作用于当前活动分类",
      "axs_hg999_homePortraitFeedController()" in source
      and "axs_hg999_findActiveHomeFeedListController(feedController) != currentList" in source)

def item_height(original_height, viewport_height, enabled, width, height):
    return viewport_height if enabled and width > 0 and height > width else original_height

check("模型：720×1280竖屏分页扩至852", item_height(762, 852, True, 720, 1280) == 852)
check("模型：1280×720横屏分页保留762", item_height(762, 852, True, 1280, 720) == 762)
check("模型：方向未知时不误扩分页", item_height(762, 852, True, 0, 0) == 762)
check("模型：全屏关闭时竖屏仍保留原高度", item_height(762, 852, False, 720, 1280) == 762)
check("播放器 renderer 仍由竖屏门槛控制，不借横屏控件路径扩画面",
      bool(cell_active_helper) and "axs_hg999_videoPlayerCellIsPortrait" not in cell_active_helper
      and re.search(r"axs_hg999_fullscreenHomeListForCell\(cellView\)\s*&&\s*axs_hg999_videoPlayerCellIsPortrait\(cellView\)", coordinator)
      and "axs_hg999_homeLandscapeControlHeight" not in coordinator
      and "axs_hg999_videoModelSize" in source and "getVideoWidth" in source and "getVideoHeight" in source)
check("横屏或未知方向命中 restore 分支而非全屏 apply",
      "if (action == AxsHG999PlayerRenderActionRestore)" in coordinator
      and "axs_hg999_retirePlayerRenderBinding(binding, forceRestore);" in coordinator
      and "axs_hg999_restorePlayerRenderGeometry(binding)" in source)

check("首页列表出现时先更新视口，再协调可见画面",
      bool(refresh_feed)
      and refresh_feed.find("axs_hg999_updateVideoListViewport(listController)") >= 0
      and refresh_feed.find("axs_hg999_updateVideoListViewport(listController)") < refresh_feed.find("axs_hg999_refreshVisiblePlayerRenderCells(listController)")
      and "invalidateLayout" in refresh_feed and "axs_hg999_findActiveHomeFeedListController" in refresh_feed)
check("回切只重新协调可见 collection cells",
      all(x in refresh_visible_cells for x in ("collectionView.visibleCells", "model.cellView",
          "[cell isDescendantOfView:outer]", "cell.model == model", "axs_hg999_reconcilePlayerCellLayout(cell)"))
      and "axs_hg999_reconcileVisiblePlayerCell(" not in source,
      "只取真正的函数定义，而非前置声明；回切须从可见 cell 调到共享协调器")

# 绑定接口保持 owner/player/media 弱归属；视图表面由 apply helper 延迟查询。
binding_interfaces = re.findall(
    r"@interface\s+[^\n]*AxsHG999PlayerRenderBinding[^\n]*\n([\s\S]*?)@end", source
)
weak_binding = bool(binding_interfaces) and any(
    all(re.search(r"@property\s*\([^)]*\bweak\b[^)]*\)\s*[^;]*\b" + role + r"\w*\s*;", props)
        for role in ("owner", "player", "media"))
    for props in binding_interfaces
)
check("binding 的 owner/player/media 为弱引用", weak_binding,
      "weak binding 必须同时表达 cell、播放器及媒体容器归属")

bind_helpers = functions_matching(lambda n, b, f:
    "objc_setAssociatedObject" in b and all(f"binding.{x} =" in b
    for x in ("owner", "player", "mediaContainer")))
surface_helpers = functions_matching(lambda n, b, f:
    "axs_hg999_playerContainer(playerView)" in b and "axs_hg999_playerSurface(playerView)" in b
    and "needsChange" in b and "AxsHG999PlayerRenderGeometry new" in b)
clear_helpers = functions_matching(lambda n, b, f:
    "objc_setAssociatedObject" in b and re.search(
        r"objc_setAssociatedObject\s*\([\s\S]*?,\s*nil\s*,\s*OBJC_ASSOCIATION_", b))
retire_helpers = functions_matching(lambda n, b, f:
    "@try" in b and "@finally" in b and "binding.recycling = YES" in b
    and "binding.applying = NO" in b)
restore_helpers = functions_matching(lambda n, b, f:
    "binding.geometry = nil" in b and "axs_hg999_originalPlayerRect" in b
    and "state.baseline" in b and "state.applied" in b)
restore_caches = functions_matching(lambda n, b, f:
    "binding.geometry = nil" in b
    and "axs_hg999_playerRenderBinding(playerView) != binding" in b
    and "axs_hg999_playerCacheSelectorsAvailable(playerView)" in b
    and "axs_hg999_writePlayerCaches(" in b)

called_before = lambda callee, caller, next_callee: (
    callee in caller and next_callee in caller
    and caller.find(callee) < caller.find(next_callee)
)
coordinator_reaches_binding = any(
    called_before(name + "(", coordinator, surface[0] + "(")
    for name, _, _ in bind_helpers for surface in surface_helpers
)
check("先建立 binding，再由下游 helper 查 renderer surface",
      coordinator_reaches_binding and bool(surface_helpers),
      "追 coordinator→bind→apply 调用链；vPlayer/playerSuperView 是绑定查询，不是 renderer surface")
check("surface 暂缺仍保留弱绑定与晚回调资格",
      bool(surface_helpers) and all(
          re.search(r"if\s*\([^)]*!containerView[^)]*\|\|[^)]*!renderView[^)]*\)\s*\{\s*return;", body)
          and not any(name + "(" in body for name, _, _ in clear_helpers + retire_helpers)
          for _, body, _ in surface_helpers),
      "缺 surface 时只应跳过 apply，不得清除 binding")
check("无 hasApplied 前置且无变化时不建快照",
      bool(coordinator) and not any("hasApplied" in body for _, body, _ in bind_helpers)
      and bool(surface_helpers) and all(
          re.search(r"if\s*\(\s*!needsChange\s*&&\s*!state\s*\)\s*\{\s*return;\s*\}", body)
          and body.find("!needsChange && !state") < body.find("AxsHG999PlayerRenderGeometry new")
          and body.find("binding.geometry = state") < body.rfind("if (!needsChange)")
          and ("hasApplied" not in body or body.find("hasApplied") > body.find("if (!needsChange)"))
          for _, body, _ in surface_helpers),
      "绑定应先安装；无快照时按几何差异决定是否建快照，renderer所有权检查只在布局后")

restore_branch = coordinator[coordinator.find("AxsHG999PlayerRenderActionRestore"):]
restore_calls = [name for name, _, _ in retire_helpers if name + "(" in restore_branch]
check("apply/restore 均由 finally 闸保护",
      "@try" in coordinator and "@finally" in coordinator
      and "binding.applying = YES" in coordinator and "binding.applying = NO" in coordinator
      and bool(restore_calls) and bool(retire_helpers) and bool(restore_helpers)
      and any(any(name + "(" in retire_body for name, _, _ in restore_helpers)
              for _, retire_body, _ in retire_helpers),
      "需检查 apply 的 finally、restore 分支经 retire helper 到有条件恢复路径")

check("回收期间阻断 native layout",
      "axs_hg999_coordinateCellPlayerRender(cellView, YES, NO)" in recycle
      and recycle.find("axs_hg999_coordinateCellPlayerRender(cellView, YES, NO)") < recycle.find("%orig")
      and "@try" in recycle and "@finally" in recycle
      and bool(retire_helpers) and any("binding.recycling = YES" in b for _, b, _ in retire_helpers)
      and bool(clear_helpers) and any(name + "(" in recycle[recycle.find("%orig"):] for name, _, _ in clear_helpers),
      "forceRestore 必须在 %orig 前置 recycling 闸，finally 再清理旧绑定")

# 原生播放器回调只认仍绑定到自己的 player；协调器也核对 owner/player/media 身份。
check("旧播放器绑定失配时不驱动新 cell",
      all(token in player_layout for token in (
          "binding.player != playerView", "guard.applying || guard.recycling", "binding.recycling",
          "axs_hg999_playerRenderBindingMatches(binding) ? binding.owner : nil",
          "owner = axs_hg999_mountedEpisodeCellForPlayer(playerView)"))
      and "binding.player == playerView" in coordinator and "binding.owner == cellView" in coordinator
      and "binding.mediaContainer == mediaContainer" in coordinator,
      "晚回调须经过弱归属身份校验，不能把旧播放器当成新绑定")

# 旧 cell 的 late layout/restore 不得 retire player 上归属到新 owner 的绑定。
transfer_match = re.search(
    r"if\s*\(playerBinding\s*&&\s*playerBinding\s*!=\s*binding\)\s*\{([\s\S]*?)\n\s*\}",
    coordinator,
)
transfer_body = transfer_match.group(1) if transfer_match else ""
check("只有活动且真实挂接的cell能接管现有player绑定",
      "if (active && validPair)" in transfer_body
      and transfer_body.find("if (active && validPair)") < transfer_body.find("axs_hg999_retirePlayerRenderBinding(playerBinding, NO)"),
      "非活动旧cell不能解除或恢复新owner正在持有的player状态")

check("owner释放或parent变化仍按player归属恢复cache，不回放旧view frame",
      bool(restore_caches) and all(
          b.find("axs_hg999_playerRenderBinding(playerView) != binding") < b.find("axs_hg999_writePlayerCaches(")
          and "axs_hg999_playerRenderBinding(owner) != binding" in b
          and b.find("axs_hg999_playerRenderBinding(owner) != binding") > b.find("axs_hg999_writePlayerCaches(")
          for _, b, _ in restore_caches)
      and bool(retire_helpers) and any("if (ownsPlayer || (ownsCell && binding.geometry.surfaceOnly))" in b and "axs_hg999_restorePlayerRenderGeometry(binding)" in b for _, b, _ in retire_helpers),
      "cache先按player关联独立恢复；owner失效/parent变化时禁止旧frame写回")

lifecycle_region = "\n".join((coordinator, cell_layout, player_layout, recycle)) + "\n" + "\n".join(
    full for _, _, full in bind_helpers + surface_helpers + retire_helpers + restore_helpers)
check("无定时/排队重试或滚动 hook",
      not re.search(r"dispatch_after|dispatch_async|NSTimer|CADisplayLink|performSelector\s*:[^;]*afterDelay|scrollViewDidScroll|UIScrollViewDelegate", lifecycle_region),
      "晚布局事件应同步重协调，不增加排队或滚动重试")


# 主机 C 直接执行从生产源码提取的策略；只证明四输入决策，不模拟 UIKit 生命周期。
if shutil.which("cc") and action_enum and action_function:
    c_source = """
#include <assert.h>
typedef int BOOL;
""" + action_enum + "\n" + action_function + """
int main(void) {
    for (int active = 0; active <= 1; ++active)
    for (int bound = 0; bound <= 1; ++bound)
    for (int applying = 0; applying <= 1; ++applying)
    for (int recycling = 0; recycling <= 1; ++recycling) {
        AxsHG999PlayerRenderAction got = axs_hg999_playerRenderAction(
            active, bound, applying, recycling);
        AxsHG999PlayerRenderAction expected =
            (applying || recycling) ? AxsHG999PlayerRenderActionIgnore :
            ((active && bound) ? AxsHG999PlayerRenderActionApply :
                                 AxsHG999PlayerRenderActionRestore);
        assert(got == expected);
    }
    // 一次布局周期：就绪前仍保留绑定；原生完成后可 apply；重入跳过；
    // 禁用/回收恢复；下一次新 owner 可重新 apply。
    assert(axs_hg999_playerRenderAction(1,1,0,0)==AxsHG999PlayerRenderActionApply);
    assert(axs_hg999_playerRenderAction(1,1,1,0)==AxsHG999PlayerRenderActionIgnore);
    assert(axs_hg999_playerRenderAction(0,1,0,0)==AxsHG999PlayerRenderActionRestore);
    assert(axs_hg999_playerRenderAction(1,1,0,1)==AxsHG999PlayerRenderActionIgnore);
    assert(axs_hg999_playerRenderAction(1,1,0,0)==AxsHG999PlayerRenderActionApply);
    return 0;
}
"""
    with tempfile.TemporaryDirectory(prefix="hg999-player-lifecycle-") as tmp:
        exe = Path(tmp) / "policy"
        subprocess.run([shutil.which("cc"), "-x", "c", "-std=c11", "-Werror",
                        "-o", str(exe), "-"], input=c_source, text=True,
                       check=True, timeout=30)
        subprocess.run([str(exe)], check=True, timeout=10)
    check("生产纯策略 C 测试覆盖16种组合及生命周期事件序列", True)
else:
    check("生产纯策略 C 测试覆盖16种组合及生命周期事件序列", False,
          "cc 或生产策略提取失败")

if failures:
    raise SystemExit(1)
