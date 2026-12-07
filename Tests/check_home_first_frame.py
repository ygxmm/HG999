from pathlib import Path
import itertools
import os
import re
import shutil
import subprocess
import tempfile

root = Path(os.environ.get('HG999_TEST_ROOT', Path(__file__).resolve().parents[1]))
src = (root / 'Hooks/HG999FullscreenLayout.xm').read_text()
header = (root / 'Headers/HG999NativeInterfaces.h').read_text()

def body(start, text=src):
    at = text.find(start)
    if at < 0:
        return ''
    opening = text.find('{', at)
    depth = 1
    for i in range(opening + 1, len(text)):
        depth += (text[i] == '{') - (text[i] == '}')
        if not depth:
            return text[opening + 1:i]
    return ''

hook = src.partition('%hook FQVPlayer\n')[2].partition('%end')[0]
ready = body('- (void)videoEngineReadyToDisPlay:', hook)
resolve = body('static UIView *hg999_mountedRenderCellForPlayer(')
home = body('static BOOL hg999_isMountedHomeFirstFrameCell(')
prepare = body('static void hg999_prepareHomeFirstFrame(')
mount = body('- (void)didMoveToWindow', src.partition('%hook FQVShortVideoPlayerCellView\n')[2].partition('%end')[0])
checks = {
    '首帧回调具有精确声明且只注册一次': '- (void)videoEngineReadyToDisPlay:(TTVideoEngine *)engine;' in header and src.count('- (void)videoEngineReadyToDisPlay:') == 1,
    '首帧原生前后都复用同一同步协调器': ready.count('%orig') == 1 and ready.count('hg999_prepareHomeFirstFrame(') == 2 and ready.find('hg999_prepareHomeFirstFrame(') < ready.find('%orig') < ready.rfind('hg999_prepareHomeFirstFrame('),
    '首帧只允许主线程同播放器引擎及同卡模型': all(t in ready for t in ['[NSThread isMainThread]', 'self.videoEngine == engine', 'hg999_mountedRenderCellForPlayer', 'cell.model', 'hg999_isMountedHomeFirstFrameCell']) and all(t in prepare for t in ['cell.model != model', 'player.videoEngine != engine', 'hg999_cellPlayer(cell) != player', 'hg999_mountedRenderCellForPlayer(player) != cell']),
    '唯一挂载解析合并首页和保留分集分支': src.count('static UIView *hg999_mountedRenderCellForPlayer(') == 1 and 'hg999_mountedEpisodeCellForPlayer' not in src and all(t in resolve for t in ['hg999_isActiveEpisodeCell(ancestor)', 'hg999_isMountedHomeFirstFrameCell(ancestor)', 'hg999_cellPlayer(ancestor) == playerView', 'hg999_cellMediaContainer(ancestor) == mediaContainer']),
    '原生播放器布局也能发现首次首页owner': 'hg999_mountedRenderCellForPlayer(playerView)' in body('- (void)layoutSubviews', hook),
    '首页早期资格核对原生双向归属及可见唯一中心': all(t in home for t in ['hg999_fullscreenHomeListForCell', 'model.cellView != cell', 'cell.listVCContext != listPlayer', 'outer.model != model', 'listPlayer.isFullScreen', 'model.isEpisodeModel', 'hg999_videoPlayerCellIsPortrait', 'collection.visibleCells', 'CGRectContainsPoint', 'collection.isDragging', 'collection.isDecelerating', 'collection.isTracking', 'hg999_homeFirstFrameModelAllowed']),
    '首帧不造第二写者且禁隐式动画': all(t in prepare for t in ['hg999_coordinateCellPlayerRender(cell, NO, YES)', 'performWithoutAnimation', 'setDisableActions:YES', '@finally']) and not re.search(r'\.(?:frame|bounds|backgroundColor|hidden|alpha|currentVideoDataModel)\s*=', prepare),
    '首次入窗复用统一展示协调且不重复补高': 'hg999_prepareHomeFirstFrame' not in mount and 'hg999_reconcilePlayerCellPresentation' in mount and 'hg999_isMountedHomeFirstFrameCell(cellView)' in body('static void hg999_reconcilePlayerCellPresentation('),
    '无计时兜底或播放控制写入': not any(t in ready + prepare + home + resolve for t in ['dispatch_after', 'dispatch_async', 'CADisplayLink', 'NSTimer', 'prepareToPlay', 'setCurrentPlaybackTime', 'setMuted', 'snapshotViewAfterScreenUpdates']),
}
for name, ok in checks.items():
    print('PASS' if ok else 'FAIL', name)
if not all(checks.values()):
    raise SystemExit(1)

# 直接编译生产资格函数，不以Python模型替代实际判定。
sig = 'static BOOL hg999_homeFirstFrameModelAllowed('
at = src.index(sig)
production = src[at:src.index('{', at) + 1] + body(sig) + '}'
assertions = []
for current, same, idle, unique in itertools.product([0, 1], repeat=4):
    expected = idle and unique and (not current or same)
    assertions.append(f'assert(hg999_homeFirstFrameModelAllowed({current},{same},{idle},{unique}) == {int(expected)});')
program = '#include <assert.h>\ntypedef int BOOL;\n' + production + '\nint main(void){' + ''.join(assertions) + 'return 0;}'
cc = shutil.which('cc')
assert cc, '必须有主机C编译器'
with tempfile.TemporaryDirectory(prefix='hg999-firstframe-') as td:
    path = Path(td) / 'policy.c'
    path.write_text(program)
    subprocess.run([cc, '-Wall', '-Wextra', '-Werror', str(path), '-o', str(Path(td) / 'policy')], check=True)
    subprocess.run([str(Path(td) / 'policy')], check=True)
print('PASS 生产资格规则16种组合')
