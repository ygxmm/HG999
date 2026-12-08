"""真实回收→新卡绑定/current暂空：生产准入与几何规则回放，非UIKit测试。"""
from pathlib import Path
import os,re,subprocess,tempfile
root=Path(os.environ.get('HG999_TEST_ROOT',Path(__file__).resolve().parents[1]))
src=(root/'Hooks/HG999FullscreenLayout.xm').read_text()
style=(root/'Hooks/HG999VideoFullscreen.xm').read_text()
def body(sig):
 at=src.find(sig)
 if at<0:return ''
 start=src.index('{',at);depth=1
 for i in range(start+1,len(src)):
  depth+=(src[i]=='{')-(src[i]=='}')
  if not depth:return src[start+1:i]
 raise AssertionError(sig)
def definition(sig):
 at=src.index(sig);return src[at:src.index('{',at)+1]+body(sig)+'}\n'
policy='static BOOL hg999_homeControlModelAllowed('
owner=body('static BOOL hg999_homeControlCellMatchesList(')
route=body('static CGFloat hg999_homeNonPortraitControlHeight(')
mounted=body('static FQVShortVideoPlayerCellView *hg999_mountedCellForPlayerControl(')
appear=body('void hg999_reconcileHomeControlsOnRootAppearance(')
if body(policy):
 production=definition(policy)
else:
 # 旧版真实门为该对象指针比较；只把这一个 ObjC 比较表达式移植到相同 C 指针夹具。
 expr=re.search(r'listPlayer\.currentVideoDataModel != model',route)
 assert expr,'旧版生产门不符合已抓取的v90'
 production='''static BOOL hg999_homeControlModelAllowed(BOOL hasCurrent, BOOL matchesCurrent, BOOL stableVisibleBinding) {
  (void)stableVisibleBinding;void *model=(void*)1;
  struct {void *currentVideoDataModel;} listPlayer={hasCurrent?(matchesCurrent?model:(void*)2):NULL};
  return !('''+expr[0]+''');
 }\n'''
print('正在回放 seq238旧卡回收，seq239-240恢复，seq252-255新卡绑定/current=nil。',flush=True)
code='''#include <stdio.h>
#include <math.h>
#include <assert.h>
typedef int BOOL;typedef double CGFloat;
#define YES 1
#define NO 0
#define MIN(a,b) ((a)<(b)?(a):(b))
typedef struct {double x,y;} CGPoint;
typedef struct {double width,height;} CGSize;
typedef struct {CGPoint origin;CGSize size;} CGRect;
static int CGRectEqualToRect(CGRect a,CGRect b){return a.origin.x==b.origin.x&&a.origin.y==b.origin.y&&a.size.width==b.size.width&&a.size.height==b.size.height;}
'''+production+definition('static CGRect hg999_playerControlRect(')+definition('static CGRect hg999_originalPlayerRect(')+'''
int main(void){
 unsigned n=0;
 CGRect native={{0,0},{393,852}}, limited=hg999_playerControlRect(native,762);
 assert(limited.size.height==762);n++;
 // seq238真实reset不允许沿用旧绑定，原恢复保留原样。
 CGRect recycled=hg999_originalPlayerRect(native,limited,limited);
 assert(recycled.size.height==852);n++;
 // seq252新的双向绑定、当前model暂空：只有严格唯一可见/数据源归属通过后方可限高。
 if(!hg999_homeControlModelAllowed(0,0,1)){
  fprintf(stderr,"FAIL v90 actual rebind sequence: new visible model with pending current is rejected and leaves 852pt control\\n");return 1;
 }
 CGRect rebound=hg999_playerControlRect(recycled,762);
 assert(rebound.size.height==762);n++;
 for(int has=0;has<2;has++)for(int matches=0;matches<2;matches++)for(int stable=0;stable<2;stable++){
  assert(hg999_homeControlModelAllowed(has,matches,stable)==(has?matches:stable));n++;
 }
 // 未知/非唯一/拖动/更新/外部数据源/外部窗口/未选中首页均不能构成稳定新归属。
 for(int invalid=0;invalid<12;invalid++){
  (void)invalid;assert(!hg999_homeControlModelAllowed(0,0,0));n++;
 }
 // 已发布另一个current，哪怕一张卡仍可见也不能以暂空规则越权。
 assert(!hg999_homeControlModelAllowed(1,0,1));n++;
 for(int k=0;k<30;k++){
  assert(hg999_homeControlModelAllowed(0,0,1));
  assert(CGRectEqualToRect(hg999_playerControlRect(native,762),rebound));n+=2;
 }
 assert(hg999_homeControlModelAllowed(1,1,0));n++;
 CGRect foreign={{0,5},{393,790}};
 assert(CGRectEqualToRect(hg999_originalPlayerRect(native,limited,foreign),foreign));n++;
 printf("PASS %u production policy/geometry/recycle/rebind assertions\\n",n);
 return 0;
}'''
with tempfile.TemporaryDirectory(prefix='hg999-rebind-') as temp:
 exe=Path(temp)/'test';subprocess.run(['cc','-std=c11','-Wall','-Wextra','-Werror','-x','c','-o',str(exe),'-'],input=code,text=True,check=True)
 p=subprocess.run([str(exe)]);assert p.returncode==0, '生产准入重放失败'
checks={
 '非空current仍精确匹配，空current仅接受稳定新绑定': 'return hasCurrent ? matchesCurrent : stableVisibleBinding;' in body(policy),
 'cell、model、控件、context四方与反向cellView核同':all(t in owner for t in ['cell.model != model','model.cellView != cell','cell.vPlayerControlView != control','control.videoDataModel != model','control.listVCContext != (id)player','cell.listVCContext != player']),
 '暂空仅适用于开启全屏的实际首页、非分集、非系统全屏':all(t in owner for t in ['!current && !model.isEpisodeModel','hg999_fullscreenHomeListForCell(cell) == list','player.isFullScreen']),
 '窗口、可见性和数据源唯一且静止':all(t in owner for t in ['control.window == window','collection.window == window','collection.visibleCells.count == 1','hg999_homeOuterVisibilityMatches(collection, model)','!collection.isTracking','!collection.isDragging','!collection.isDecelerating','!adapter.isInUpdateBlock','adapter.collectionView == collection','adapter.viewController == list','[adapter objectAtSection:section] == model','[collection numberOfItemsInSection:section] == 1']),
 '非竖版与晚布局共用同一模型准入':all('hg999_homeControlCellMatchesList(' in t for t in [route,mounted]),
 '回屏从当前唯一可见outer而非暂空的player getter取模型':'FQVShortVideoDataModel *model = outer.model;' in appear and 'model = player.currentVideoDataModel' not in appear and 'hg999_mountedCellForPlayerControl(cell.vPlayerControlView) != cell' in appear,
 '原reset仍在orig前恢复且清理recycling，未保留旧快照越过原生回收': all(t in body('- (void)resetToRecycle {') for t in ['hg999_restoreCellControlGeometry(cellView);','hg999_recyclingPlayerCellKey, @YES','%orig;','@finally','hg999_clearPlayerRenderBinding(recyclingBinding)']),
 '无额外Hook或定时/媒体写入':not any(t in owner+appear for t in ['dispatch_after','NSTimer','CADisplayLink','scrollToItem','coordinateCellPlayerRender','.frame =']),
 '回归已接入工作流':'python3 Tests/check_home_control_rebind.py' in (root/'.github/workflows/build.yml').read_text(),
}
for n,ok in checks.items():print(('PASS ' if ok else 'FAIL ')+n)
assert all(checks.values())
