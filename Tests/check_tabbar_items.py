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
options_builder = items.partition('NSArray<NSDictionary *> *axs_hg999_tabBarItemOptions(void) {')[2].partition('\nstatic BOOL axs_hg999_horizontal(')[0]
layout_writer = items.partition('static void axs_hg999_reconcileTabBarItems(')[2]
presets = re.findall(r'@\{@"type": @(\d+), @"title": @"([^"]+)"\}', options_builder)
checks = {
    '五个已确认的栏目与原生 type 一一对应': presets == [
        ('7', '首页'), ('0', '剧场'), ('5', '商城'), ('2', '福利'), ('4', '我的')],
    '优先登记真实按钮和标题，按 type 插入缺席的预设': (
        'axs_hg999_nativeItemButtons(bar)' in options_builder and
        'axs_hg999_modelForTabButton(bar, button)' in options_builder and
        'item.title' in options_builder and
        options_builder.index('axs_hg999_nativeItemButtons(bar)') < options_builder.find('presets.reverseObjectEnumerator') and
        'return [option[@"type"] isEqualToNumber:type];' in options_builder and
        'if (index == NSNotFound) [options insertObject:preset atIndex:insertionIndex];' in options_builder and
        'else insertionIndex = index;' in options_builder),
    '同一栏目只显示名称并沿用 type 配置': (
        '开关在对应栏目出现时生效' in child and
        'cell.textLabel.text = [@"隐藏" stringByAppendingString:option[@"title"]];' in child and
        '预设' not in child and '@"preset"' not in items and
        'setTabBarItemHidden(type, hidden)' in child and
        'requested[i] = item && axs_hg999_isTabBarItemHidden(item.type);' in layout_writer and
        'axs_hg999_nativeItemButtons(bar)' in layout_writer and
        'axs_hg999_tabBarItemOptions(' not in layout_writer and
        '"preset"' not in layout_writer),
    '底栏隐藏入口和功能开关共存': 'if (section == 1) return 3' in page and
        '底栏隐藏' in page and 'UITableViewCellAccessoryDisclosureIndicator' in page and
        'AxsHG999TabBarSettingsViewController alloc' in page and
        'section == 0 ? AxsHG999BooleanOptionCount : 0' in page,
    '子页沿用内缩卡片和动态颜色': all(s in child for s in ['axs_hg999_settingsCardColor()',
        'UIColor.systemGroupedBackgroundColor', 'UIColor.labelColor', 'toggle.onTintColor']),
    '子页继承原导航与全屏设置页身份':
        'AxsHG999TabBarSettingsViewController : AxsHG999SettingsViewController' in private and
        'AxsHG999TopBarSettingsViewController : AxsHG999TabBarSettingsViewController' in private and
        'heightForFooterInSection:' in child and 'UITableViewAutomaticDimension' in child,
    '顶栏和底栏共用卡片组件但数据互相独立': all(s in child for s in
        ['axs_hg999_tabBarItemOptions()', 'axs_hg999_topBarItemOptions()',
         'axs_hg999_setTopBarItemHidden(type, hidden)']) and
        '顶栏隐藏' in child,
    '每个顶栏栏目绑定原生 type，禁止全部关闭': all(s in child for s in
        ['axs_hg999_writeBarItem:type.integerValue hidden:sender.isOn',
         'axs_hg999_canChangeBarItem:type.integerValue']) and
        'toggle.tag' not in child,
    '写入失败回读各自栏位真实值': 'setOn:type ? [self axs_hg999_barItemHidden:type.integerValue]' in child and
        'axs_hg999_barItemHidden:' in child,
    '真实模型与按钮按指针关联': all(s in items for s in ['item.tabBarButton != button',
        'indexOfObjectIdenticalTo:', 'item.type == match.type', 'if (match) return nil']),
    '默认显示且配置键不使用显示文案': 'tab_bar_item_hidden_%ld' in settings and
        'defaultValue:@NO' in settings and 'item.type' in items and
        'containsString:' not in items and 'valueForKey:' not in items,
    '轻量刷新不改动透明或视频全屏': 'axs_hg999_refreshTabBarItems();' in settings and
        'void axs_hg999_refreshTabBarItems(void)' in items and 'setNeedsLayout' in items,
    '外部开关变化走主队列同一入口': all(s in items for s in
        ['AxsHG999PreferencesChanged', 'NSOperationQueue.mainQueue', 'dispatch_get_main_queue()']),
    '单一同步提交，无延迟回写': hooks.count('axs_hg999_applyTabBarItems(tabBar);') == 1 and
        'axs_hg999_scheduleTabBarItems' not in hooks and 'updateDepth' in hooks,
    '无重复SSTabBar布局Hook': len(re.findall(r'^%hook SSTabBar$', allhooks, re.M)) == 1,
    '重建和更新前归还横向约束': hooks.count('axs_hg999_prepareTabBarItemsForRebuild(self);\n    %orig;') == 4,
    '只替换横向约束，不写按钮几何或内部约束':
        'axs_hg999_isNativeChain(content, buttons, native)' in items and
        '[NSLayoutConstraint deactivateConstraints:native]' in items and
        '[NSLayoutConstraint activateConstraints:slots]' in items and
        not re.search(r'\.(?:frame|bounds|center|transform)\s*=(?!=)|updateLayoutConstraints', items),
    '不删模型不改点击和选页': not re.search(r'(?:setItems:|removeFromSuperview|setSelectedIndex:|tabBarButtonTappedBlock\s*=|selectedViewController\s*=)', items),
    '布局实际调用已测试生产决策': 'axs_hg999_tabItemSlots(0, 1,' in items and
        'constraintEqualToAnchor:content.widthAnchor multiplier:widths[i]' in items,
    '重复布局保留原约束实例，显隐仅在值改变时写入': all(s in items for s in
        ['axs_hg999_sameButtons(state.buttons, buttons)', '[state.visible isEqualToIndexSet:visible]',
         '[active indexOfObjectIdenticalTo:c]', 'if (!keep)',
         'if (!button.hidden) button.hidden = YES;',
         'if (![nextHidden containsObject:button] && button.hidden) button.hidden = NO;']),
    '只恢复当前容器仍拥有的旧约束，不覆盖原生新约束':
        'button.superview == content' in items and
        '!axs_hg999_horizontalChain(content, state.buttons).count' in items and
        '[NSLayoutConstraint activateConstraints:state.native]' in items,
    '顶栏工作只访问首页原生栏目模型': all(s in read('Hooks/AxsHG999TopBar.xm') for s in
        ['SSVideoSeriesFeedViewController', 'SSHGBookStoreCategoryTitleView', 'SSBookStoreTabModel', 'tabModels']),
    '只用独立布局出口并保留栏目索引': 'getTargetCellFrame:' in read('Hooks/AxsHG999TopBar.xm') and
        'tabModels' in read('Hooks/AxsHG999TopBar.xm') and
        'selectedViewController' not in read('Hooks/AxsHG999TopBar.xm'),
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
