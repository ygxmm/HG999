"""Static ObjC wiring + host replay using production C geometry; not device UI proof."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
source = (root / 'Hooks/AxsHG999FullscreenLayout.xm').read_text()
native = (root / 'Headers/AxsHG999NativeInterfaces.h').read_text()


def function(signature, text=source):
    start = text.index(signature)
    opening = text.index('{', start)
    depth = 1
    for end in range(opening + 1, len(text)):
        depth += (text[end] == '{') - (text[end] == '}')
        if not depth:
            return text[start:end + 1]
    raise AssertionError(signature)


def hook(name):
    return source.split('%hook ' + name + '\n')[1].split('%end')[0]


controls = function('static void axs_hg999_reconcilePlayerCellControls(')
owner = function('static FQVShortVideoPlayerCellView *axs_hg999_mountedCellForPlayerControl(')
cell = function('static void axs_hg999_reconcilePlayerCellLayout(')
late = function('- (void)layoutSubviews', hook('FQVShortVideoVPlayerControlView'))
exit_body = function('- (void)didExitFullscreen', hook('FQVShortVideoListVCLandscapeComponent'))
checks = {
    '退出完成与控件晚布局接入同一协调器，不能等待 cell 再布局': all(
        'axs_hg999_reconcilePlayerCellControls(' in text for text in (cell, late, exit_body)),
    '两个新增回调均在原生处理后提交': all(
        text.index('%orig;') < text.index('axs_hg999_reconcilePlayerCellControls(')
        for text in (late, exit_body)),
    '原控件几何入口已抽出，没有叠加第二套写入':
        source.count('static void axs_hg999_reconcilePlayerCellControls(') == 1
        and 'axs_hg999_applyPlayerControlGeometry(' in controls
        and 'axs_hg999_restoreCellControlGeometry(' in controls
        and 'axs_hg999_applyPlayerControlGeometry(' not in cell
        and all('frame =' not in text for text in (late, exit_body)),
    '控件重排防重入且异常也释放，回收时拒绝重新绑定': all(token in controls for token in (
        'guard.applying', 'axs_hg999_recyclingPlayerCellKey',
        'axs_hg999_reconcilingPlayerControlsKey', '@try', '@finally',
        'axs_hg999_reconcilingPlayerControlsKey, nil')),
    '控件晚布局只从实际同窗挂载树解析当前作品，不缓存旧 owner': all(token in owner for token in (
        'controlView.window', 'controlView.superview', 'ancestor = ancestor.superview',
        'cell.vPlayerControlView == control', 'cell.window == control.window',
        'control.videoDataModel == cell.model', 'control.listVCContext == context',
        'FQVShortVideoListPlayer', 'cell.model == listPlayer.currentVideoDataModel'))
        and not any(token in owner for token in ('objc_setAssociatedObject', 'playerRenderBinding')),
    '全屏退出只处理原上下文当前首页，不通过延迟捕获旧模型': all(token in exit_body for token in (
        'context != self.listVCContext', 'list.listPlayer != listPlayer',
        'listPlayer.isFullScreen', '[[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled]', 'axs_hg999_isVideoFullscreenEnabled()',
        'axs_hg999_findActiveHomeFeedListController(axs_hg999_homePortraitFeedController()) != list',
        'axs_hg999_videoCollectionForList(list)', 'collection.window != list.view.window',
        'FQVShortVideoDataModel *model = outer.model', 'FQVShortVideoPlayerCellView *cell = model.cellView',
        'model != listPlayer.currentVideoDataModel', '[cell isDescendantOfView:outer]',
        'cell.listVCContext != context', 'axs_hg999_mountedCellForPlayerControl(controlView) != cell'))
        and not re.search(r'dispatch_|NSTimer|CADisplayLink', exit_body + late),
    '根 frame 相等仍收尾内部原生约束，后续原生晚写也会重新协调':
        exit_body.index('axs_hg999_reconcilePlayerCellControls(cell);') <
        exit_body.index('[controlView setNeedsLayout]') < exit_body.index('[controlView layoutIfNeeded]')
        and 'axs_hg999_reconcilePlayerCellControls(cell)' in late,
    '不切全屏状态、不改页槽/底栏/画面、不重启播放':
        not re.search(r'setIsFullScreen\s*:|\.isFullScreen\s*=|scrollTo|playVideo|updatePlayerLayout|'
                      r'videoSize\s*=|collectionView\.frame\s*=|tabBar\.frame\s*=', late + exit_body + controls)
        and 'coordinateCellPlayerRender' not in late + exit_body,
    '原有画面、控件和渐变协调顺序不变':
        cell.index('axs_hg999_coordinateCellPlayerRender(') <
        cell.index('axs_hg999_reconcilePlayerCellControls(') <
        cell.index('axs_hg999_reconcileHomeBottomGradient('),
    '新增 selector 有同版集中声明且每个 Hook 只注册一次':
        '@interface FQVShortVideoListVCLandscapeComponent : FQVShortVideoListVCComponent' in native
        and '- (void)didExitFullscreen;' in native
        and source.count('%hook FQVShortVideoListVCLandscapeComponent\n') == 1
        and source.count('%hook FQVShortVideoVPlayerControlView\n') == 1,
}
for name, passed in checks.items():
    print(('PASS ' if passed else 'FAIL ') + name)
if not all(checks.values()):
    raise SystemExit(1)

# Only the four extracted C functions below execute production code. The Python
# identity/snapshot/callback model is an explicit host abstraction of the inspected
# ObjC wiring, NOT execution of UIKit, Logos hooks, or device constraint timing.
import ctypes
from dataclasses import dataclass
from collections import namedtuple

prelude = r'''
#include <math.h>
typedef double CGFloat;
typedef int BOOL;
typedef struct { CGFloat x, y; } CGPoint;
typedef struct { CGFloat width, height; } CGSize;
typedef struct { CGPoint origin; CGSize size; } CGRect;
#define MIN(a,b) ((a)<(b)?(a):(b))
static CGFloat CGRectGetMaxY(CGRect r) { return r.origin.y + r.size.height; }
static BOOL CGRectEqualToRect(CGRect a, CGRect b) {
    return a.origin.x == b.origin.x && a.origin.y == b.origin.y &&
           a.size.width == b.size.width && a.size.height == b.size.height;
}
'''
geometry = '\n'.join(function(signature) for signature in (
    'static CGRect axs_hg999_playerControlRect(',
    'static CGFloat axs_hg999_landscapeControlHeightLimit(',
    'static BOOL axs_hg999_shouldRestorePlayerControlRect(',
    'static CGRect axs_hg999_originalPlayerRect(',
))
exports = r'''
CGRect control_target(CGRect r, double h) { return axs_hg999_playerControlRect(r,h); }
double landscape_limit(CGRect r, CGRect bar, double h) {
    return axs_hg999_landscapeControlHeightLimit(r,bar,h);
}
int can_restore(CGRect oldCell, CGRect cell, CGRect current, CGRect applied) {
    return axs_hg999_shouldRestorePlayerControlRect(oldCell,cell,current,applied);
}
CGRect original_rect(CGRect baseline, CGRect applied, CGRect current) {
    return axs_hg999_originalPlayerRect(baseline,applied,current);
}
'''
Rect = namedtuple('Rect', 'x y width height')
FULL = Rect(0, 0, 393, 852)
LIMITED = Rect(0, 0, 393, 762)
BAR = Rect(0, 768, 393, 84)


class Point(ctypes.Structure):
    _fields_ = [('x', ctypes.c_double), ('y', ctypes.c_double)]


class Size(ctypes.Structure):
    _fields_ = [('width', ctypes.c_double), ('height', ctypes.c_double)]


class CRect(ctypes.Structure):
    _fields_ = [('origin', Point), ('size', Size)]


def c_rect(rect):
    return CRect(Point(rect.x, rect.y), Size(rect.width, rect.height))


def rect(value):
    return Rect(value.origin.x, value.origin.y, value.size.width, value.size.height)


@dataclass(frozen=True)
class Snapshot:
    owner: int
    control: int
    parent: int
    model: int
    cell_bounds: Rect
    baseline: Rect
    applied: Rect


class LayoutFailure(RuntimeError):
    pass


@dataclass
class Model:
    # IDs stand for object identities, not equal model titles/contents.
    master: bool = True
    feature: bool = True
    home: bool = True
    full: bool = False
    modal: bool = False
    mounted: bool = True
    descendant: bool = True
    same_window: bool = True
    list_owned: bool = True
    collection_owned: bool = True
    owner: int = 1
    control: int = 11
    cell_control: int = 11
    parent: int = 1
    model: int = 101
    current_model: int = 101
    control_model: int = 101
    context: int = 201
    list_context: int = 201
    control_context: int = 201
    captured_context: int = 201
    cell_bounds: Rect = FULL
    frame: Rect = FULL
    progress: float = 852
    snapshot: object = None
    recycling: bool = False
    render_applying: bool = False
    guard: bool = False
    fail_next_layout: bool = False
    writes: int = 0
    layouts: int = 0
    transactions: int = 0
    blocked_nested: int = 0
    depth: int = 0
    max_depth: int = 0

    def mounted_owner(self):
        return (self.mounted and self.descendant and self.same_window and
                self.cell_control == self.control and self.model != 0 and
                self.model == self.current_model == self.control_model and
                self.context == self.control_context)

    def owns(self):
        state = self.snapshot
        return bool(state and self.model and state.model == self.model and
                    state.owner == self.owner and state.control == self.control and
                    state.parent and state.parent == self.parent and self.descendant and
                    lib.can_restore(c_rect(state.cell_bounds), c_rect(self.cell_bounds),
                                    c_rect(self.frame), c_rect(state.applied)))

    def native_control_layout(self):
        # Synchronous callback, not just an applying=True/False simulation:
        # native internals first, then the same post-orig owner/reconcile route.
        self.depth += 1
        self.max_depth = max(self.max_depth, self.depth)
        assert self.depth < 8, 'unbounded host-model layout recursion'
        try:
            self.layouts += 1
            self.progress = self.frame.y + self.frame.height
            if self.fail_next_layout:
                self.fail_next_layout = False
                raise LayoutFailure('injected native layout exception')
            if self.mounted_owner():
                self.reconcile()
        finally:
            self.depth -= 1

    def write_frame(self, target):
        self.frame = target
        self.writes += 1
        self.native_control_layout()

    def reconcile(self):
        if self.recycling or self.render_applying or self.guard:
            if self.guard:
                self.blocked_nested += 1
            return
        self.guard = True
        self.transactions += 1
        try:
            owns = self.owns()
            baseline = self.snapshot.baseline if owns else self.frame
            # Model only this bug's landscape route. Off/non-home/transition
            # means heightLimit=0 -> restore; it is NOT an early no-op.
            eligible = (self.master and self.feature and self.home and
                        self.cell_bounds.height > 762.5 and self.descendant and
                        self.model == self.current_model and self.model != 0 and
                        self.context == self.list_context and not self.full and
                        not self.modal and self.mounted and self.same_window and
                        self.parent == self.owner and self.collection_owned)
            limit = lib.landscape_limit(c_rect(baseline), c_rect(BAR), 762) if eligible else 0
            if limit > 0:
                target = rect(lib.control_target(c_rect(baseline), limit))
                if self.frame == target:
                    if not owns:
                        self.snapshot = None
                    return
                self.snapshot = Snapshot(self.owner, self.control, self.parent, self.model,
                                         self.cell_bounds, baseline, target)
                self.write_frame(target)
            else:
                state = self.snapshot
                self.snapshot = None  # production clears before native layout/reentry
                if not owns:
                    return
                target = rect(lib.original_rect(c_rect(state.baseline),
                                               c_rect(state.applied), c_rect(self.frame)))
                if target != self.frame:
                    self.write_frame(target)
        finally:
            self.guard = False

    def exit_completed(self):
        # The production exit hook is disabled in either off state; an ordinary
        # cell/control refresh still routes to restore instead of creating state.
        if (self.captured_context != self.context or not self.list_owned or self.full or
                not self.master or not self.feature or not self.home or
                not self.collection_owned or not self.same_window or
                self.context != self.list_context or not self.mounted_owner()):
            return
        self.reconcile()
        self.native_control_layout()  # even when root frame was already equal


def correct(state):
    assert state.frame == LIMITED and state.progress == 762
    assert state.snapshot and not state.guard and state.depth == 0


def clamped():
    state = Model()
    state.reconcile()
    correct(state)
    assert state.writes == 1 and state.blocked_nested == 1 and state.max_depth == 1
    return state


def run_scenarios():
    # Direct checks execute production rect/restore code, not Python equivalents.
    assert rect(lib.control_target(c_rect(FULL), 762)) == LIMITED
    assert lib.can_restore(c_rect(FULL), c_rect(FULL), c_rect(LIMITED), c_rect(LIMITED))
    assert not lib.can_restore(c_rect(FULL), c_rect(LIMITED), c_rect(LIMITED), c_rect(LIMITED))
    native_new = Rect(0, 4, 393, 740)
    assert rect(lib.original_rect(c_rect(FULL), c_rect(LIMITED), c_rect(native_new))) == native_new

    s = Model(full=True)
    s.reconcile()
    assert s.frame == FULL and s.writes == 0 and s.snapshot is None
    s.full = False
    s.exit_completed()  # no subsequent cell-layout event is supplied
    correct(s)
    s.frame = FULL  # later native writer, not a plugin write
    s.native_control_layout()
    correct(s)
    assert s.writes == 2
    s.progress = 852  # equal root, stale native internals
    before = s.writes
    s.exit_completed()
    correct(s)
    assert s.writes == before
    print('PASS host model: late flag, late native frame, equal-root native internals')

    s = Model(modal=True)
    s.exit_completed()
    assert s.frame == FULL and not s.snapshot and s.writes == 0
    s.modal = False
    s.native_control_layout()
    correct(s)
    print('PASS host model: transient modal gate then a real control-layout event')

    # Exit hooks are intentionally gated off; normal cell/control refresh is the
    # route which restores an already-owned snapshot in the off state.
    for master, feature in ((False, True), (True, False), (False, False)):
        s = clamped()
        s.master, s.feature = master, feature
        before = (s.writes, s.layouts, s.snapshot)
        s.exit_completed()
        assert (s.writes, s.layouts, s.snapshot) == before
        s.native_control_layout()
        assert s.frame == FULL and s.progress == 852 and s.snapshot is None
        assert s.writes == 2 and s.blocked_nested == 2 and not s.guard
        s.native_control_layout()
        assert s.writes == 2 and s.snapshot is None
    print('PASS host model: owned snapshot -> either/both switches off -> restore and clear')

    s = clamped()
    s.frame = native_new
    s.feature = False
    s.reconcile()
    assert s.frame == native_new and s.snapshot is None and s.writes == 1
    # The production ownership guard must also refuse changed cell bounds.
    s = clamped()
    s.cell_bounds = LIMITED
    s.master = False
    s.reconcile()
    assert s.frame == LIMITED and s.snapshot is None and s.writes == 1
    print('PASS production restore policy + host model: preserve newer native frame/bounds')

    # A different current model must not receive the old model's baseline.
    s = clamped()
    old_snapshot = s.snapshot
    s.model = s.current_model = s.control_model = 102
    s.feature = False
    s.reconcile()
    assert old_snapshot.model != s.model
    assert s.frame == LIMITED and s.snapshot is None and s.writes == 1
    # The old exit callback belongs to the old context, not the rebound cell.
    s = Model(context=202, list_context=202, control_context=202, captured_context=201)
    s.exit_completed()
    assert s.writes == s.layouts == 0 and s.snapshot is None
    print('PASS host model: old-model snapshot cleared without restore; stale exit context ignored')

    for field, stale in (('control_model', 100), ('control_context', 200),
                         ('cell_control', 12), ('current_model', 102),
                         ('same_window', False), ('mounted', False)):
        s = Model()
        setattr(s, field, stale)
        s.native_control_layout()
        assert s.writes == 0 and s.transactions == 0 and s.snapshot is None, field
        before = s.layouts
        s.exit_completed()
        assert s.writes == 0 and s.layouts == before, field
    # Even with an existing snapshot, a control still bound to the old model
    # must not drive a write; the later cell refresh can retire that snapshot.
    s = clamped()
    old_snapshot = s.snapshot
    s.model = s.current_model = 102  # control_model deliberately remains 101
    s.native_control_layout()
    s.exit_completed()
    assert s.writes == 1 and s.snapshot is old_snapshot
    s.master = False
    s.reconcile()
    assert s.snapshot is None and s.writes == 1 and s.frame == LIMITED
    print('PASS host model: control self-binding/current model/window/mount gates')

    s = clamped()  # apply synchronously called native_layout -> same post-orig route
    assert s.transactions == 1 and s.blocked_nested == 1 and s.depth == 0
    s.feature = False
    s.reconcile()  # restore synchronously invokes that identical nested route
    assert s.writes == 2 and s.transactions == 2 and s.blocked_nested == 2
    assert s.snapshot is None and not s.guard and s.max_depth == 1
    for field in ('recycling', 'render_applying', 'guard'):
        s = clamped()
        setattr(s, field, True)
        before = (s.writes, s.transactions, s.snapshot)
        s.reconcile()
        assert (s.writes, s.transactions, s.snapshot) == before, field
        assert getattr(s, field), 'a skipped transaction must not clear another guard'
    print('PASS host model: synchronous apply/restore reentry blocked; recycle/render guards preserved')

    s = Model(fail_next_layout=True)
    try:
        s.reconcile()
    except LayoutFailure:
        pass
    else:
        raise AssertionError('apply exception was not delivered')
    assert not s.guard and s.depth == 0 and s.frame == LIMITED and s.snapshot
    s.exit_completed()  # retry can enter again, even though root already matches
    correct(s)
    assert s.transactions >= 2 and s.writes == 1
    s.feature = False
    s.fail_next_layout = True
    try:
        s.reconcile()
    except LayoutFailure:
        pass
    else:
        raise AssertionError('restore exception was not delivered')
    assert not s.guard and s.depth == 0 and s.frame == FULL and s.snapshot is None
    s.feature = True
    s.exit_completed()
    correct(s)
    assert s.writes == 3
    print('PASS host model: apply/restore native exceptions release guard and allow next transaction')

    s = Model()
    for _ in range(2):
        s.full = True
        s.frame = FULL
        s.native_control_layout()
        assert s.frame == FULL and s.snapshot is None
        s.full = False
        s.exit_completed()
        correct(s)
    assert s.writes == 2 and not s.guard and s.depth == 0
    print('PASS host model: two complete exits converge without drift or replaying old geometry')

with tempfile.TemporaryDirectory(prefix='hg999-return-host-') as folder:
    path = Path(folder)
    c_source = path / 'return.c'
    shared = path / 'return.so'
    c_source.write_text(prelude + geometry + exports)
    cc = shutil.which('clang') or shutil.which('cc')
    assert cc, 'C compiler required'
    subprocess.run([cc, '-std=c11', '-Wall', '-Wextra', '-Werror', '-shared', '-fPIC',
                    str(c_source), '-lm', '-o', str(shared)], check=True)
    lib = ctypes.CDLL(str(shared))
    lib.control_target.argtypes = [CRect, ctypes.c_double]
    lib.control_target.restype = CRect
    lib.landscape_limit.argtypes = [CRect, CRect, ctypes.c_double]
    lib.landscape_limit.restype = ctypes.c_double
    lib.can_restore.argtypes = [CRect, CRect, CRect, CRect]
    lib.can_restore.restype = ctypes.c_int
    lib.original_rect.argtypes = [CRect, CRect, CRect]
    lib.original_rect.restype = CRect
    run_scenarios()
print('PASS host-only model + four extracted production C policies; NOT UIKit/device evidence')
