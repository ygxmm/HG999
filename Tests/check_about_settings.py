"""Source contracts for the two information rows and their bundled text."""
import ast
from pathlib import Path
import re

ROOT = Path(__file__).resolve().parents[1]
page = (ROOT / "Hooks/AxsHG999SettingsPage.xm").read_text()
dialog = (ROOT / "Sources/AxsHG999AboutDialog.m").read_text()
license_text = (ROOT / "LICENSE").read_text()
makefile = (ROOT / "Makefile").read_text()

embedded = dialog.split("static NSString * const AxsHG999LicenseText =", 1)[1].split(";\n", 1)[0]
assert ''.join(ast.literal_eval(s) for s in re.findall(r'@("(?:\\.|[^"\\])*")', embedded)) == license_text
assert re.search(r'AxsHG999LicenseDate\s*=\s*@"2026-12-05"', dialog)
assert 'AxsHG999AboutSection = 2;' in page and 'AxsHG999LicenseRow = 1;' in page
assert 'if (section == AxsHG999AboutSection) return AxsHG999LicenseRow + 1;' in page
assert 'license ? @"开源协议" : @"关于插件"' in page
assert 'license ? @"MIT License" : axs_hg999_packageVersion()' in page
assert 'axs_hg999_showAboutDialog(self, indexPath.row == AxsHG999LicenseRow)' in page
assert 'AXS_HG999_PACKAGE_VERSION=$(THEOS_PACKAGE_BASE_VERSION)' in makefile
assert 'axs_hg999_packageVersion()' in dialog and '本插件代码由 AI 编写。' in dialog
assert '维护者：ygxmm' in dialog and 'Copyright (c) 2026 ygxmm\n' in license_text
assert 'https://github.com/ygxmm/HG999' in dialog and 'openURL:url options:@{}' in dialog
assert 'UIModalPresentationOverFullScreen' in dialog and 'presenter.presentedViewController' in dialog
assert 'scroll.contentLayoutGuide' in dialog and 'header addArrangedSubview:date' in dialog
for subpage in ('Sources/AxsHG999HomeSettings.m', 'Sources/AxsHG999TabBarSettings.m'):
    assert 'numberOfSectionsInTableView' in (ROOT / subpage).read_text()
print('PASS: HG999 关于分组、构建版本、仓库跳转及完整 MIT 正文')
