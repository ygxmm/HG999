"""Check the Dynamic Island settings, publication hooks and enable/disable transitions."""
from pathlib import Path
import plistlib
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
switches = (root / "Hooks/AxsHG999SettingsPage.xm").read_text(encoding="utf-8")
prefs = (root / "Sources/AxsHG999FullscreenSetting.m").read_text(encoding="utf-8")
hook_path = root / "Hooks/AxsHG999DynamicIsland.xm"
source = hook_path.read_text(encoding="utf-8") if hook_path.exists() else ""
policy = root / "Headers/AxsHG999DynamicIslandPolicy.h"


def body(text, signature):
    start = text.find(signature)
    if start < 0:
        return ""
    start = text.index("{", start)
    level = 1
    for end in range(start + 1, len(text)):
        level += (text[end] == "{") - (text[end] == "}")
        if level == 0:
            return text[start + 1:end]
    return ""


pref_read = body(prefs, "BOOL axs_hg999_isDynamicIslandBlocked(void)")
pref_write = body(prefs, "BOOL axs_hg999_setDynamicIslandBlocked(BOOL blocked)")
media = body(source, "- (void)setNowPlayingInfo:")
refresh = body(source, "static void axs_hg999_updateDynamicIsland(void)")
checks = {
    "独立开关显示、回读并复用偏好写入": all(x in switches for x in (
        'AxsHG999DynamicIslandOptionRow', '@"屏蔽上灵动岛"',
        'axs_hg999_setDynamicIslandBlocked(sender.isOn)', 'axs_hg999_isDynamicIslandBlocked()'))
        and 'block_dynamic_island' in prefs and 'defaultValue:@NO' in pref_read
        and 'axs_hg999_writeBooleanPreference(axs_hg999_blockDynamicIslandKey, blocked)' in pref_write,
    "发布入口仅在红果进程接入": plistlib.loads((root / "AxsHG999.plist").read_bytes())["Filter"]["Bundles"]
        == ["com.phoenix.video"] and 'com.phoenix.video' in source,
    "播放信息在媒体发布口依据当前开关清空或原样发布": (
        source.count('%hook MPNowPlayingInfoCenter\n') == 1
        and 'axs_hg999_shouldBlockDynamicIsland() ? nil : info' in media
        and '%orig(' in media and 'MediaPlayer' in (root / 'Makefile').read_text()),
    "红果实时活动创建调用原生授权入口": (
        'axs_hg999_shouldBlockDynamicIsland() ? NO : %orig' in
        body(source, '- (BOOL)areSystemActivitiesEnabled')
        and 'if (!axs_hg999_shouldBlockDynamicIsland())' in
        body(source, '- (void)startDynamicActivity')
        and 'if (!axs_hg999_shouldBlockDynamicIsland())' in
        body(source, '- (void)startDynamicRealtimeWithActivityType:')),
    "设置变更只在有效状态转换时结束现有活动或恢复发布": (
        all(x in refresh for x in ('axs_hg999_dynamicIslandTransition(',
            'AxsHG999DynamicIslandBlock', 'AxsHG999DynamicIslandResume',
            'axs_hg999_clearActivityCards()', 'axs_hg999_refreshNativeNowPlaying()'))
        and 'center.nowPlayingInfo = nil' in source
        and 'endAllActivitiesAsync' in source and 'endDynamicActivityAll' in source
        and 'AxsHG999PreferencesChanged' in source),
    "恢复取原生当前播放来源": (
        'center.playingPlayer' in source and '[center refreshNowPlayingInfo]' in source),
    "生产代码避开音频、进度与播放命令": not re.search(
        r'\bAVAudioSession\b|\bsetMuted:|\bseekToTime:|\bsetPlaybackState:|\bMPRemoteCommandCenter\b|\bendReceivingRemoteControlEvents\b|dispatch_sync', source),
    "专项回归纳入现有构建": 'Tests/check_dynamic_island.py' in (root / '.github/workflows/build.yml').read_text(),
}
for name, passed in checks.items():
    print(('PASS' if passed else 'FAIL'), name, flush=True)
if not all(checks.values()):
    raise SystemExit(1)

program = r'''
#include <assert.h>
#include "AxsHG999DynamicIslandPolicy.h"

int main(void) {
    assert(!axs_hg999_dynamicIslandShouldBlock(false, false));
    assert(!axs_hg999_dynamicIslandShouldBlock(true, false));
    assert(!axs_hg999_dynamicIslandShouldBlock(false, true));
    assert(axs_hg999_dynamicIslandShouldBlock(true, true));

    bool applied = false;
    assert(axs_hg999_dynamicIslandTransition(&applied, false) == AxsHG999DynamicIslandNoChange);
    assert(axs_hg999_dynamicIslandTransition(&applied, true) == AxsHG999DynamicIslandBlock);
    assert(applied);
    assert(axs_hg999_dynamicIslandTransition(&applied, true) == AxsHG999DynamicIslandNoChange);
    assert(axs_hg999_dynamicIslandTransition(&applied, false) == AxsHG999DynamicIslandResume);
    assert(!applied);
    assert(axs_hg999_dynamicIslandTransition(&applied, false) == AxsHG999DynamicIslandNoChange);
    assert(axs_hg999_dynamicIslandTransition(&applied, true) == AxsHG999DynamicIslandBlock);
    assert(axs_hg999_dynamicIslandTransition(&applied,
           axs_hg999_dynamicIslandShouldBlock(false, true)) == AxsHG999DynamicIslandResume);
}
'''
assert policy.exists()
with tempfile.TemporaryDirectory() as work:
    src = Path(work) / "dynamic_island.c"
    binary = Path(work) / "dynamic_island"
    src.write_text(program, encoding="utf-8")
    subprocess.run(["cc", "-std=c11", "-Wall", "-Wextra", "-Werror", "-I", str(root / "Headers"),
                    str(src), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
print("PASS 生产策略覆盖默认、总开关、重复通知及开关往返")
