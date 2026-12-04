from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
s = (root / 'Hooks/AxsHG999TopBar.xm').read_text()
request = s.split('static void axs_hg999_requestTopBarLayout(void) {', 1)[1].split('\n}', 1)[0]
apply = s.split('static void axs_hg999_applyTopBarLayout(SSHGBookStoreCategoryTitleView *title) {', 1)[1].split('\n%hook', 1)[0]
restore = apply.split('if (!next.hidden) {', 1)[1].split('} else {', 1)[0]
hide = apply.split('} else {', 1)[1]
checks = {
    '设置写入后同步进入既有布局入口，不等偶然滚动': '[title setNeedsLayout]' in request and '[title layoutIfNeeded]' in request,
    '相同掩码仍核对实际可见卡片，不能直接跳过': '!axs_hg999_topBarCellsNeedCommit(owned)' in apply and all(x in s for x in ['collection.visibleCells', '[collection indexPathForCell:cell]', 'CGRect actual = cell.frame']),
    '尺寸变化不能复用旧提交': '!CGSizeEqualToSize(layout.committedBoundsSize, collection.bounds.size)' in s and 'layout.committedBoundsSize = collection.bounds.size' in hide,
    '隐藏/重排：原生状态刷新后再重载并提交几何': hide.index('[title refreshState]') < hide.index('[collection reloadData]') < hide.index('[layout invalidateLayout]') < hide.index('[collection layoutIfNeeded]'),
    '全部恢复：原生状态刷新后再重载并提交几何': restore.index('[title refreshState]') < restore.index('[collection reloadData]') < restore.index('[native invalidateLayout]') < restore.index('[collection layoutIfNeeded]'),
    '原生刷新/重用后复核同一布局入口': bool(re.search(r'- \(void\)refreshState\s*\{\s*%orig;\s*axs_hg999_applyTopBarLayout\(self\);', s)),
    '提交防重入且无计时器/延迟补写': 'if (updating) return;' in apply and 'updating = YES;' in apply and 'updating = NO;' in apply and not re.search(r'dispatch_after|NSTimer|performSelector:.*afterDelay', s),
    '推荐锚点取接管前原生实际屏幕坐标，后续复用同一锚点': all(x in s for x in ['CGRectGetMaxX(frame) - collection.contentOffset.x', 'layoutAttributesForItemAtIndexPath:path', 'metrics->trailing = owned.recommendationTrailing', 'layout.recommendationTrailing = metrics.trailing', 'metrics->widths[plan.count - 1] = recommendationWidth']),
    '删除整行均分宽度并保留逐项原生几何': 'minimumWidth' not in s and 'layout.metrics = metrics' in s and 'metrics->widths[i] = labelWidth' in s,
    '只有一个首页标题Hook和一个提交协调器': s.count('%hook SSHGBookStoreCategoryTitleView') == 1 and s.count('static void axs_hg999_applyTopBarLayout(') == 1,
    '偏移归属绑定到同一首页标题/数据源/布局，非首页列表透传': all(x in s for x in ['static AxsHG999TopBarLayout *axs_hg999_ownedTopBarCollection', 'title.collectionView != collection', 'collection.superview != title', 'collection.delegate != (id)title', 'collection.dataSource != (id)title', 'if (!layout) return;']),
    '实际偏移与动画目标走同一几何约束，不禁用合法溢出滚动': s.count('%hook FQRJXCategoryCollectionView') == 1 and 'axs_hg999_constrainedContentOffset:offset] : offset' in s and 'axs_hg999_topBarOffset(offset.x, content.width, CGRectGetWidth(collection.bounds))' in s,
    '最终布局也检查实际屏幕偏移，绕过公开setter的UIKit写入不漏检': bool(re.search(r'%hook FQRJXCategoryCollectionView[\s\S]*- \(void\)layoutSubviews\s*\{\s*%orig;[\s\S]*?axs_hg999_normalizeTopBarOffset\(self\);', s)) and 'axs_hg999_normalizeTopBarOffset(collection);' in apply,
}
for label, passed in checks.items():
    print(('PASS ' if passed else 'FAIL ') + label)
if not all(checks.values()):
    raise SystemExit(1)
with tempfile.TemporaryDirectory(prefix='hg999-topbar-reflow-') as tmp:
    binary = Path(tmp) / 'topbar-policy'
    subprocess.run(['clang', '-std=c11', '-Wall', '-Wextra', '-Werror', '-I' + str(root / 'Headers'), str(root / 'Tests/check_topbar_items.c'), '-lm', '-o', str(binary)], check=True)
    subprocess.run([str(binary)], check=True)
print('PASS source-order contracts and host geometry tests; not a substitute for device switch/return verification')
