from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
source = (root / "Hooks/AxsHG999VideoFullscreen.xm").read_text(encoding="utf-8")


def function_body(text, signature):
    start = text.find(signature)
    if start < 0:
        return ""
    brace = text.find("{", start)
    if brace < 0:
        return ""
    depth = 0
    for index in range(brace, len(text)):
        if text[index] == "{":
            depth += 1
        elif text[index] == "}":
            depth -= 1
            if depth == 0:
                return text[brace + 1:index]
    return ""


checks = {}

# Reversible background-only contract. Static checks are paired with a tiny
# state model; neither executes Objective-C nor substitutes for UIKit.
checks = {}
state_helpers = source[source.find("static NSMutableDictionary *axs_hg999_tabBarState"):source.find("%hook SSTabBar")]
root_check = function_body(source, "static BOOL axs_hg999_isRootTabBar")
setter = function_body(source, "- (void)setBackgroundColor:(UIColor *)color")
apply = function_body(source, "- (void)applyTabBarAppearanceStyle:(SSTabBarAppearanceStyle *)style")
layout_method = function_body(source, "- (void)layoutSubviews")
settle = function_body(source, "- (void)settleBottomTabBarAppearanceWithTabModel:(id)tabModel")
checks["根栏判定独立于透明开关，关闭后仍可恢复"] = bool(root_check) and "axs_hg999_isTabBarBackgroundTransparent" not in root_check
checks["根控制器 getter 由集中头提供，无重复 runtime getter"] = (
    "axs_hg999_rootTabBarController()" in source and
    "static SSTabBarController *axs_hg999_rootTabBarController" not in source and
    "getRootTabBarController" not in source
)
checks["无伪样式复制和私有动态 alloc/init"] = "axs_hg999_transparentTabBarStyle" not in source and "@selector(alloc)" not in source and "@selector(init)" not in source
checks["精确 typed getter 取直接 effect/line 视图，不使用 KVC 或异常"] = (
    all(k in source for k in ["tabBar.lightEffectView", "tabBar.darkEffectView", "tabBar.lineView", "tabBar.backgroundImageView", "view.superview == tabBar"]) and
    "valueForKey" not in source and "@try" not in source and "@catch" not in source
)
checks["背景图仅处理 direct 且有 image/contents 的 typed imageView，并复用可逆快照"] = all(k in source for k in ["tabBar.backgroundImageView", "backgroundImage.superview == tabBar", "backgroundImage.image || backgroundImage.layer.contents", "@\"hidden\": @(view.hidden)", "view.hidden = [snapshot[@\"hidden\"] boolValue]"])

def image_snapshot_model(image, contents, alpha, hidden):
    if not (image or contents):
        return alpha, hidden, None
    return 0.0, True, (alpha, hidden)

checks["模型：无图像背景图不变"] = image_snapshot_model(None, None, 0.65, False) == (0.65, False, None)
masked_image = image_snapshot_model("image", None, 0.65, False)
checks["模型：有图像背景图隐藏后可恢复 alpha/hidden"] = masked_image == (0.0, True, (0.65, False)) and masked_image[2] == (0.65, False)
checks["保存和恢复背景视图原始 alpha/hidden"] = all(k in state_helpers for k in ["alpha", "hidden", "removeAllObjects"]) and "view.alpha =" in state_helpers and "view.hidden =" in state_helpers
checks["缓存原生背景色且透明关后经 setter 恢复"] = all(k in state_helpers for k in ["nativeBackgroundColor", "writingClear"]) and "writeNativeBackgroundColor" in source
checks["setter 每个分支仅一次原生调用且 hook 内不写属性"] = bool(setter) and setter.count("%orig(") == 3 and "backgroundColor =" not in setter and "axs_hg999_enforceRootTabBarTransparency" not in setter
checks["透明开启将 native color 截为 clear；关闭时透传"] = "%orig([UIColor clearColor]);" in setter and "%orig(color);" in setter and "axs_hg999_isRootTabBar(self)" in setter
checks["原生 apply/layout 保持原样并以生命周期包围可逆处理"] = all(k in apply for k in ["axs_hg999_beginNativeTabBarUpdate(self);", "%orig;", "axs_hg999_endNativeTabBarUpdate(self);"]) and all(k in layout_method for k in ["axs_hg999_beginNativeTabBarUpdate(self);", "%orig;", "axs_hg999_endNativeTabBarUpdate(self);"])
checks["settle 不再重复 apply 样式且只包围原生调用"] = all(k in settle for k in ["axs_hg999_beginNativeTabBarUpdate(tabBar);", "%orig;", "axs_hg999_endNativeTabBarUpdate(tabBar);"]) and "applyTabBarAppearanceStyle:" not in settle and "axs_hg999_transparentTabBarStyle" not in settle
button_helper = function_body(source, "static NSArray<UIView *> *axs_hg999_rootTabBarButtons")
checks["alpha-only 按钮修复限定于精确类名与 contentView 直接归属"] = (
    all(token in button_helper for token in [
        "contentView", 'objc_getClass("SSTabBarTextButton")',
        "[view isKindOfClass:buttonClass]", "view.superview == contentView"
    ]) and "containsString" not in button_helper and "valueForKey" not in button_helper
)
checks["按钮 alpha=1 修复保存原 alpha，关闭时仅恢复 alpha"] = (
    "button.alpha > 0.01" in source and "button.alpha = 1.0;" in source and
    "@\"alphaOnly\": @YES" in source and "if (!snapshot[@\"alphaOnly\"])" in source and
    not re.search(r"button\.(?:hidden|frame|isUserInteractionEnabled)\s*=", source)
)

def button_alpha_model(alpha, enabled):
    saved = alpha if enabled and alpha <= 0.01 else None
    fixed = 1.0 if saved is not None else alpha
    restored = saved if saved is not None else fixed
    return fixed, restored

checks["模型：原生 alpha=0 被修复为 1，关闭后还原 0"] = button_alpha_model(0.0, True) == (1.0, 0.0)
checks["模型：非零原生按钮 alpha 不被改写"] = button_alpha_model(0.4, True) == (0.4, 0.4)

# Model foreground/background view values and cached native color across a late
# native write and a preference-off lifecycle. This models the contract only.
def reversible_model(native_color, alpha, hidden, writes):
    snapshot = (alpha, hidden)
    current_color, current_alpha, current_hidden = native_color, alpha, hidden
    cached = native_color
    for color in writes:
        cached = color
        current_color, current_alpha, current_hidden = "clear", 0.0, True
    current_alpha, current_hidden = snapshot
    current_color = cached
    return current_color, current_alpha, current_hidden

checks["模型：晚写颜色保持 clear，关开关还原最新原生背景与视图"] = reversible_model(
    "gray", 0.73, False, ["red"]
) == ("red", 0.73, False)

for name, passed in checks.items():
    print(("PASS" if passed else "FAIL"), name)
if not all(checks.values()):
    raise SystemExit(1)
print("NOTE: 静态源码契约 + 小模型；不替代 UIKit/真机验证。")
