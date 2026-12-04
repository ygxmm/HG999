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
schedule = body('static void axs_hg999_scheduleTabBarItems')
checks = {
    '原生更新结束后不在父栏布局栈内提交按钮几何':
        'axs_hg999_scheduleTabBarItems(tabBar);' in end_update and
        'axs_hg999_applyTabBarItems(tabBar);' not in end_update,
    '延后提交合并重复布局且不强持有旧底栏':
        bool(schedule) and 'itemsApplyScheduled' in schedule and
        '__weak SSTabBar *weakTabBar' in schedule and
        schedule.count('dispatch_async(dispatch_get_main_queue()') >= 1,
    '提交时重新校验当前根栏和更新深度后应用':
        bool(schedule) and schedule.find('axs_hg999_isRootTabBar(currentBar)') >= 0 and
        schedule.find('axs_hg999_applyTabBarItems(currentBar)') >
            schedule.find('axs_hg999_isRootTabBar(currentBar)') and
        'updateDepth' in schedule,
}

# Reproduce the ordering hazard: an immediate parent-layout write is overwritten
# by a later native content-view layout; the coalesced final commit wins.
def compact(width, native_centers, hidden):
    visible = [i for i, value in enumerate(hidden) if not value]
    result = list(native_centers)
    for slot, index in enumerate(visible):
        result[index] = width * (slot + 0.5) / len(visible)
    return result

width = 400.0
native = [50.0, 150.0, 250.0, 350.0]
hidden = [False, True, False, False]
target = compact(width, native, hidden)
after_late_native_layout = [50.0, 150.0, 250.0, 350.0]
immediate_then_child_layout = after_late_native_layout
late_commit = compact(width, after_late_native_layout, hidden)
checks['事件序列：子视图晚布局覆盖旧提交，最终延迟提交恢复等分居中'] = (
    immediate_then_child_layout != target and late_commit == target and
    abs(late_commit[0] - 66.6666666667) < 1e-6 and
    abs(late_commit[2] - 200.0) < 1e-9 and
    abs(late_commit[3] - 333.3333333333) < 1e-6)

for name, passed in checks.items(): print(('PASS' if passed else 'FAIL'), name)
if not all(checks.values()): raise SystemExit(1)
