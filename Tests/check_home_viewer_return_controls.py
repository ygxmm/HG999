from pathlib import Path
import os,subprocess,tempfile
root=Path(os.environ.get('HG999_TEST_ROOT',Path(__file__).resolve().parents[1]));src=(root/'Hooks/HG999FullscreenLayout.xm').read_text()
def body(sig):
 at=src.find(sig)
 if at<0:return ''
 op=src.index('{',at);depth=1
 for i in range(op+1,len(src)):
  depth+=(src[i]=='{')-(src[i]=='}')
  if not depth:return src[op+1:i]
 return ''
def definition(sig):
 at=src.index(sig);return src[at:src.index('{',at)+1]+body(sig)+'}\n'
policySig='static BOOL hg999_shouldPreserveHomeControlTransition('
policy=body(policySig);route=body('static UIViewController *hg999_pushedHomeControlListForCell(')
controls=body('static void hg999_reconcilePlayerCellControls(');apply=body('static void hg999_applyPlayerControlGeometry(')
framePolicy=body('static BOOL hg999_controlFrameMatchesSnapshot(')
state=src.partition('@interface HG999PlayerControlGeometry : NSObject')[2].partition('@end')[0]
checks={
 '仅在同根导航压入独立观看列表时保留':all(x in route for x in ['root.navigationController','[stack containsObject:root]','navigation.topViewController != root','hg999_retainedHomeFeedController(root)','hg999_selectedTabTopController(root) != feed','hg999_activeEpisodeListController()','episodePlayer == listPlayer']),
 '同一首页列表、model、cell、控件与父视图':all(x in route for x in ['listPlayer.viewController != list','listPlayer.currentVideoDataModel != model','model.cellView != cell','cell.listVCContext != listPlayer','typedControl.videoDataModel != model','typedControl.listVCContext != listPlayer','state.owner != cell','state.controlView != controlView','controlView.superview != state.superview']),
 '相同记录窗口、前台场景和可见底栏':all(x in state for x in ['weak) UIWindow *window','viewerTransitionPreserved']) and all(x in route for x in ['UIWindow *window = state.window','window.isKeyWindow','root.viewIfLoaded.window != window','episode.viewIfLoaded.window != window','bar.window != window','bar.hidden','CGRectIntersection']),
 '只有同原点宽度和 cell 高度范围内原生中间frame保留':all(x in framePolicy for x in ['current.origin.x - baseline.origin.x','current.origin.y - baseline.origin.y','current.size.width - baseline.size.width','current.size.height <= cellBounds.size.height + 0.5']),
 '失活恢复前检查，pop回同首页后消费临时标记':controls.find('hg999_pushedHomeControlListForCell(')<controls.find('CGFloat originalHeight = hg999_savedNativeViewportHeight(listController);') and 'state.viewerTransitionPreserved = YES;' in route and 'BOOL returningViewer' in controls and 'state.viewerTransitionPreserved = NO;' in controls,
 '原唯一控件frame writer覆盖 native reset 与正常调整':src.count('static void hg999_applyPlayerControlGeometry(')==1 and controls.count('hg999_applyPlayerControlGeometry(')==2 and 'if (nativeReset)' in controls and 'cellView.window ?: priorWindow' in apply,
 '真实 tab exit/off/bar hidden 不由转场门保留':all(x in route for x in ['hg999_isEnabled','hg999_isVideoFullscreenEnabled','bar.hidden','bar.alpha']) and all(x in controls for x in ['hg999_restoreCellControlGeometry(cellView)']),
 '无新 Hook、定时补丁或播放器状态写入':not any(x in route+controls for x in ['dispatch_after','NSTimer','CADisplayLink','setIsFullScreen:','scrollToItem']) and '%hook FQVShortVideoPlayerCellView' in src,
 '回归进入 CI': 'python3 Tests/check_home_viewer_return_controls.py' in (root/'.github/workflows/build.yml').read_text(),
}
for k,v in checks.items():print(('PASS ' if v else 'FAIL ')+k)
assert all(checks.values())
# 生产 CGRect 限制和原值恢复 + 单一转场资格函数；将用户序列直接重放。
code='''#include <assert.h>\n#include <math.h>\n#include <stdio.h>\ntypedef int BOOL;\n#define YES 1\n#define NO 0\ntypedef double CGFloat;\ntypedef struct {double x,y;} CGPoint;\ntypedef struct {double width,height;} CGSize;\ntypedef struct {CGPoint origin;CGSize size;} CGRect;\n#define MIN(a,b) ((a)<(b)?(a):(b))\nstatic int CGRectEqualToRect(CGRect a,CGRect b){return a.origin.x==b.origin.x&&a.origin.y==b.origin.y&&a.size.width==b.size.width&&a.size.height==b.size.height;}\n'''+''.join(definition(x) for x in ['static BOOL hg999_controlFrameMatchesSnapshot(','static CGRect hg999_playerControlRect(','static CGRect hg999_originalPlayerRect(',policySig])+'''int main(){\nCGRect base={{0,0},{393,852}},applied=hg999_playerControlRect(base,762),mid={{0,0},{393,540}},shift={{0,4},{393,540}},wide={{0,0},{390,540}},large={{0,0},{393,900}};\nassert(applied.size.height==762);assert(hg999_controlFrameMatchesSnapshot(base,applied,base,base));assert(hg999_controlFrameMatchesSnapshot(base,applied,applied,base));assert(hg999_controlFrameMatchesSnapshot(base,applied,mid,base));assert(!hg999_controlFrameMatchesSnapshot(base,applied,shift,base));assert(!hg999_controlFrameMatchesSnapshot(base,applied,wide,base));assert(!hg999_controlFrameMatchesSnapshot(base,applied,large,base));\nint all[]={1,1,1,1,1,1,1,1,1};assert(hg999_shouldPreserveHomeControlTransition(all[0],all[1],all[2],all[3],all[4],all[5],all[6],all[7],all[8]));int count=1;\nfor(int k=0;k<9;k++){int x[]={1,1,1,1,1,1,1,1,1};x[k]=0;assert(!hg999_shouldPreserveHomeControlTransition(x[0],x[1],x[2],x[3],x[4],x[5],x[6],x[7],x[8]));count++;}\nCGRect frame=applied;for(int episode=6;episode<=8;episode++){assert(hg999_shouldPreserveHomeControlTransition(1,1,1,1,1,1,1,1,1));assert(CGRectEqualToRect(frame,applied));count++;frame=mid;assert(hg999_controlFrameMatchesSnapshot(base,applied,frame,base));frame=hg999_playerControlRect(base,applied.size.height);assert(CGRectEqualToRect(frame,applied));count++;}\nassert(!hg999_shouldPreserveHomeControlTransition(1,0,0,1,1,1,1,1,1));frame=hg999_playerControlRect(base,762);assert(CGRectEqualToRect(frame,applied));assert(CGRectEqualToRect(hg999_originalPlayerRect(base,applied,base),base));CGRect foreign={{0,4},{393,800}};assert(CGRectEqualToRect(hg999_originalPlayerRect(base,applied,foreign),foreign));printf("PASS %d production push/swipe/pop/native-reset/foreign assertions\\n",count+9);return 0;}'''
with tempfile.TemporaryDirectory(prefix='hg999-viewer-return-v85-') as td:
 exe=Path(td)/'check';subprocess.run(['cc','-std=c11','-Wall','-Wextra','-Werror','-x','c','-o',str(exe),'-'],input=code,text=True,check=True);subprocess.run([str(exe)],check=True)
