from pathlib import Path
import os
import re
import shutil
import subprocess
import tempfile

root = Path(os.environ.get('HG999_TEST_ROOT', Path(__file__).resolve().parents[1]))
def read(path):
    p = root / path
    return p.read_text() if p.exists() else ''

page = read('Hooks/AxsHG999SettingsPage.xm')
child = read('Sources/AxsHG999TabBarSettings.m')
items = read('Sources/AxsHG999TabBarItems.m')
settings = read('Sources/AxsHG999FullscreenSetting.m')
hooks = read('Hooks/AxsHG999VideoFullscreen.xm')
private = read('Headers/AxsHG999Private.h')
# Enumerate with the standard library so macOS runners do not need rg.
allhooks = '\n'.join(path.read_text() for path in sorted((root / 'Hooks').rglob('*.xm'))
    if path.is_file())
checks = {
    '独立页面入口保留原五项开关': 'if (section == 1) return 1' in page and
        '底栏隐藏' in page and 'UITableViewCellAccessoryDisclosureIndicator' in page and
        'AxsHG999TabBarSettingsViewController alloc' in page and 'section == 0 ? 5 : 0' in page,
    '子页沿用内缩卡片和动态颜色': all(s in child for s in ['axs_hg999_settingsCardColor()',
        'UIColor.systemGroupedBackgroundColor', 'UIColor.labelColor', 'toggle.onTintColor']),
    '子页继承原导航与全屏设置页身份':
        'AxsHG999TabBarSettingsViewController : AxsHG999SettingsViewController' in private and
        'heightForFooterInSection:' in child and 'UITableViewAutomaticDimension' in child,
    '开关绑定原生type而非row或标题': 'sender.axs_hg999_itemType' in child and
        'setTabBarItemHidden(type.integerValue, sender.isOn)' in child and 'toggle.tag' not in child,
    '写入失败重新读真实值': 'setOn:type ? axs_hg999_isTabBarItemHidden(type.integerValue)' in child,
    '真实模型与按钮按指针关联': all(s in items for s in ['item.tabBarButton != button',
        'indexOfObjectIdenticalTo:', 'item.type == match.type', 'if (match) return nil']),
    '默认显示且配置键不使用显示文案': 'tab_bar_item_hidden_%ld' in settings and
        'defaultValue:@NO' in settings and 'item.type' in items and
        'containsString:' not in items and 'valueForKey:' not in items,
    '轻量刷新不改动透明或视频全屏': 'axs_hg999_refreshTabBarItems();' in settings and
        'void axs_hg999_refreshTabBarItems(void)' in items and 'setNeedsLayout' in items,
    '外部开关变化走主队列同一入口': all(s in items for s in
        ['AxsHG999PreferencesChanged', 'NSOperationQueue.mainQueue', 'dispatch_get_main_queue()']),
    '旧布局前只恢复几何保留hidden，收尾在同一事务提交':
        hooks.count('axs_hg999_restoreTabBarItemGeometry(tabBar);') == 1 and
        hooks.count('axs_hg999_applyTabBarItems(tabBar);') == 1 and 'updateDepth' in hooks and
        'axs_hg999_scheduleTabBarItems' not in hooks,
    '无重复SSTabBar布局Hook': len(re.findall(r'^%hook SSTabBar$', allhooks, re.M)) == 1,
    '重建和更新前归还旧item状态': all(s in hooks for s in
        ['- (void)setItems:(NSArray *)items {', 'animated:(BOOL)animated {',
         '- (void)setupTabBarButtons {', '- (void)updateItem:(id)item index:(long long)index {']),
    '快照使用弱引用并核对模型类型': all(s in items for s in
        ['weak) UIControl *button', 'weak) UIView *parent', 'hadModel', 'saved.item.type != saved.itemType']),
    '逐属性条件恢复且不跨父层恢复坐标': all(s in items for s in
        ['button.superview == saved.parent', 'CGRectEqualToRect(button.bounds, saved.appliedBounds)',
         'CGPointEqualToPoint(button.center, saved.appliedCenter)', 'button.hidden == saved.appliedHidden']),
    '保留缩放变换且不写frame': 'button.transform' not in items and
        not re.search(r'button\.frame\s*=', items) and 'saved.button.center = saved.appliedCenter' in items,
    '不删模型不改点击和选页': not re.search(r'(?:setItems:|removeFromSuperview|setSelectedIndex:|tabBarButtonTappedBlock\s*=|selectedViewController\s*=)', items),
    '布局实际调用已测试生产决策': 'axs_hg999_tabItemSlots(' in items,
    '扩宽或恢复按钮外框后重算原生内容容器':
        '[(id<SSTabBarTextButtonLayoutProtocol>)button updateLayoutConstraints];' in items and
        'respondsToSelector:@selector(updateLayoutConstraints)' in items and
        items.count('axs_hg999_relayoutNativeTabButtonContents(button);') == 1 and
        items.count('axs_hg999_relayoutNativeTabButtonContents(saved.button);') == 1 and
        '- (void)updateLayoutConstraints;' in read('Headers/AxsHG999NativeInterfaces.h'),
    '新模块公共链接集中声明': all(s in private for s in
        ['axs_hg999_applyTabBarItems', 'axs_hg999_restoreTabBarItems', 'axs_hg999_isTabBarItemHidden']),
}
for name, passed in checks.items():
    print(('PASS' if passed else 'FAIL'), name)
if not all(checks.values()):
    raise SystemExit(1)
compiler = shutil.which('clang') or shutil.which('cc')
if not compiler:
    raise SystemExit('No C compiler available: behavior tests not run')
with tempfile.TemporaryDirectory(prefix='hg999-tab-policy-') as tmp:
    binary = str(Path(tmp) / 'policy')
    subprocess.run([compiler, '-std=c11', '-Wall', '-Wextra', '-Werror',
        '-I' + str(root / 'Headers'), str(Path(__file__).with_suffix('.c')), '-lm', '-o', binary], check=True)
    subprocess.run([binary], check=True)
