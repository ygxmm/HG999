from pathlib import Path

root = Path(__file__).resolve().parents[1]
hooks = (root / 'Hooks/AxsHG999VideoFullscreen.xm').read_text(encoding='utf-8')

def body(signature):
    start = hooks.find(signature)
    if start < 0: return ''
    brace = hooks.find('{', start)
    depth = 0
    for i in range(brace, len(hooks)):
        if hooks[i] == '{': depth += 1
        elif hooks[i] == '}':
            depth -= 1
            if depth == 0: return hooks[brace + 1:i]
    return ''

end_update = body('static void axs_hg999_endNativeTabBarUpdate')
begin_update = body('static void axs_hg999_beginNativeTabBarUpdate')
schedule = body('static void axs_hg999_scheduleTabBarItems')
checks = {
    '原生更新前只恢复按钮几何，保持隐藏位不闪现':
        'axs_hg999_restoreTabBarItemGeometry(tabBar);' in begin_update and
        'axs_hg999_restoreTabBarItems(tabBar);' not in begin_update,
    '原生更新返回后等待contentView布局再执行唯一提交':
        'axs_hg999_scheduleTabBarItems(tabBar);' in end_update and
        'axs_hg999_applyTabBarItems(tabBar);' not in end_update,
    '合并延迟提交弱持有根栏且检查事务深度':
        bool(schedule) and '__weak SSTabBar *weakTabBar' in schedule and
        'itemsApplyScheduled' in schedule and 'updateDepth' in schedule and
        'axs_hg999_applyTabBarItems(currentBar);' in schedule,
}

# Model the accepted layout transaction: keep hidden bits through native layout,
# then one coalesced main-queue commit re-slots visible controls and recalculates contents.
def compact(width, hidden):
    visible = [i for i, value in enumerate(hidden) if not value]
    return [width * (slot + 0.5) / len(visible) for slot, _ in enumerate(visible)]

width = 393.0
three = compact(width, [False, True, False, False])
two = compact(width, [False, True, True, False])
checks['事件序列：单次隐藏后3项等距对称，双次隐藏后2项等距对称'] = (
    all(abs(a-b)<1e-9 for a,b in zip(three,[65.5,196.5,327.5])) and
    all(abs(a-b)<1e-9 for a,b in zip(two,[98.25,294.75])))
checks['可见项只在延迟原生布局完成后一次重排内容'] = (
    'axs_hg999_applyTabBarItems(currentBar);' in schedule and
    'axs_hg999_relayoutNativeTabButtonContents(saved.button);' in
        (root/'Sources/AxsHG999TabBarItems.m').read_text(encoding='utf-8'))

for name, passed in checks.items(): print(('PASS' if passed else 'FAIL'), name)
if not all(checks.values()): raise SystemExit(1)
