from pathlib import Path
import os,re,subprocess,tempfile,json
root=Path(os.environ.get('HG999_TEST_ROOT',Path(__file__).resolve().parents[1]))
src=(root/'Hooks/HG999FullscreenLayout.xm').read_text();head=(root/'Headers/HG999NativeInterfaces.h').read_text()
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
hook=src.partition('%hook FQVShortVideoListVCPlayerComponent\n')[2].partition('%end')[0]
producer=body('- (CGRect)videoPlayerViewFrameWithModel:',hook)
owner=body('static UIViewController *hg999_homeCanvasList(')
qualify=body('static UIViewController *hg999_placeholderCanvasList(')
apply=body('static void hg999_applyBoundPlayerRenderGeometry(')
restore=body('static void hg999_refreshPlaceholderCanvasRecords(UIViewController *leavingList) {')
handoff=body('static BOOL hg999_placeholderRecordMatchesBinding(')
owned=body('static BOOL hg999_placeholderRecordStillOwned(')
retire=body('static void hg999_restorePlayerRenderGeometry(')
bind=body('- (void)bindPlayer:',src.partition('%hook FQVShortVideoPlayerCellView\n')[2].partition('%end')[0])
checks={
 '原生三参画布生产者恰一次调用并在返回前校验':producer.count('%orig')==1 and 'hg999_homePlaceholderCanvasRect' in producer and producer.find('%orig')<producer.find('hg999_homePlaceholderCanvasRect') and 'hg999_placeholderCanvasList' in producer,
 '精确所选首页上下文且不等待正式cell挂窗':all(t in owner for t in ['hg999_selectedTabTopController','currentSelectedListViewController','context.viewController','list.listPlayer != context','window','hg999_isVideoFullscreenEnabled']) and 'collection.visibleCells' not in owner,
 '仅占位同player同model且组件正反归属一致':all(t in qualify for t in ['context.playerComponent != component','context.playerPlaceholderComponent','placeholder.listVCContext','placeholderContext.placeholderPlayer != player','placeholderContext.placeholderVideoDataModel != model','placeholderContext.invalidated','placeholderContext.didFinish','hg999_videoModelIsPortrait','isEpisodeModel']),
 '不改普通单参数画布或控件高度与播放状态':hook.count('- (CGRect)')==1 and 'sourcePlayer:' in hook and not re.search(r'\.(?:frame|bounds|portraitVideoSize|hidden|alpha|currentVideoDataModel)\s*=',producer) and not any(t in producer for t in ['dispatch_after','NSTimer','setMuted','prepareToPlay']),
 '保存原生返回而非把852冒充原生恢复基线':all(t in producer for t in ['record.nativeRect = original','record.appliedRect = target','hg999_placeholderCanvasRecordKey']) and 'hg999_baselineFromPlaceholderCanvas' in apply,
 '无变化也接收占位来源快照并只交接同player上下文':all(t in apply for t in ['sourceRecord','hg999_placeholderRecordMatchesBinding(sourceRecord, binding)','state.applied = current','hg999_clearPlaceholderCanvasRecord']) and all(t in handoff for t in ['binding.homeContext','record.context','record.player','record.renderer','record.container']),
 '交接前关态和真离页复用现有有条件恢复器':all(t in restore for t in ['hg999_placeholderCanvasRecords.allObjects','hg999_playerRenderBinding(player)','hg999_writePlayerCaches','hg999_restorePlayerRenderFrame','record.nativeRect','record.appliedRect']) and 'hg999_refreshPlaceholderCanvasRecords((UIViewController *)self)' in src and 'hg999_refreshPlaceholderCanvasRecords(nil)' in src,
 '弱列表释放不能以nil等于nil保留':all(t in restore for t in ['record.list && record.context && record.window','hg999_placeholderRecordStillOwned(record, NO)']),
 '正式绑定未apply时关态通知也走统一退役':all(t in restore for t in ['hg999_placeholderRecordMatchesBinding(record, binding)','hg999_refreshPendingPlaceholderBinding(binding, leavingList != nil)']) and 'hg999_coordinateCellPlayerRender(owner, leaving, NO)' in body('static void hg999_refreshPendingPlaceholderBinding(HG999PlayerRenderBinding *binding, BOOL leaving) {'),
 '首次恢复与应用共用window和surface归属门': 'hg999_placeholderRecordMatchesBinding(pending, binding)' in retire and all(t in handoff for t in ['!record.list','!record.window','record.window != binding.homeWindow','record.renderer','record.container','hg999_playerRenderBinding(binding.owner) != binding']),
 '表面暂不可读时归还同绑定缓存但不回放不存在的frame':all(t in handoff for t in ['!renderer || renderer == record.renderer','!container || container == record.container']) and all(t in retire for t in ['hg999_playerContainer(player) == pending.container','hg999_playerSurface(player) == pending.renderer']),
 '占位代次和正式接收者必须双向有效':all(t in owned for t in ['placeholderContext.placeholderPlayer != player','placeholderContext.placeholderVideoDataModel != record.placeholderModel','placeholderContext.invalidated','placeholderContext.didFinish','!handoff','player.superview != record.playerParent']) and all(t in handoff for t in ['record.handoffCell != binding.owner','record.handoffModel != binding.model']) and 'sourceRecord.handoffCell = self' in bind and 'sourceRecord.handoffModel = model' in bind,
 '原生记录归属是弱引用而非按模型指针假设交接':all(t in src for t in ['HG999PlaceholderCanvasRecord','NSHashTable<HG999PlaceholderCanvasRecord *>','weakObjectsHashTable']) and 'placeholderVideoDataModel' in head,
}
for k,v in checks.items():print('PASS' if v else 'FAIL',k)
if not all(checks.values()):raise SystemExit(1)
structs=src[src.index('typedef struct {\n    CGRect playerCache;'):src.index('} HG999PlayerRects;')+len('} HG999PlayerRects;')]
production=''.join(definition(s) for s in ['static CGRect hg999_originalPlayerRect(','static CGRect hg999_fullscreenRenderRect(','static CGRect hg999_homePlaceholderCanvasRect(','static HG999PlayerRects hg999_baselineFromPlaceholderCanvas('])
surface_return=handoff[handoff.rfind('return (!renderer'):].strip()
assert surface_return.startswith('return (!renderer') and surface_return.endswith(';')
production += 'typedef struct {void *renderer,*container;} SourceSurface;\nstatic int reconcileSurface(void *renderer,void *container,SourceSurface record){'+surface_return+'}\n'
c='''#include <assert.h>
#include <math.h>
typedef int BOOL;
typedef struct {double x,y;} CGPoint;
typedef struct {double width,height;} CGSize;
typedef struct {CGPoint origin;CGSize size;} CGRect;
static CGRect CGRectMake(double x,double y,double w,double h){return (CGRect){{x,y},{w,h}};}
static int CGRectEqualToRect(CGRect a,CGRect b){return a.origin.x==b.origin.x&&a.origin.y==b.origin.y&&a.size.width==b.size.width&&a.size.height==b.size.height;}
'''+structs+'\n'+production+'''int main(void){
char oldRenderer,newRenderer,oldContainer,newContainer;
SourceSurface surface={&oldRenderer,&oldContainer};
void *renderers[]={0,&oldRenderer,&newRenderer},*containers[]={0,&oldContainer,&newContainer};
for(int r=0;r<3;r++)for(int k=0;k<3;k++)assert(reconcileSurface(renderers[r],containers[k],surface)==(r<2&&k<2));
CGRect native=CGRectMake(0,0,393,762),vp=CGRectMake(0,0,393,852);
assert(CGRectEqualToRect(hg999_homePlaceholderCanvasRect(native,vp,1),vp));
assert(CGRectEqualToRect(hg999_homePlaceholderCanvasRect(native,vp,0),native));
CGRect excluded[]={{{0,0},{0,762}},{{0,0},{393,900}},{{1,0},{393,762}},{{0,5},{393,762}},{{0,0},{390,762}},{{0,0},{393,NAN}}};
for(unsigned i=0;i<sizeof(excluded)/sizeof(excluded[0]);i++){
 CGRect x=hg999_homePlaceholderCanvasRect(excluded[i],vp,1);
 if(i!=5)assert(CGRectEqualToRect(x,excluded[i]));else assert(isnan(x.size.height));
}
HG999PlayerRects cur={vp,vp,vp,vp,vp,vp};
HG999PlayerRects base=hg999_baselineFromPlaceholderCanvas(cur,native,vp,1,1);
assert(CGRectEqualToRect(base.playerCache,native));assert(CGRectEqualToRect(base.containerCache,native));
assert(CGRectEqualToRect(base.renderFrame,native));assert(CGRectEqualToRect(base.containerFrame,native));
assert(CGRectEqualToRect(base.mediaContainerFrame,vp));assert(CGRectEqualToRect(base.playerViewFrame,vp));
CGRect foreign=CGRectMake(0,0,393,800);cur.playerCache=foreign;cur.renderFrame=foreign;
base=hg999_baselineFromPlaceholderCanvas(cur,native,vp,1,0);
assert(CGRectEqualToRect(base.playerCache,foreign));assert(CGRectEqualToRect(base.renderFrame,foreign));
// 先占位原生消费者使用最终矩形；正式交接无需再缩放；关闭恢复原生而非852。
CGRect first=hg999_homePlaceholderCanvasRect(native,vp,1),display=first;
for(int n=0;n<20;n++)assert(CGRectEqualToRect(display,vp));
assert(CGRectEqualToRect(hg999_originalPlayerRect(native,vp,display),native));
// 同一生产策略覆盖三种设备、开启/关闭、未知值、换父和 foreign 的笛卡尔组合。
for(int dev=0;dev<3;dev++){
 double widths[]={375,393,430},heights[]={812,852,932},nativeHeights[]={728,762,842};
 CGRect full=CGRectMake(0,0,widths[dev],heights[dev]),old=CGRectMake(0,0,widths[dev],nativeHeights[dev]);
 for(int enabled=0;enabled<2;enabled++)assert(CGRectEqualToRect(hg999_homePlaceholderCanvasRect(old,full,enabled),enabled?full:old));
 for(int a=0;a<3;a++)for(int b=0;b<3;b++)for(int c0=0;c0<3;c0++)for(int d0=0;d0<3;d0++)
 for(int sameContainer=0;sameContainer<2;sameContainer++)for(int sameRenderer=0;sameRenderer<2;sameRenderer++){
  CGRect options[]={old,full,CGRectMake(0,0,widths[dev],nativeHeights[dev]+10)};
  HG999PlayerRects v={options[a],options[b],options[c0],options[d0],full,full};
  HG999PlayerRects restored=hg999_baselineFromPlaceholderCanvas(v,old,full,sameContainer,sameRenderer);
  assert(CGRectEqualToRect(restored.playerCache,a==1?old:options[a]));
  assert(CGRectEqualToRect(restored.containerCache,b==1?old:options[b]));
  assert(CGRectEqualToRect(restored.containerFrame,sameContainer&&c0==1?old:options[c0]));
  assert(CGRectEqualToRect(restored.renderFrame,sameRenderer&&d0==1?old:options[d0]));
 }
}
return 0;}
'''
with tempfile.TemporaryDirectory(prefix='hg999-placeholder-') as td:
 exe=Path(td)/'policy';subprocess.run(['cc','-x','c','-std=c11','-Wall','-Wextra','-Werror','-o',str(exe),'-'],input=c,text=True,check=True);subprocess.run([str(exe)],check=True)
print('PASS 生产源几何、原生恢复、外来写入与首次显示回放')
