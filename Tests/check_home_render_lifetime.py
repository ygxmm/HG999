from pathlib import Path
import os,itertools,subprocess,tempfile,shutil,re
root=Path(os.environ.get('HG999_TEST_ROOT',Path(__file__).resolve().parents[1]))
src=(root/'Hooks/HG999FullscreenLayout.xm').read_text();header=(root/'Headers/HG999NativeInterfaces.h').read_text()
def body(sig,text=src):
 at=text.find(sig)
 if at<0:return ''
 start=text.find('{',at);depth=1
 for i in range(start+1,len(text)):
  depth+=(text[i]=='{')-(text[i]=='}')
  if not depth:return text[start+1:i]
 return ''
def full(sig):
 at=src.index(sig);return src[at:src.index('{',at)+1]+body(sig)+'}\n'
cellhook=src.partition('%hook FQVShortVideoPlayerCellView\n')[2].partition('%end')[0]
bind=body('- (void)bindPlayer:',cellhook)
life=body('static BOOL hg999_preserveDetachedHomeBinding(')
coord=body('static HG999PlayerRenderAction hg999_coordinateCellPlayerRender(')
visibility=body('static BOOL hg999_homeOuterVisibilityMatches(')
context=body('static UIViewController *hg999_homeBindingListForCell(')
present=body('static void hg999_reconcilePlayerCellPresentation(')
checks={
 '删除失败的setModel路径并使用已证bindPlayer接口':'- (void)setModel:' not in cellhook and 'HG999HomeInitialLayout' not in src and bind.count('%orig')==1 and '- (void)bindPlayer:(FQVPlayer *)player;' in header,
 '绑定后核对真实模型播放器及列表归属':all(x in bind for x in ['self.model == model','model.cellView == self','hg999_cellPlayer((UIView *)self) == player','self.listVCContext == context','hg999_homeBindingListForCell(self, model, YES)','hg999_prepareHomeBoundPlayer']),
 '临时离窗由唯一动作策略保留而非无条件提前退出':'HG999PlayerRenderActionPreserve' in body('static HG999PlayerRenderAction hg999_playerRenderAction(') and 'hg999_preserveDetachedHomeBinding(binding)' in coord and 'action == HG999PlayerRenderActionPreserve' in coord and '!forceRestore' in coord,
 '保留要求同模型同归属且已有几何':all(x in life for x in ['!owner.window','binding.geometry','binding.homeList','binding.homeContext','binding.homeCollection','binding.homeWindow','binding.model','hg999_playerRenderBindingMatches(binding)','hg999_homeBindingListForCell','collection.window','binding.homeWindow']),
 '绑定快照捕获模型与所属列表且复用也查模型':all(x in src for x in ['binding.model =','binding.homeList =','binding.homeContext =','binding.homeCollection =','binding.homeWindow =']) and 'binding.model' in body('static BOOL hg999_playerRenderBindingMatches('),
 '可见首卡按身份而不是空数量判断':all(x in visibility for x in ['visible.count','FQVShortVideoCell','outer.model == model','[collection indexPathForCell:outer]','outer.superview == collection','outer.window == collection.window','path.section','path.item','CGRectContainsPoint','hg999_homeVisibleOwnerAllowed']) and 'collection.visibleCells.count == 0' not in context,
 '当前模型未发布仅准入静止首项且数据源归属有效':all(x in context for x in ['hg999_findActiveHomeFeedListController','cell.listVCContext','adapter.collectionView != collection','adapter.viewController != list','currentVideoDataModel','current != model','objectAtSection:','sectionForObject:','collection.isDragging','collection.isDecelerating','collection.isTracking','section != 0','hg999_homeOuterVisibilityMatches']),
 '重新挂窗已有绑定也走统一协调':'hg999_playerRenderBinding(cellView)' in present and 'hg999_reconcilePlayerCellLayout(cellView)' in present,
 '离窗后关闭或真退出也遍历弱登记绑定': all(x in src for x in ['NSHashTable<HG999PlayerRenderBinding *> *hg999_detachedHomeBindings', '[NSHashTable weakObjectsHashTable]', '[hg999_detachedHomeBindings addObject:binding]', '[hg999_detachedHomeBindings removeObject:binding]', 'hg999_refreshDetachedHomeBindings(nil)', 'hg999_refreshDetachedHomeBindings((UIViewController *)self)', 'addObserverForName:HG999PreferencesChanged']) and all(x in body('static void hg999_refreshDetachedHomeBindings(UIViewController *leavingList) {') for x in ['hg999_detachedHomeBindings.allObjects', 'hg999_coordinateCellPlayerRender(owner, leavingList != nil, NO)', 'hg999_retirePlayerRenderBinding(binding, NO)', 'hg999_restoreCellControlGeometry(owner)']),
 '保留原渲染树且不影响分集原绑定规则': 'hg999_playerRenderSurfaceMatches(binding.geometry' in life and '!binding.homeBinding ||' in body('static BOOL hg999_playerRenderBindingMatches('),
 '晚绑定共用旧写者且不加播放封面或定时器':all(x in src for x in ['hg999_prepareHomeBoundPlayer','hg999_coordinateCellPlayerRender(cell, NO, NO)']) and not any(x in bind+life+context for x in ['dispatch_after','NSTimer','CADisplayLink','prepareToPlay','setMuted','setCurrentPlaybackTime']) and '- (void)setPlayerViewFrame:' not in src,
}
for k,v in checks.items():print('PASS' if v else 'FAIL',k)
if not all(checks.values()):raise SystemExit(1)
enum=src[src.index('typedef enum HG999PlayerRenderAction'):src.index('} HG999PlayerRenderAction;')+len('} HG999PlayerRenderAction;')]
program='''#include <assert.h>
typedef int BOOL;
typedef unsigned long NSUInteger;
'''+enum+'\n'+full('static HG999PlayerRenderAction hg999_playerRenderAction(')+full('static BOOL hg999_homeVisibleOwnerAllowed(')+'\nint main(void){\n'
for active,bound,applying,recycling,hold in itertools.product([0,1],repeat=5):
 expected='Ignore' if applying or recycling else 'Apply' if active and bound else 'Preserve' if bound and hold else 'Restore'
 program+=f'assert(hg999_playerRenderAction({active},{bound},{applying},{recycling},{hold})==HG999PlayerRenderAction{expected});\n'
for count,model,samecol,path,center in itertools.product(range(4),[0,1],[0,1],[0,1],[0,1]):
 expected=count==0 or count==1 and model and samecol and path and center
 program+=f'assert(hg999_homeVisibleOwnerAllowed({count},{model},{samecol},{path},{center})=={int(expected)});\n'
program+='''
// 原始反例：绑定补852→临时离窗→原卡重挂；不可恢复762或重复写852。
int active[]={1,0,1,0,1},hold[]={0,1,0,1,0};
int height=762,writes=0;
for(int i=0;i<5;i++){
 HG999PlayerRenderAction a=hg999_playerRenderAction(active[i],1,0,0,hold[i]);
 if(a==HG999PlayerRenderActionApply && height!=852){height=852;writes++;}
 if(a==HG999PlayerRenderActionRestore && height!=762){height=762;writes++;}
 assert(height==852);
}
assert(writes==1);
// 真退出/关闭/换模式不允许拿临时离窗资格保留；回收/重入守卫不变。
assert(hg999_playerRenderAction(0,1,0,0,0)==HG999PlayerRenderActionRestore);
assert(hg999_playerRenderAction(0,1,0,1,1)==HG999PlayerRenderActionIgnore);
assert(hg999_playerRenderAction(0,1,1,0,1)==HG999PlayerRenderActionIgnore);
assert(hg999_playerRenderAction(0,0,0,0,1)==HG999PlayerRenderActionRestore);
return 0;}
'''
with tempfile.TemporaryDirectory(prefix='hg999-home-lifetime-') as t:
 exe=Path(t)/'policy';subprocess.run([shutil.which('cc'),'-x','c','-std=c11','-Wall','-Wextra','-Werror','-o',str(exe),'-'],input=program,text=True,check=True);subprocess.run([str(exe)],check=True)
print('PASS 生产32生命周期组合、64可见归属组合及852保持事件回放')
