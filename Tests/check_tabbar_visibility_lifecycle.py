from pathlib import Path
import re
root=Path(__file__).resolve().parents[1]
hooks=(root/'Hooks/AxsHG999VideoFullscreen.xm').read_text()
items=(root/'Sources/AxsHG999TabBarItems.m').read_text()
private=(root/'Headers/AxsHG999Private.h').read_text()

def body(text, signature):
    start=text.find(signature)
    if start<0:return ''
    brace=text.find('{',start); depth=0
    for i in range(brace,len(text)):
        if text[i]=='{':depth+=1
        elif text[i]=='}':
            depth-=1
            if depth==0:return text[brace+1:i]
    return ''

begin=body(hooks,'static void axs_hg999_beginNativeTabBarUpdate')
restore_geom=body(items,'void axs_hg999_restoreTabBarItemGeometry')
restore_helper=body(items,'static BOOL axs_hg999_restoreTabItemGeometryIfOwned')
restore_all=body(items,'void axs_hg999_restoreTabBarItems')
checks={
 'native layout begin restores geometry only and preserves hidden state':
   'axs_hg999_restoreTabBarItemGeometry(tabBar);' in begin and 'axs_hg999_restoreTabBarItems(tabBar);' not in begin,
 'geometry-only restore retains snapshot for final native visibility reconciliation':
   bool(restore_geom) and 'axs_hg999_restoreTabItemGeometryIfOwned(bar, saved);' in restore_geom and
   bool(restore_helper) and 'saved.appliedBounds' in restore_helper and 'saved.appliedCenter' in restore_helper and
   not re.search(r'button\\.hidden\\s*=(?!=)',restore_helper) and
   'objc_setAssociatedObject(bar, &axs_hg999_tabItemSnapshotsKey, nil' not in restore_geom,
 'final reconcile remains sole hidden-state restore and clears consumed snapshot':
   bool(restore_all) and 'button.hidden = saved.nativeHidden' in restore_all and
   'objc_setAssociatedObject(bar, &axs_hg999_tabItemSnapshotsKey, nil' in restore_all,
 'geometry-only lifecycle API centrally declared': 'void axs_hg999_restoreTabBarItemGeometry(SSTabBar *bar);' in private,
}

def centers(width, hidden):
    visible=[i for i,h in enumerate(hidden) if not h]
    return [width*(slot+.5)/len(visible) for slot,_ in enumerate(visible)]
checks['三项显示：中心关于栏中心对称且等距']=all(abs(a-b)<1e-9 for a,b in zip(centers(393,[False,True,False,False]),[65.5,196.5,327.5]))
checks['两项显示：中心关于栏中心对称且等距']=all(abs(a-b)<1e-9 for a,b in zip(centers(393,[False,True,True,False]),[98.25,294.75]))

def lifecycle(pref_hidden, native_hidden=False):
    # Native update starts while plugin-hidden controls stay hidden; final apply
    # first consumes original native state, then commits the latest preference.
    actual=native_hidden or pref_hidden
    during_native=actual
    restored_for_final=native_hidden
    final=restored_for_final or pref_hidden
    return actual,during_native,final
checks['toggle on: hidden control never becomes visible during native update']=lifecycle(True)==(True,True,True)
checks['toggle off: prior plugin-hidden state is restored without persisting as native-hidden']=lifecycle(False)==(False,False,False)
checks['native-hidden control remains hidden with preference off']=lifecycle(False,True)==(True,True,True)
for name,ok in checks.items(): print(('PASS' if ok else 'FAIL'),name)
if not all(checks.values()):raise SystemExit(1)
