from pathlib import Path
import os,re,subprocess,tempfile
root=Path(os.environ.get('HG999_TEST_ROOT',Path(__file__).resolve().parents[1]))
src=(root/'Hooks/HG999FullscreenLayout.xm').read_text()
def body(sig):
 at=src.find(sig)
 if at<0:return ''
 start=src.index('{',at);depth=1
 for i in range(start+1,len(src)):
  depth+=(src[i]=='{')-(src[i]=='}')
  if not depth:return src[start+1:i]
 return ''
def definition(sig):
 at=src.index(sig);return src[at:src.index('{',at)+1]+body(sig)+'}\n'
new='static CGFloat hg999_homeNonPortraitControlHeight('
route=body(new) or body('static CGFloat hg999_homeLandscapeControlHeight(')
assert route
expr=re.search(r'!\(hg999_videoModelSize',route)
gate=re.search(r'!hg999_videoModelSize\(model, &width, &height\) \|\| !\((width\s*(?:>=|>)\s*height)\)',route)
assert gate,'Missing production dimension gate'
print('PRODUCTION DIMENSION GATE',gate[1],flush=True)
# 直接提取真实方向表达式和几何/恢复函数；模拟对象身份部分另标为主机抽象。
production=''.join(definition(s) for s in ['static BOOL hg999_videoSizeIsPortrait(','static CGFloat hg999_landscapeControlHeightLimit(','static CGRect hg999_playerControlRect(','static BOOL hg999_shouldRestorePlayerControlRect(','static CGRect hg999_originalPlayerRect('])
c='''#include <assert.h>
#include <math.h>
#include <stdio.h>
typedef double CGFloat;
typedef int BOOL;
#define MIN(a,b) ((a)<(b)?(a):(b))
typedef struct {double x,y;} CGPoint;
typedef struct {double width,height;} CGSize;
typedef struct {CGPoint origin;CGSize size;} CGRect;
static CGRect CGRectMake(double x,double y,double w,double h){return (CGRect){{x,y},{w,h}};}
static double CGRectGetMaxY(CGRect r){return r.origin.y+r.size.height;}
static int CGRectEqualToRect(CGRect a,CGRect b){return a.origin.x==b.origin.x&&a.origin.y==b.origin.y&&a.size.width==b.size.width&&a.size.height==b.size.height;}
'''+production+'''
static int routed(double width,double height){
 // 有效正数宽高来自生产hg999_videoModelSize的既有契约。
 return isfinite(width)&&isfinite(height)&&width>0&&height>0&&('''+gate[1]+''');
}
int main(void){
 // PID13310：360x360，原生UI/快照762，cell与控件852，底栏从768开始。
 if(!routed(360,360)){fprintf(stderr,"FAIL square 360x360 skipped by production dimension gate\\n");return 1;}
 const double dims[][2]={{360,360},{720,720},{1920,1080},{1080,1920},{0,0},{NAN,360},{360,INFINITY},{-1,1}};
 const int expected[]={1,1,1,0,0,0,0,0};
 unsigned assertions=0;
 for(unsigned i=0;i<sizeof(dims)/sizeof(dims[0]);i++){assert(routed(dims[i][0],dims[i][1])==expected[i]);assertions++;}
 const double widths[]={375,393,430},heights[]={812,852,932},nativeHeights[]={722,762,842};
 for(int d=0;d<3;d++){
  CGRect full=CGRectMake(0,0,widths[d],heights[d]),bar=CGRectMake(0,nativeHeights[d]+6,widths[d],84);
  double limit=hg999_landscapeControlHeightLimit(full,bar,nativeHeights[d]);
  assert(limit==nativeHeights[d]);CGRect applied=hg999_playerControlRect(full,limit);
  assert(applied.size.height==nativeHeights[d]);
  assert(hg999_shouldRestorePlayerControlRect(full,full,applied,applied));
  assert(CGRectEqualToRect(hg999_originalPlayerRect(full,applied,applied),full));
  // 有效方形/横版可限高；严格竖屏画面判定不变，未知方向不进入该支路。
  for(unsigned i=0;i<sizeof(dims)/sizeof(dims[0]);i++){
   int portrait=hg999_videoSizeIsPortrait(dims[i][0],dims[i][1]);
   int known=expected[i]||portrait;
   double selected=portrait?nativeHeights[d]:routed(dims[i][0],dims[i][1])?limit:0;
   assert((selected>0)==known);assert(!portrait||!routed(dims[i][0],dims[i][1]));assertions+=2;
  }
  // 两次原生晚写852后仍由同一限高器收敛；反复协调不累计偏移。
  CGRect frame=applied;
  for(int n=0;n<20;n++){CGRect again=hg999_playerControlRect(full,limit);assert(CGRectEqualToRect(frame,again));assertions++;}
  for(int n=0;n<2;n++){frame=full;frame=hg999_playerControlRect(frame,limit);assert(CGRectEqualToRect(frame,applied));assertions++;}
  CGRect foreign=CGRectMake(0,4,widths[d],nativeHeights[d]-10);
  assert(CGRectEqualToRect(hg999_originalPlayerRect(full,applied,foreign),foreign));
  assert(!hg999_shouldRestorePlayerControlRect(full,full,foreign,applied));
  // frame等于原生762时无需再限高；底栏移远、横向不重合时不改。
  assert(hg999_landscapeControlHeightLimit(applied,bar,nativeHeights[d])==0);
  bar.origin.x=widths[d]+10;assert(hg999_landscapeControlHeightLimit(full,bar,nativeHeights[d])==0);
  assertions+=8;
 }
 printf("PASS %u production dimension/geometry/restore assertions\\n",assertions);
 return 0;
}
'''
with tempfile.TemporaryDirectory(prefix='hg999-square-controls-') as td:
 exe=Path(td)/'square';subprocess.run(['cc','-std=c11','-Wall','-Wextra','-Werror','-x','c','-o',str(exe),'-'],input=c,text=True,check=True);subprocess.run([str(exe)],check=True)
controls=body('static void hg999_reconcilePlayerCellControls(')
checks={
 '唯一非竖版入口替换旧横版入口':src.count(new)==1 and 'hg999_homeLandscapeControlHeight(' not in src,
 '方形与横版只改控件而非扩大播放器方向':gate[1].replace(' ','')=='width>=height' and 'height > width' in body('static BOOL hg999_videoSizeIsPortrait('),
 '原列表模型上下文系统全屏及同窗父链门不放宽':all(t in route for t in ['cell.listVCContext != listPlayer','hg999_homeControlCellMatchesList(listController, cell, controlView, model)','[listPlayer isFullScreen]','controlView.window != window','root.viewIfLoaded.window != window','bar.window != window','parent != cell','[cell isDescendantOfView:collection]']) and 'return hasCurrent ? matchesCurrent : stableVisibleBinding;' in body('static BOOL hg999_homeControlModelAllowed('),
 '同一控件唯一写入器保留真实762和原生底栏边界':src.count('static void hg999_applyPlayerControlGeometry(')==1 and controls.count('hg999_applyPlayerControlGeometry(')==2 and 'if (nativeReset)' in controls and 'hg999_savedNativeViewportHeight(listController)' in controls and 'hg999_homeNonPortraitControlHeight(' in controls and '[collection convertRect:nativeViewport toView:parent]' in route,
 '回归接入CI': 'python3 Tests/check_square_video_controls.py' in (root/'.github/workflows/build.yml').read_text(),
}
for name,ok in checks.items():print('PASS' if ok else 'FAIL',name)
assert all(checks.values())
