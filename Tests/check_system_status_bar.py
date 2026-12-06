"""Status-bar source contract + compiled production predicate; not UIKit/device proof."""
import itertools
import os
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(os.environ.get("HG999_TEST_ROOT", Path(__file__).resolve().parents[1]))
def read(name):
    path = ROOT / name
    return path.read_text() if path.exists() else ""

def body(source, signature):
    start = source.find(signature)
    if start < 0:
        return ""
    start = source.index("{", start)
    depth = 1
    for end in range(start + 1, len(source)):
        depth += (source[end] == "{") - (source[end] == "}")
        if depth == 0:
            return source[start + 1:end]
    return ""

source = read("Hooks/AxsHG999SystemStatusBar.xm")
prefs = read("Sources/AxsHG999FullscreenSetting.m")
page = read("Hooks/AxsHG999SettingsPage.xm")
header = read("Headers/AxsHG999NativeInterfaces.h")
private = read("Headers/AxsHG999Private.h")
config = read("Sources/AxsHG999Config.m")
checks = {
    "feature is a separately compiled module": bool(source) and "$(wildcard Hooks/*.xm Sources/*.m)" in read("Makefile"),
    "default is strict false, independent of fullscreen": all(x in body(prefs, "BOOL axs_hg999_isSystemStatusBarHidden(void)") for x in (
        "axs_hg999_hideSystemStatusBarKey", "defaultValue:@NO", "isKindOfClass:NSNumber.class")) and
        'static NSString * const axs_hg999_hideSystemStatusBarKey = @"hide_system_status_bar";' in prefs and
        "legacy" not in body(prefs, "BOOL axs_hg999_isSystemStatusBarHidden(void)"),
    "setter uses success-gated existing preference writer": "return axs_hg999_writeBooleanPreference(axs_hg999_hideSystemStatusBarKey, hidden);" in prefs and
        body(prefs, "static BOOL axs_hg999_writeBooleanPreference").find("return NO;") < body(prefs, "static BOOL axs_hg999_writeBooleanPreference").find("axs_hg999_reload"),
    "master switch and option are the only predicate inputs": all(x in body(source, "static BOOL axs_hg999_shouldHideSystemStatusBar") for x in (
        "axs_hg999_systemStatusBarShouldHide(", "axs_hg999_isEnabled]", "axs_hg999_isSystemStatusBarHidden()")) and
        not re.search(r"isVideoFullscreen|TabBarBackground|LiveFilter|DynamicIsland", source),
    "UI eighth row preserves previous seven and rounded card": all(x in page for x in (
        "AxsHG999DynamicIslandOptionRow = 5", "AxsHG999WelfarePendantOptionRow = 6", "AxsHG999SystemStatusBarOptionRow = 7",
        "AxsHG999BooleanOptionCount = AxsHG999SystemStatusBarOptionRow + 1", "indexPath.row == AxsHG999BooleanOptionCount - 1",
        'cell.textLabel.text = @"隐藏系统状态栏";', "axs_hg999_setSystemStatusBarHidden(sender.isOn)",
        "[toggle setOn:axs_hg999_isSystemStatusBarHidden() animated:NO]")),
    "failed write restores actual preference": "? axs_hg999_isSystemStatusBarHidden() : !sender.isOn" in body(page, "- (void)settingSwitchChanged:"),
    "UI has no unnecessary default-off subtitle": "默认关闭" not in page,
    "external changes and master changes refresh on main": "axs_hg999_refreshSystemStatusBar();" in body(config, "- (void)axs_hg999_reload") and
        "dispatch_async(dispatch_get_main_queue()" in body(config, "- (void)axs_hg999_reload"),
    "only mounted weakly held navigation containers are refreshed": all(x in source for x in (
        "[NSHashTable weakObjectsHashTable]", "controller.viewIfLoaded.window", "[controller setNeedsStatusBarAppearanceUpdate]",
        "if (NSThread.isMainThread) refresh();", "dispatch_async(dispatch_get_main_queue(), refresh)")),
    "refresh captures no stale visibility value": "shouldHideSystemStatusBar" not in body(source, "void axs_hg999_refreshSystemStatusBar(void)"),
    "no global hook, view hiding, layout mutation or delayed polling": not re.search(
        r"%hook (?:UIViewController|UINavigationController|UIApplication|UIWindow|UIStatusBar)|setStatusBarHidden|setHidden:|setAlpha:|setFrame:|setBounds:|safeAreaInsets\s*=|additionalSafeAreaInsets\s*=|dispatch_after|NSTimer|objc_getClassList", source),
    "bundle and controller-based guard fail safely": all(x in source for x in (
        '@"com.phoenix.video"', '@"UIViewControllerBasedStatusBarAppearance"', "BOOL controllerBased = !based ||", "&& controllerBased)",
        "class_getSuperclass(mainNavigation) == UINavigationController.class", "class_getSuperclass(modalNavigation) == UINavigationController.class")),
    "central declarations and original background API preserved": all(x in private for x in (
        "BOOL axs_hg999_isSystemStatusBarHidden(void);", "BOOL axs_hg999_setSystemStatusBarHidden(BOOL hidden);",
        "void axs_hg999_refreshSystemStatusBar(void);", "void axs_hg999_refreshVideoTabBarAppearance(void);")),
    "CI exercises this exact test before packaging": "python3 Tests/check_system_status_bar.py" in read(".github/workflows/build.yml"),
}

hooks = re.findall(r"^%hook (\w+)\n(.*?)^%end$", source, re.M | re.S)
checks["only two verified disjoint native navigation classes"] = {n for n, b in hooks} == {"FQReaderSaaSBaseNavigationController", "FQVModalNavigationController"} and len(hooks) == 2
all_hooks = "\n".join(p.read_text() for p in (ROOT / "Hooks").glob("*.xm"))
for name, hook in hooks:
    checks[name + " unique registration and UIKit inheritance"] = all_hooks.count("%hook " + name + "\n") == 1 and ("@interface " + name + " : UINavigationController") in header
    checks[name + " suppression owns result, not child delegation"] = body(hook, "- (BOOL)prefersStatusBarHidden").strip() == "if (axs_hg999_shouldHideSystemStatusBar(self)) return YES;\n    return %orig;" and body(hook, "- (UIViewController *)childViewControllerForStatusBarHidden").strip() == "if (axs_hg999_shouldHideSystemStatusBar(self)) return nil;\n    return %orig;"
    checks[name + " registers on actual query without lifecycle dependence"] = "viewDidAppear" not in hook and "[axs_hg999_statusBarContainers addObject:controller];" in body(source, "static BOOL axs_hg999_shouldHideSystemStatusBar") and "setNeedsStatusBarAppearanceUpdate" not in body(source, "static BOOL axs_hg999_shouldHideSystemStatusBar")

for name, ok in checks.items():
    print(("PASS" if ok else "FAIL"), name)
assert all(checks.values()), "status bar source contract failed"

program = r'''
#include <assert.h>
#include "AxsHG999SystemStatusBarPolicy.h"
int main(void) {
    int samples = 0;
    for (int master = 0; master != 2; ++master)
    for (int option = 0; option != 2; ++option)
    for (int native = 0; native != 2; ++native) {
        bool requested = axs_hg999_systemStatusBarShouldHide(master, option);
        bool actual = requested ? true : native;
        assert(requested == (master && option));
        assert(actual == ((master && option) || native));
        ++samples;
    }
    // Open on A, move to B, disable; the current native state, not A's old state, wins.
    for (int oldNative = 0; oldNative != 2; ++oldNative)
    for (int newNative = 0; newNative != 2; ++newNative) {
        assert(axs_hg999_systemStatusBarShouldHide(true, true));
        bool request = axs_hg999_systemStatusBarShouldHide(true, false);
        assert((request ? true : newNative) == newNative);
        assert(!axs_hg999_systemStatusBarShouldHide(false, true));
        assert(axs_hg999_systemStatusBarShouldHide(true, true));
        ++samples;
    }
    assert(samples == 12);
}
'''
with tempfile.TemporaryDirectory(prefix="hg-status-test-") as d:
    binary = str(Path(d) / "policy")
    subprocess.run(["cc", "-std=c11", "-Wall", "-Wextra", "-Werror", "-I", str(ROOT / "Headers"), "-x", "c", "-", "-o", binary], input=program, text=True, check=True)
    subprocess.run([binary], check=True)
print("PASS compiled production policy: defaults/master/native restore/reopen; not device validation")
