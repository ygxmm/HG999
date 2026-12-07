from pathlib import Path
import itertools
import os
import re
import shutil
import subprocess
import tempfile

root = Path(os.environ.get('HG999_TEST_ROOT', Path(__file__).resolve().parents[1]))
src = (root / 'Hooks/HG999FullscreenLayout.xm').read_text()

def body(sig, text=src):
    at = text.find(sig)
    if at < 0:
        return ''
    opening = text.find('{', at)
    depth = 1
    for i in range(opening + 1, len(text)):
        depth += (text[i] == '{') - (text[i] == '}')
        if depth == 0:
            return text[opening + 1:i]
    return ''

cell_hook = src.partition('%hook FQVShortVideoPlayerCellView\n')[2].partition('%end')[0]
setup = body('- (void)setModel:', cell_hook)
lookup = body('static UIViewController *hg999_homeInitialSetupList(')
scoped = body('static UIViewController *hg999_initializingHomeListForCell(')
prepare = body('static void hg999_prepareHomeInitialLayout(')
owner = body('static UIViewController *hg999_fullscreenHomeListForCell(')
mount = body('- (void)didMoveToWindow', cell_hook)
present = body('static void hg999_reconcilePlayerCellPresentation(')
checks = {
    '原生setModel一次且在离窗补齐之前': setup.count('%orig') == 1 and setup.find('%orig') < setup.find('hg999_prepareHomeInitialLayout(') and 'hg999_homeInitialSetupList(self, model, NO)' in setup,
    '精确首项归属并排除详情缓存和拖动更新': all(x in lookup for x in ['hg999_findActiveHomeFeedListController', 'hg999_listPlayerForController', 'cell.listVCContext', 'adapter.collectionView != collection', 'adapter.viewController != list', 'adapter.isInUpdateBlock', '[adapter objectAtSection:0] != model', '[adapter sectionForObject:model] != 0', 'collection.visibleCells.count', 'collection.isDragging', 'collection.isDecelerating', 'collection.isTracking', 'hg999_rootNavigationHost(root) != root', 'hg999_selectedTabTopController(root) != feed']),
    '开启竖屏且离窗同尺寸才可处理': all(x in lookup for x in ['[NSThread isMainThread]', 'hg999_isVideoFullscreenEnabled()', 'hg999_isEnabled', 'model.isEpisodeModel', 'hg999_videoModelIsPortrait(model)', 'cell.window', 'cell.superview', 'CGRectEqualToRect', 'collection.window', 'list.viewIfLoaded.window', 'hg999_initialHomeCellAllowed']),
    '原生前空模型和原生后双向绑定分别校验': all(x in lookup for x in ['modelInstalled', 'cell.model != model', 'model.cellView != cell', 'cell.model != nil', 'model.cellView && model.cellView != cell']),
    '同步scope不缓存跨回合任务且finally归还': all(x in prepare for x in ['hg999_homeInitialSetupList(cell, model, YES)', 'hg999_activeHomeInitialLayout = scope', 'hg999_activeHomeInitialLayout = previous', '@try', '@finally', 'performWithoutAnimation', 'setDisableActions:YES', 'hg999_coordinateCellPlayerRender(cell, NO, NO)']) and not any(x in prepare for x in ['dispatch_async', 'dispatch_after', 'NSTimer', 'CADisplayLink']),
    '写入前核对同模型列表播放器与媒体归属': all(x in scoped for x in ['scope.cell != cellView', 'cell.model != scope.model', 'cell.vPlayer != scope.player', 'cell.playerSuperView != scope.media', 'hg999_homeInitialSetupList(cell, scope.model, YES) != scope.list']) and 'hg999_initializingHomeListForCell(cellView)' in owner,
    '不造第二个几何写者或强改UI缓存': not re.search(r'\.(?:frame|bounds|hidden|alpha|portraitVideoSize|currentVideoDataModel)\s*=', lookup + scoped + prepare + setup) and 'setPortraitVideoSize:' not in src and '- (void)setPlayerViewFrame:' not in src and '- (void)setContainerViewFrame:' not in src,
    '挂窗重复首帧分支合并到既有展示协调': 'hg999_prepareHomeFirstFrame' not in mount and 'hg999_reconcilePlayerCellPresentation' in mount and 'hg999_isMountedHomeFirstFrameCell(cellView)' in present and 'hg999_reconcilePlayerCellLayout(cellView)' in present,
}
for name, ok in checks.items():
    print('PASS' if ok else 'FAIL', name)
if not all(checks.values()):
    raise SystemExit(1)

# 提取生产资格/几何/所有权函数编译执行，不用独立的Python实现替代策略。
def definition(sig):
    at = src.index(sig)
    return src[at:src.index('{', at) + 1] + body(sig) + '}\n'
production = ''.join(definition(x) for x in [
    'static BOOL hg999_initialHomeCellAllowed(',
    'static CGRect hg999_fullscreenRenderRect(',
    'static CGRect hg999_originalPlayerRect(',
])
program = '''#include <assert.h>
#include <math.h>
typedef int BOOL;
typedef struct { double x,y; } CGPoint;
typedef struct { double width,height; } CGSize;
typedef struct { CGPoint origin; CGSize size; } CGRect;
static CGRect CGRectMake(double x,double y,double w,double h){return (CGRect){{x,y},{w,h}};}
static int CGRectEqualToRect(CGRect a,CGRect b){return a.origin.x==b.origin.x && a.origin.y==b.origin.y && a.size.width==b.size.width && a.size.height==b.size.height;}
''' + production + '\nint main(void){\n'
for detached, current, same, idle, first, empty in itertools.product([0, 1], repeat=6):
    expected = detached and idle and first and empty and (not current or same)
    program += f'assert(hg999_initialHomeCellAllowed({detached},{current},{same},{idle},{first},{empty})=={int(expected)});\n'
program += '''
CGRect cell=CGRectMake(0,0,393,852),native=CGRectMake(0,0,393,762);
CGRect target=hg999_fullscreenRenderRect(cell);
assert(CGRectEqualToRect(target,cell));
// 同步准备结束后重复挂窗/ready事件尺寸不变，原生基线仍为762。
CGRect baseline=native,current=target;
for(int i=0;i<50;i++){
 baseline=hg999_originalPlayerRect(baseline,target,current);
 assert(CGRectEqualToRect(baseline,native));
 current=target;
}
assert(CGRectEqualToRect(hg999_originalPlayerRect(baseline,target,current),native));
// 第三方/原生新尺寸写入后，撤销不得盖回旧基线。
CGRect foreign=CGRectMake(0,0,393,800);
assert(CGRectEqualToRect(hg999_originalPlayerRect(baseline,target,foreign),foreign));
return 0;}
'''
cc = shutil.which('cc')
assert cc, '必须有主机C编译器'
with tempfile.TemporaryDirectory(prefix='hg999-initial-layout-') as td:
    path = Path(td) / 'policy.c'
    path.write_text(program)
    subprocess.run([cc, '-Wall', '-Wextra', '-Werror', str(path), '-o', str(Path(td) / 'policy')], check=True)
    subprocess.run([str(Path(td) / 'policy')], check=True)
print('PASS 生产64组合、重复事件与原生恢复/foreign写入')
