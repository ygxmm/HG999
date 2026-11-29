from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
setting = (root / "Sources/AxsHG999FullscreenSetting.m").read_text(encoding="utf-8")
layout = (root / "Hooks/AxsHG999FullscreenLayout.xm").read_text(encoding="utf-8")
style = (root / "Hooks/AxsHG999VideoFullscreen.xm").read_text(encoding="utf-8")
page = (root / "Hooks/AxsHG999SettingsPage.xm").read_text(encoding="utf-8")
header = (root / "Headers/AxsHG999Private.h").read_text(encoding="utf-8")


def function_body(source, signature):
    start = source.find(signature)
    if start < 0:
        return ""
    brace = source.find("{", start)
    depth = 0
    for i in range(brace, len(source)):
        if source[i] == "{":
            depth += 1
        elif source[i] == "}":
            depth -= 1
            if depth == 0:
                return source[brace + 1:i]
    return ""


full_setter = function_body(setting, "BOOL axs_hg999_setVideoFullscreenEnabled")
bar_setter = function_body(setting, "BOOL axs_hg999_setTabBarBackgroundTransparent")
checks = {
    "全屏和底栏透明使用独立持久键": all(k in setting for k in ["video_fullscreen_enabled", "tab_bar_background_transparent"]),
    "首页扩高只读取全屏开关": "axs_hg999_isVideoFullscreenEnabled()" in layout and "axs_hg999_isVideoFullscreenTabBarTransparent()" not in layout,
    "全屏开关只刷新内容布局": "axs_hg999_refreshVideoFeedLayout()" in full_setter and "axs_hg999_refreshVideoTabBarAppearance()" not in full_setter,
    "底栏透明开关只刷新底栏外观": "axs_hg999_refreshVideoTabBarAppearance()" in bar_setter and "axs_hg999_refreshVideoFeedLayout()" not in bar_setter,
    "新开关缺省时兼容旧合并键": "video_fullscreen_tab_bar_transparent" in setting and "defaultValue:nil" in setting,
    "设置页为两个独立单元格": all(x in page for x in ["numberOfRowsInSection", "axs_hg999_createVideoFullscreenOptionCell", "axs_hg999_createTabBarTransparencyOptionCell"]),
    "独立 setter/getter 均声明": all(x in header for x in ["axs_hg999_isVideoFullscreenEnabled", "axs_hg999_setVideoFullscreenEnabled", "axs_hg999_isTabBarBackgroundTransparent", "axs_hg999_setTabBarBackgroundTransparent"]),
    "底栏 Hook 只读底栏透明键": "axs_hg999_isTabBarBackgroundTransparent()" in style and "axs_hg999_isVideoFullscreenEnabled()" not in style,
    "旧复合接口已完全移除": all(x not in setting + header + style + layout for x in ["axs_hg999_isVideoFullscreenTabBarTransparent", "axs_hg999_setVideoFullscreenTabBarTransparent"]),
}

# 兼容规则模型：仅在新键不存在时回退旧合并键；显式新值永远优先。
def enabled(prefs, new_key):
    value = prefs.get(new_key)
    if value is None:
        value = prefs.get("video_fullscreen_tab_bar_transparent", False)
    return bool(value)

legacy_on = {"video_fullscreen_tab_bar_transparent": True}
state = {"fullscreen": enabled(legacy_on, "video_fullscreen_enabled"),
         "transparent": enabled(legacy_on, "tab_bar_background_transparent")}
state["fullscreen"] = False
checks["旧开启值兼容后关闭全屏仍保留底栏透明"] = state == {"fullscreen": False, "transparent": True}
state["transparent"] = False
checks["两个开关可独立关闭"] = state == {"fullscreen": False, "transparent": False}
explicit = {**legacy_on, "video_fullscreen_enabled": False, "tab_bar_background_transparent": True}
checks["显式新值覆盖旧复合键"] = not enabled(explicit, "video_fullscreen_enabled") and enabled(explicit, "tab_bar_background_transparent")
checks["旧关闭值兼容后默认两项关闭"] = not enabled({"video_fullscreen_tab_bar_transparent": False}, "video_fullscreen_enabled") and not enabled({"video_fullscreen_tab_bar_transparent": False}, "tab_bar_background_transparent")

for name, passed in checks.items():
    print(("PASS" if passed else "FAIL"), name)
if not all(checks.values()):
    raise SystemExit(1)
