"""首页设置接线检查和主机事件模型；不代表 UIKit 或真机验收。"""
from itertools import product
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


def read(path):
    target = ROOT / path
    return target.read_text(encoding="utf-8") if target.exists() else ""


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


page = read("Hooks/AxsHG999SettingsPage.xm")
home = read("Sources/AxsHG999HomeSettings.m")
prefs = read("Sources/AxsHG999FullscreenSetting.m")
config = read("Sources/AxsHG999Config.m")
header = read("Headers/AxsHG999Private.h")
reload = body(config, "- (void)axs_hg999_reload")
changed = body(home, "- (void)axs_hg999_homeSettingSwitchChanged:")
checks = {
    "Sources wildcard 自动编入首页设置，无需改 Makefile":
        "$(wildcard Hooks/*.xm Sources/*.m)" in read("Makefile") and bool(home),
    "主功能末尾追加状态栏开关，既有开关与隐藏首页入口保留":
        "AxsHG999DynamicIslandOptionRow = 5" in page
        and "AxsHG999WelfarePendantOptionRow = 6" in page
        and "AxsHG999SystemStatusBarOptionRow = 7" in page
        and "AxsHG999BooleanOptionCount = AxsHG999SystemStatusBarOptionRow + 1" in page
        and "if (section == 1) return 3;" in page,
    "隐藏首页分类可压栈打开并沿用现有导航身份":
        '@"隐藏首页"' in page
        and "AxsHG999HomeSettingsViewController alloc" in page
        and "AxsHG999HomeSettingsViewController : AxsHG999SettingsViewController" in header
        and '[self.navigationController pushViewController:page animated:YES]' in page,
    "首页子页三行顺序为作者、榜单、系列剧横条":
        "AxsHG999HomeAuthorDeclarationOptionRow = 0" in home
        and "AxsHG999HomeRankBannerOptionRow = 1" in home
        and "AxsHG999HomeSeriesBannerOptionRow = 2" in home
        and "AxsHG999HomeOptionCount = AxsHG999HomeSeriesBannerOptionRow + 1" in home
        and "return section == 0 ? AxsHG999HomeOptionCount : 0;" in home
        and '@"隐藏作者声明"' in home and '@"隐藏榜单横条"' in home
        and '@"隐藏系列剧横条"' in home
        and "indexPath.row == AxsHG999HomeOptionCount - 1" in home,
    "作者声明 AI 文字仍归同项并通过专用 gate 按所有首页视频处理":
        "shouldAddAiUsageView" in (ROOT / "Hooks/AxsHG999HomeElements.xm").read_text(encoding="utf-8")
        and "axs_hg999_hideHomeAuthorDeclarationEnabled()" in (ROOT / "Hooks/AxsHG999HomeElements.xm").read_text(encoding="utf-8")
        and "作者声明项" in home and "所有视频卡片" in home
        and "不限当前播放作品或提示文案" in home,
    "作者声明说明为整个选中首页列表，不绑定当前播放 videoId":
        "当前选中首页列表中所有视频卡片" in home
        and "不限当前播放作品或提示文案" in home,
    "原生开关沿用动态卡片、橙色与无选择样式": all(token in home for token in (
        "UISwitch", "UIControlEventValueChanged", "UITableViewCellSelectionStyleNone",
        "axs_hg999_settingsCardColor()", "UIColor.labelColor", "cornerRadius = 9.0",
        "(233.0 / 255.0)", "(126.0 / 255.0)", "(49.0 / 255.0)",
        "toggle.tag = indexPath.row", "toggle.accessibilityLabel = cell.textLabel.text")),
    "每次进入子页重读开关，失败回滚真实配置而非取反":
        "[super viewWillAppear:animated]" in home and "[self.tableView reloadData]" in home
        and "if (!saved)" in changed
        and "axs_hg999_isHideHomeAuthorDeclarationEnabled()" in changed
        and "axs_hg999_isHideHomeRankBannerEnabled()" in changed
        and "axs_hg999_isHideHomeSeriesBannerEnabled()" in changed
        and "axs_hg999_setHideHomeSeriesBannerEnabled(sender.isOn)" in changed
        and "!sender.isOn" not in changed,
    "主开关或外部偏好重载在主队列调用统一刷新":
        "self.snapshot = axs_hg999_readPreferences();" in reload
        and "dispatch_async(dispatch_get_main_queue()" in reload
        and "axs_hg999_refreshHomeElementVisibility();" in reload,
    "首页设置模块不注册 Hook、不实现第二条可见性刷新":
        "%hook" not in home and "void axs_hg999_refreshHomeElementVisibility(" not in home,
}

for suffix, key in (("AuthorDeclaration", "hide_home_author_declaration"),
                    ("RankBanner", "hide_home_rank_banner"),
                    ("SeriesBanner", "hide_home_series_follow_banner")):
    raw = "axs_hg999_isHideHome" + suffix + "Enabled"
    effective = "axs_hg999_hideHome" + suffix + "Enabled"
    setter = "axs_hg999_setHideHome" + suffix + "Enabled"
    key_symbol = "axs_hg999_hideHome" + suffix + "Key"
    read_body = body(prefs, "BOOL " + raw + "(void)")
    enabled_body = body(prefs, "BOOL " + effective + "(void)")
    write_body = body(prefs, "BOOL " + setter + "(BOOL enabled)")
    checks[key + " 独立默认关闭且不回退旧合并键"] = (
        '@"' + key + '"' in prefs and "defaultValue:@NO" in read_body
        and "isKindOfClass:NSNumber.class" in read_body and key_symbol in read_body
        and "legacy" not in read_body and "booleanPreference" not in read_body)
    checks[key + " 有效值只在主开关与该项同时开启时为真"] = (
        "axs_hg999_isEnabled]" in enabled_body and "&& " + raw + "()" in " ".join(enabled_body.split()))
    checks[key + " 保存成功才刷新且失败直接返回"] = (
        "axs_hg999_writeBooleanPreference(" + key_symbol + ", enabled)" in write_body
        and write_body.find("return NO;") >= 0
        and write_body.find("return NO;") < write_body.find("axs_hg999_refreshHomeElementVisibility();")
        and "return YES;" in write_body)
    checks[key + " 界面读原始配置，写独立 setter"] = (
        raw + "()" in home and setter + "(sender.isOn)" in changed)
    checks[key + " 公共声明唯一集中在 Private.h"] = all(
        header.count(signature) == 1 for signature in (
            "BOOL " + raw + "(void);", "BOOL " + effective + "(void);",
            "BOOL " + setter + "(BOOL enabled);"))
checks["刷新接口以 C linkage 在唯一声明头公开"] = (
    header.count("void axs_hg999_refreshHomeElementVisibility(void);") == 1
    and 'extern "C" {' in header)


class HomeSettingsModel:
    """与上方源码契约绑定的串行事件模型，不执行 Objective-C/UIKit。"""
    keys = ("hide_home_author_declaration", "hide_home_rank_banner",
            "hide_home_series_follow_banner")

    def __init__(self, values=None):
        self.disk = dict(values or {})
        self.snapshot = dict(self.disk)
        self.refreshes = 0

    def raw(self, row):
        value = self.snapshot.get(self.keys[row], False)
        return bool(value) if isinstance(value, (bool, int, float)) else False

    def effective(self, row):
        master = self.snapshot.get("enabled", True)
        master = bool(master) if isinstance(master, (bool, int, float)) else True
        return master and self.raw(row)

    def set(self, row, value, save_ok=True):
        if not save_ok:
            return False, self.raw(row)
        self.disk[self.keys[row]] = value
        self.snapshot = dict(self.disk)
        self.refreshes += 1
        return True, self.raw(row)

    def reload_master(self, enabled):
        self.disk["enabled"] = enabled
        self.snapshot = dict(self.disk)
        self.refreshes += 1


for master, author, rank, series in product((False, True), repeat=4):
    model = HomeSettingsModel(dict(zip(("enabled",) + HomeSettingsModel.keys,
                                       (master, author, rank, series))))
    checks[f"主开关={master} 作者={author} 榜单={rank} 系列={series} 真值表"] = (
        tuple(model.effective(row) for row in range(3)) ==
        (master and author, master and rank, master and series))
model = HomeSettingsModel({"video_fullscreen_tab_bar_transparent": True})
checks["升级旧全屏开启值不打开任一首页开关"] = not any(model.raw(row) for row in range(3))
model.set(0, True)
checks["只开作者声明不影响榜单、系列与旧键"] = (
    model.raw(0) and not model.raw(1) and not model.raw(2)
    and model.disk["video_fullscreen_tab_bar_transparent"])
model.set(1, True)
model.set(2, True)
model.set(0, False)
checks["关闭作者声明不改变榜单和系列横条"] = (
    not model.raw(0) and model.raw(1) and model.raw(2))
old_disk, old_refreshes = dict(model.disk), model.refreshes
checks["写入失败回滚且不改磁盘、不刷新"] = (
    model.set(2, False, save_ok=False) == (False, True)
    and model.disk == old_disk and model.refreshes == old_refreshes)
model.reload_master(False)
checks["主开关关闭停用效果但保留三项原始开关"] = (
    all(model.raw(row) for row in (1, 2))
    and not any(model.effective(row) for row in range(3)))
model.reload_master(True)
checks["主开关重新开启恢复各项保留状态"] = (
    not model.effective(0) and model.effective(1) and model.effective(2))
reopened = HomeSettingsModel(model.disk)
checks["重新加载后三个键保持各自状态"] = (
    not reopened.raw(0) and reopened.raw(1) and reopened.raw(2))
invalid = HomeSettingsModel({HomeSettingsModel.keys[0]: "YES",
                             HomeSettingsModel.keys[1]: [],
                             HomeSettingsModel.keys[2]: "on"})
checks["错误类型不被当成开启"] = not any(invalid.raw(row) for row in range(3))

for name, passed in checks.items():
    print(("PASS" if passed else "FAIL"), name)
if not all(checks.values()):
    raise SystemExit(1)
