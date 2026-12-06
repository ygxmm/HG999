"""Check the welfare settings and native hook wiring, then replay the production visibility policy."""
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
source = (ROOT / "Hooks/AxsHG999WelfarePendant.xm").read_text()
settings = (ROOT / "Hooks/AxsHG999SettingsPage.xm").read_text()
prefs = (ROOT / "Sources/AxsHG999FullscreenSetting.m").read_text()
header = (ROOT / "Headers/AxsHG999NativeInterfaces.h").read_text()
all_hooks = "\n".join(path.read_text() for path in (ROOT / "Hooks").glob("*.xm"))

assert 'static NSString * const axs_hg999_blockWelfarePendantKey = @"block_welfare_pendant";' in prefs
assert 'axs_hg999_valueForKey:axs_hg999_blockWelfarePendantKey defaultValue:@NO' in prefs
assert 'axs_hg999_writeBooleanPreference(axs_hg999_blockWelfarePendantKey, blocked)' in prefs
assert 'axs_hg999_isEnabled] &&\n        axs_hg999_isWelfarePendantBlocked()' in source
assert 'AxsHG999WelfarePendantOptionRow = 6' in settings
assert 'sender.tag == AxsHG999WelfarePendantOptionRow' in settings
assert 'axs_hg999_setWelfarePendantBlocked(sender.isOn)' in settings
assert 'cell.textLabel.text = @"屏蔽福利挂件";' in settings
assert '[toggle setOn:axs_hg999_isWelfarePendantBlocked() animated:NO];' in settings
assert 'AxsHG999PreferencesChanged' in source and '[NSOperationQueue mainQueue]' in source
assert '[NSHashTable weakObjectsHashTable]' in source
assert 'axs_hg999_refreshWelfarePendant(view, NO);' in source

views = {
    "SSWelfarePendantCloseView",
    "SSPendantAssembleView",
    "SSCyberStudioPendantAssembleView",
    "SSWelfareGoldCoinPendantView",
    "SSWelfarePendantCircleView",
    "SSWelfarePendantBookCouponView",
    "SSWelfarePendantHiddenArrowView",
    "SSWelfareKmpHoverBridgeView",
}
hooks = re.findall(r'^%hook (\w+)\n(.*?)^%end$', source, re.M | re.S)
assert len(hooks) == len(views) and {name for name, _ in hooks} == views
for name, body in hooks:
    assert all_hooks.count(f"%hook {name}\n") == 1, name
    assert f"@interface {name} : UIView" in header, name
    assert ('%orig;\n    axs_hg999_welfarePendantMovedToWindow(self);' in body and
            '%orig(axs_hg999_welfarePendantNativeHidden(self, hidden));' in body), name
    methods = re.findall(r'^- \(void\)(\w+)', body, re.M)
    if name == 'SSWelfareKmpHoverBridgeView':
        assert methods == ['didMoveToWindow', 'setHidden', 'bindPendantView',
                           'syncBridgeStateWithPendantView'], name
        assert body.count('%orig;\n    axs_hg999_welfarePendantMovedToWindow(self);') == 3
    else:
        assert methods == ['didMoveToWindow', 'setHidden'], name
        assert f'class_getSuperclass(objc_lookUpClass("{name}")) == viewClass' in source, name

bridge = source.split('static BOOL axs_hg999_bridgeOwnsPendant(', 1)[1].split('\nstatic BOOL', 1)[0]
for manager in ('SSWelfareShortVideoPendantManager', 'SSWelfareGlobalPendantManager',
                'SSWelfareListenPendantManager'):
    assert f'[owner isKindOfClass:objc_lookUpClass("{manager}")]' in bridge
assert all(check in bridge for check in (
    'UIView *bound = bridge.pendantView', 'bound.window != bridge.window',
    '[(id<AxsHG999WelfareBridgeOwner>)owner kmpHoverBridgeView] != bridge',
    'child != bridge', 'siblings.count != 1 || siblings.firstObject != child',
))
assert 'class_getSuperclass(bridgeClass) == viewClass' in source
assert 'class_getInstanceMethod(bridgeClass, @selector(bindPendantView:))' in source
assert 'class_getInstanceMethod(bridgeClass, @selector(syncBridgeStateWithPendantView:forceLayout:))' in source
assert source.count('&& axs_hg999_welfarePendantCanHide(view)') == 2

program = r'''
#include <assert.h>
#include "AxsHG999WelfarePendantPolicy.h"

int main(void) {
    AxsHG999WelfarePendantVisibility first = {0};
    AxsHG999WelfarePendantVisibility second = {0};
    // Enable after mounting a visible view. Repeated refreshes see the plugin's value.
    assert(!axs_hg999_welfarePendantHidden(&first, false, false, false));
    assert(axs_hg999_welfarePendantHidden(&first, true, false, false));
    assert(axs_hg999_welfarePendantHidden(&first, true, false, true));
    assert(!axs_hg999_welfarePendantHidden(&first, false, false, true));
    // A native hide during suppression must still be honored after disabling.
    assert(axs_hg999_welfarePendantHidden(&first, true, false, false));
    assert(axs_hg999_welfarePendantHidden(&first, true, true, true));
    assert(axs_hg999_welfarePendantHidden(&first, false, false, true));
    // A native show is withheld until suppression ends, even if already hidden.
    assert(axs_hg999_welfarePendantHidden(&first, true, false, true));
    assert(axs_hg999_welfarePendantHidden(&first, true, true, false));
    assert(axs_hg999_welfarePendantHidden(&first, true, false, true));
    assert(!axs_hg999_welfarePendantHidden(&first, false, false, true));
    // The same view can move to another window, and other views retain their own state.
    assert(axs_hg999_welfarePendantHidden(&first, true, false, false));
    assert(axs_hg999_welfarePendantHidden(&second, true, false, true));
    assert(!axs_hg999_welfarePendantHidden(&first, false, false, true));
    assert(axs_hg999_welfarePendantHidden(&first, true, false, false));
    assert(!axs_hg999_welfarePendantHidden(&first, false, false, true));
    assert(axs_hg999_welfarePendantHidden(&second, false, false, true));
    assert(!first.suppressed && !second.suppressed);
}
'''
with tempfile.TemporaryDirectory() as folder:
    binary = Path(folder) / "welfare-visibility"
    subprocess.run(["cc", "-std=c11", "-Wall", "-Wextra", "-Werror", "-I", str(ROOT / "Headers"),
                    "-x", "c", "-", "-o", str(binary)], input=program, text=True, check=True)
    subprocess.run([str(binary)], check=True)
print("PASS 福利挂件开关、专属视图及原生显隐恢复")
