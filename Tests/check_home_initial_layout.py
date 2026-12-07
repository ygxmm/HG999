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
setup = body('- (void)bindPlayer:', cell_hook)
lookup = body('static UIViewController *hg999_homeBindingListForCell(')
scoped = body('static UIViewController *hg999_scopedHomeListForCell(')
prepare = body('static void hg999_prepareHomeBoundPlayer(')
owner = body('static UIViewController *hg999_fullscreenHomeListForCell(')
mount = body('- (void)didMoveToWindow', cell_hook)
present = body('static void hg999_reconcilePlayerCellPresentation(')
checks = {
    '原生绑定一次且在最终协调之前': setup.count('%orig') == 1 and setup.find('%orig') < setup.find('hg999_prepareHomeBoundPlayer(') and '- (void)setModel:' not in cell_hook,
    '实际数据源归属与首项未发布保护': all(x in lookup for x in ['hg999_findActiveHomeFeedListController', 'hg999_listPlayerForController', 'cell.listVCContext', 'adapter.collectionView != collection', 'adapter.viewController != list', 'adapter.isInUpdateBlock', '[adapter objectAtSection:section] != model', 'section != 0', 'collection.isDragging', 'collection.isDecelerating', 'collection.isTracking', 'hg999_rootNavigationHost(root) != root', 'hg999_selectedTabTopController(root) != feed']),
    '开启竖屏同视口才可协调实际绑定': all(x in lookup for x in ['[NSThread isMainThread]', 'hg999_isVideoFullscreenEnabled()', 'hg999_isEnabled', 'model.isEpisodeModel', 'hg999_videoModelIsPortrait(model)', 'CGRectEqualToRect', 'collection.window', 'list.viewIfLoaded.window']),
    '模型始终双向且绑定原生后再次核身份': all(x in lookup for x in ['cell.model != model', 'model.cellView != cell']) and all(x in setup for x in ['self.model == model', 'model.cellView == self', 'self.listVCContext == context']),
    '同步scope不跨回合且finally归还': all(x in prepare for x in ['hg999_homeBindingListForCell(cell, model, YES)', 'hg999_activeHomeBindingScope = scope', 'hg999_activeHomeBindingScope = previous', '@try', '@finally', 'performWithoutAnimation', 'setDisableActions:YES', 'hg999_coordinateCellPlayerRender(cell, NO, NO)']) and not any(x in prepare for x in ['dispatch_async', 'dispatch_after', 'NSTimer', 'CADisplayLink']),
    '写入前核对真实模型列表播放器与媒体归属': all(x in scoped for x in ['scope.cell != cellView', 'cell.model != scope.model', 'cell.vPlayer != scope.player', 'cell.playerSuperView != scope.media', 'hg999_homeBindingListForCell(cell, scope.model, YES) != scope.list']) and 'hg999_scopedHomeListForCell(cellView)' in owner,
    '仍然没有第二个几何写者或直接改原生缓存': not re.search(r'\.(?:frame|bounds|hidden|alpha|portraitVideoSize|currentVideoDataModel)\s*=', lookup + scoped + prepare + setup) and 'setPortraitVideoSize:' not in src and '- (void)setPlayerViewFrame:' not in src and '- (void)setContainerViewFrame:' not in src,
    '挂窗原有路径共用展示协调': 'hg999_prepareHomeFirstFrame' not in mount and 'hg999_reconcilePlayerCellPresentation' in mount and 'hg999_isMountedHomeFirstFrameCell(cellView)' in present and 'hg999_reconcilePlayerCellLayout(cellView)' in present,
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
print('PASS 生产几何、重复事件与原生恢复/foreign写入')
