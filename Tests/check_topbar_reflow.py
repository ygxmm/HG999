from pathlib import Path
import os
import re
import subprocess
import tempfile

root = Path(os.environ.get('HG999_TEST_ROOT', Path(__file__).resolve().parents[1]))
s = (root / 'Hooks/HG999TopBar.xm').read_text()
request = s.split('static void hg999_requestTopBarLayout(void) {', 1)[1].split('\n}', 1)[0]
apply = s.split('static void hg999_applyTopBarLayout(SSHGBookStoreCategoryTitleView *title) {', 1)[1].split('\n%hook', 1)[0]
restore = apply.split('if (!next.hidden) {', 1)[1].split('} else {', 1)[0]
hide = apply.split('} else {', 1)[1]
options = s.partition('NSArray<NSDictionary *> *hg999_topBarItemOptions(void) {')[2].partition('\nstatic HG999TopBarPlan hg999_topBarOptionPlan')[0]
known = re.findall(r'@\{@"type": @(\d+), @"title": @"([^"]+)"\}', s)
novel_identity = -2**63
catalogued_novel = '@{@"type": @(HG999_TOP_BAR_NOVEL_OPTION), @"title": @"小说"}' in s
checks = {
    '没有首页或原生栏目未加载时仍有六个可配置项': known == [
        ('55', '合集'), ('45', '关注'), ('36', '漫剧'), ('39', '真人剧'), ('16', '推荐')]
        and catalogued_novel and 'return known;' in options and 'hg999_knownTopBarOptions()' in options,
    '支持同一原生栏目协议的不同模型，不再以具体模型类清空设置': all(x in s for x in (
        'objc_getProtocol("SSBookStoreTabModelProtocol")', '[model conformsToProtocol:protocol]',
        'respondsToSelector:@selector(tabType)', 'respondsToSelector:@selector(title)'))
        and 'objc_lookUpClass("SSBookStoreTabModel")' not in s,
    '小说只绑定当前首页模型的唯一精确标题，不猜原生编号或扫描视图': all(x in s for x in (
        'if (found != NSNotFound) return NSNotFound;', '[title isEqualToString:@"小说"]',
        'top_bar_novel_hidden', 'hg999_topBarOptionRequested(', 'HG999_TOP_BAR_NOVEL_OPTION'))
        and 'containsString:' not in s and 'UILabel' not in s and 'allWindows' not in s,
    '显示优先使用实时原生栏目，补齐缺席项并保留原生相对顺序': all(x in options for x in (
        'models[i].title', 'hg999_knownTopBarTitle(type)',
        'known.reverseObjectEnumerator', '[options insertObject:entry atIndex:insertionIndex]')),
    '缺席项读取独立保存值，写入与按钮状态共用同一可写规则': all(x in s for x in (
        'return hg999_topBarPreference([HG999Config hg999_shared], type);',
        'hg999_canWriteTopBarOption(plan, index, known, hidden)',
        'hg999_canSetTopBarItem(type, !hg999_isTopBarItemHidden(type))',
        'if (!hg999_canSetTopBarItem(type, hidden)) return NO;', 'top_bar_item_hidden_%ld')),
    '补齐配置项不参加布局计划或追加原生栏目': 'hg999_knownTopBar' not in apply
        and 'hg999_topBarItemOptions' not in apply and 'setTabModels:' not in s,
    '设置写入后同步进入既有布局入口，不等偶然滚动': '[title setNeedsLayout]' in request and '[title layoutIfNeeded]' in request,
    '相同掩码仍核对实际可见卡片，不能直接跳过': '!hg999_topBarCellsNeedCommit(owned)' in apply and all(x in s for x in ['collection.visibleCells', '[collection indexPathForCell:cell]', 'CGRect actual = cell.frame']),
    '尺寸变化不能复用旧提交': '!CGSizeEqualToSize(layout.committedBoundsSize, collection.bounds.size)' in s and 'layout.committedBoundsSize = collection.bounds.size' in hide,
    '隐藏/重排：原生状态刷新后再重载并提交几何': hide.index('[title refreshState]') < hide.index('[collection reloadData]') < hide.index('[layout invalidateLayout]') < hide.index('[collection layoutIfNeeded]'),
    '全部恢复：原生状态刷新后再重载并提交几何': restore.index('[title refreshState]') < restore.index('[collection reloadData]') < restore.index('[native invalidateLayout]') < restore.index('[collection layoutIfNeeded]'),
    '原生刷新/重用后复核同一布局入口': bool(re.search(r'- \(void\)refreshState\s*\{\s*%orig;\s*hg999_applyTopBarLayout\(self\);', s)),
    '提交防重入且无计时器/延迟补写': 'if (updating) return;' in apply and 'updating = YES;' in apply and 'updating = NO;' in apply and not re.search(r'dispatch_after|NSTimer|performSelector:.*afterDelay', s),
    '已删除推荐固定锚点和专用拓扑限制，所有栏目统一整组居中': 'recommendationTrailing' not in s and 'recommendationWidth' not in s and 'types[plan.count - 1] != 16' not in s and 'metrics->trailing = [title getContentEdgeInsetRight]' in s,
    '删除整行均分宽度并保留逐项原生几何': 'minimumWidth' not in s and 'layout.metrics = metrics' in s and 'metrics->widths[i] = labelWidth' in s,
    '只有一个首页标题Hook和一个提交协调器': s.count('%hook SSHGBookStoreCategoryTitleView') == 1 and s.count('static void hg999_applyTopBarLayout(') == 1,
    '偏移归属绑定到同一首页标题/数据源/布局，非首页列表透传': all(x in s for x in ['static HG999TopBarLayout *hg999_ownedTopBarCollection', 'title.collectionView != collection', 'collection.superview != title', 'collection.delegate != (id)title', 'collection.dataSource != (id)title', 'if (!layout) return;']),
    '实际偏移与动画目标走同一几何约束，不禁用合法溢出滚动': s.count('%hook FQRJXCategoryCollectionView') == 1 and 'hg999_constrainedContentOffset:offset] : offset' in s and 'hg999_topBarOffset(offset.x, content.width, CGRectGetWidth(collection.bounds))' in s,
    '最终布局也检查实际屏幕偏移，绕过公开setter的UIKit写入不漏检': bool(re.search(r'%hook FQRJXCategoryCollectionView[\s\S]*- \(void\)layoutSubviews\s*\{\s*%orig;[\s\S]*?hg999_normalizeTopBarOffset\(self\);', s)) and 'hg999_normalizeTopBarOffset(collection);' in apply,
}
for label, passed in checks.items():
    print(('PASS ' if passed else 'FAIL ') + label)
if not all(checks.values()):
    raise SystemExit(1)
# 依据生产源码已核对的合并次序，回放缺席、重排、同名和未知栏目。
known_rows = [(int(type_), title) for type_, title in known] + [(novel_identity, '小说')]

def merged_native_rows(native):
    counts = {type_: sum(row[0] == type_ for row in native) for type_, _ in native}
    novel = [i for i, row in enumerate(native) if row[1] == '小说']
    novel_index = novel[0] if len(novel) == 1 else None
    return [(novel_identity if i == novel_index else type_,
             title or dict(known_rows).get(type_) or f'顶栏项目 {type_}')
            for i, (type_, title) in enumerate(native) if counts[type_] == 1]

def merge_options(native):
    options = merged_native_rows(native)
    insertion = len(options)
    for entry in reversed(known_rows):
        index = next((i for i, row in enumerate(options) if row[0] == entry[0]), None)
        if index is None:
            options.insert(insertion, entry)
        else:
            insertion = index
    return options

assert merge_options([]) == known_rows
assert merge_options([(39, '真人剧'), (16, '推荐')]) == known_rows
assert merge_options([(55, ''), (45, ''), (16, '')]) == known_rows
for native in (known_rows[:-1][::-1], [(88, '同名'), (16, '同名'), (39, '真人剧')],
               [(55, '合集'), (55, '重复'), (45, '关注'), (89, '')],
               [(16, '推荐'), (101, '小说'), (39, '真人剧')],
               [(101, '小说'), (102, '小说'), (16, '推荐')]):
    output = merge_options(native)
    assert len(output) == len({type_ for type_, _ in output})
    assert set(dict(known_rows)) <= set(dict(output))
    unique_native = merged_native_rows(native)
    assert [row for row in output if row[0] in dict(unique_native)] == unique_native
assert sum(type_ == novel_identity for type_, title in merge_options([(101, '小说')])) == 1
print('PASS 五项已知编号、小说预配置及其它实时栏目并集；不代替 UIKit 验收')

with tempfile.TemporaryDirectory(prefix='hg999-topbar-reflow-') as tmp:
    binary = Path(tmp) / 'topbar-policy'
    subprocess.run(['clang', '-std=c11', '-Wall', '-Wextra', '-Werror', '-I' + str(root / 'Headers'), str(root / 'Tests/check_topbar_items.c'), '-lm', '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
print('PASS source-order contracts and host geometry tests; not a substitute for device switch/return verification')
