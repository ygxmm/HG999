from pathlib import Path
import os,subprocess,tempfile
root=Path(os.environ.get('HG999_TEST_ROOT',Path(__file__).resolve().parents[1]))
src=(root/'Hooks/HG999FullscreenLayout.xm').read_text()
def body(sig,text=src):
 at=text.find(sig)
 if at<0:return ''
 start=text.find('{',at);depth=1
 for i in range(start+1,len(text)):
  depth+=(text[i]=='{')-(text[i]=='}')
  if not depth:return text[start+1:i]
 return ''
def definition(sig):
 at=src.index(sig);return src[at:src.index('{',at)+1]+body(sig)+'}\n'
window=body('static UIWindow *hg999_homeCanvasWindow(')
windowOwner=body('static BOOL hg999_canvasWindowBelongsToRoot(')
owner=body('static UIViewController *hg999_homeCanvasList(')
qualify=body('static UIViewController *hg999_placeholderCanvasList(')
hook=src.partition('%hook FQVShortVideoListVCPlayerComponent\n')[2].partition('%end')[0]
producer=body('- (CGRect)videoPlayerViewFrameWithModel:',hook)
refresh=body('static void hg999_refreshPlaceholderCanvasRecords(UIViewController *leavingList) {')
checks={
 '所属根窗口不依赖首页先挂窗':all(t in window for t in ['root.parentViewController','owner.parentViewController','root.viewIfLoaded.window','connectedScenes','scene.windows','hg999_canvasWindowBelongsToRoot','match && match != candidate']),
 '仅确切根宿主前台场景窗口而非任意主屏':all(t in windowOwner for t in ['window.rootViewController != owner','window.windowScene','UISceneActivationStateForegroundActive','UISceneActivationStateForegroundInactive','UIWindowLevelNormal']) and not any(t in window+owner+producer for t in ['keyWindow','UIScreen','connectedScenes.allObjects.firstObject']),
 '未挂窗时不跨树换算且仍验证列表窗口':all(t in owner for t in ['hg999_homeCanvasWindow(root)','if (feedWindow)','hg999_homeCanvasViewportMatches','listWindow != nil','listWindow == window','if (canvasWindow) *canvasWindow = window']) and 'UIWindow *window = feed.viewIfLoaded.window;' not in owner,
 '预挂窗仍保留原所选首页列表与上下文门':all(t in owner for t in ['hg999_selectedTabTopController','hg999_rootNavigationHost(root) != root','currentSelectedListViewController','list.listPlayer != context','selectedList != list','CGAffineTransformIsIdentity']),
 '占位组件门把所属窗口传到唯一生产者':all(t in qualify for t in ['hg999_homeCanvasList(context, &window)','placeholderContext.placeholderPlayer != player','placeholderContext.placeholderVideoDataModel != model','player.window != window','if (canvasWindow) *canvasWindow = window']),
 '原生前后同窗口视口且只调用一次原生':producer.count('%orig')==1 and all(t in producer for t in ['&window','&afterWindow','afterWindow != window','CGRectEqualToRect(window.bounds, viewport)','hg999_homePlaceholderCanvasRect(original, viewport, window != nil)','record.window = window']),
 '关态及临时未挂窗保留仍锁定同来源窗口':all(t in refresh for t in ['hg999_homeCanvasList(record.context, &window)','window != record.window','window == record.window','hg999_placeholderRecordStillOwned(record, NO)']),
 '没有新计时封面或布局写者':hook.count('- (CGRect)')==1 and not any(t in window+owner+qualify+producer for t in ['dispatch_after','NSTimer','CADisplayLink','layoutIfNeeded','makeKeyAndVisible','setRootViewController:']) and 'record.nativeRect = original' in producer,
 '新的预挂窗回归进入CI': 'python3 Tests/check_home_premount_canvas.py' in (root/'.github/workflows/build.yml').read_text(),
}
for name,ok in checks.items():print('PASS' if ok else 'FAIL',name)
if not all(checks.values()):raise SystemExit(1)
production=''.join(definition(s) for s in ['static CGRect hg999_originalPlayerRect(','static CGRect hg999_fullscreenRenderRect(','static CGRect hg999_homePlaceholderCanvasRect(','static BOOL hg999_homeCanvasViewportMatches('])
c='''#include <assert.h>
#include <math.h>
#include <stdio.h>
typedef int BOOL;
#define YES 1
#define NO 0
typedef struct {double x,y;} CGPoint;
typedef struct {double width,height;} CGSize;
typedef struct {CGPoint origin;CGSize size;} CGRect;
static CGRect CGRectMake(double x,double y,double w,double h){return (CGRect){{x,y},{w,h}};}
static int CGRectEqualToRect(CGRect a,CGRect b){return a.origin.x==b.origin.x&&a.origin.y==b.origin.y&&a.size.width==b.size.width&&a.size.height==b.size.height;}
'''+production+'''int main(void){
unsigned cases=0;
double widths[]={375,393,430},heights[]={812,852,932},oldHeights[]={728,762,842};
for(int dev=0;dev<3;dev++){
 CGRect full=CGRectMake(0,0,widths[dev],heights[dev]),native=CGRectMake(0,0,widths[dev],oldHeights[dev]);
 for(int fm=0;fm<2;fm++)for(int fw=0;fw<2;fw++)for(int lm=0;lm<2;lm++)for(int lw=0;lw<2;lw++){
  // 直接执行生产策略：未挂窗并非外窗；读到真实外窗才拒绝。
  int eligible=hg999_homeCanvasViewportMatches(full,full,fm,fw,lm,lw);
  assert(eligible==((!fm||fw)&&(!lm||lw)));cases++;
 }
 CGRect unloaded=CGRectMake(NAN,NAN,NAN,NAN);
 assert(hg999_homeCanvasViewportMatches(unloaded,full,0,0,0,0));
 assert(!hg999_homeCanvasViewportMatches(unloaded,full,1,1,0,0));cases+=2;
 CGRect invalid[]={{{0,0},{0,0}},{{0,0},{852,393}},{{0,0},{NAN,852}},{{0,0},{393,INFINITY}},{{1,0},{393,852}},{{0,1},{393,852}}};
 for(unsigned i=0;i<sizeof(invalid)/sizeof(invalid[0]);i++){
  assert(!hg999_homeCanvasViewportMatches(full,invalid[i],0,0,0,0));cases++;
 }
 CGRect shortFeed=CGRectMake(0,0,widths[dev],oldHeights[dev]);
 assert(!hg999_homeCanvasViewportMatches(shortFeed,full,1,1,0,0));
 assert(hg999_homeCanvasViewportMatches(shortFeed,full,0,0,0,0));cases+=2;
 // PID12203的几何序列：所选身份已通过但feed.window为空，原生返回短矩形。
 int initialEligible=hg999_homeCanvasViewportMatches(unloaded,full,0,0,0,0);
 CGRect output=hg999_homePlaceholderCanvasRect(native,full,initialEligible);
 assert(CGRectEqualToRect(output,full));
 CGRect playerCache=output,containerCache=output,renderer=output;
 assert(hg999_homeCanvasViewportMatches(full,full,1,1,1,1));
 // 原生正式接收者仍使用同样的最终值，无须再改一次几何。
 assert(CGRectEqualToRect(playerCache,full)&&CGRectEqualToRect(containerCache,full)&&CGRectEqualToRect(renderer,full));
 assert(CGRectEqualToRect(hg999_originalPlayerRect(native,output,playerCache),native));
 CGRect foreign=CGRectMake(0,0,widths[dev],oldHeights[dev]+10);
 assert(CGRectEqualToRect(hg999_originalPlayerRect(native,output,foreign),foreign));
 assert(CGRectEqualToRect(hg999_homePlaceholderCanvasRect(native,full,0),native));cases+=6;
}
printf("PASS %u production premount/window/geometry/replay assertions\\n",cases);
return 0;}
'''
with tempfile.TemporaryDirectory(prefix='hg999-premount-') as td:
 exe=Path(td)/'policy';subprocess.run(['cc','-x','c','-std=c11','-Wall','-Wextra','-Werror','-o',str(exe),'-'],input=c,text=True,check=True);subprocess.run([str(exe)],check=True)
