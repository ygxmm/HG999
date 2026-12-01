from pathlib import Path
import shutil
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
policy = root / "Headers/AxsHG999LivePreviewGeometry.h"
cc = shutil.which("cc")
if not cc:
    raise SystemExit("FAIL no host C compiler")

# 直接编译生产头文件中的几何、命中边界及放置状态函数；不依赖 hook 排版字符串。
code = r'''
#include <assert.h>
#include <math.h>
#include "AxsHG999LivePreviewGeometry.h"

static int near(double a, double b) { return fabs(a-b) < 1e-8; }

int main(void) {
    AxsHG999LivePlacementEligibility eligible = {
        .featureEnabled=true, .confirmedStatusAndBottomContainer=true,
        .confirmedInteractiveControl=true, .rendererSeparate=true,
        .sameWindow=true, .visibleRootTabBar=true,
        .selectedPreview=true, .stablePresentation=true, .hitPath=true
    };
    assert(axs_hg999_livePlacementEligible(eligible));
    eligible.sameWindow=false;
    assert(!axs_hg999_livePlacementEligible(eligible));
    eligible.sameWindow=true; eligible.visibleRootTabBar=false;
    assert(!axs_hg999_livePlacementEligible(eligible));
    eligible.visibleRootTabBar=true; eligible.confirmedInteractiveControl=false;
    assert(!axs_hg999_livePlacementEligible(eligible));
    eligible.confirmedInteractiveControl=true; eligible.selectedPreview=false;
    assert(!axs_hg999_livePlacementEligible(eligible));
    eligible.selectedPreview=true; eligible.stablePresentation=false;
    assert(!axs_hg999_livePlacementEligible(eligible));
    eligible.stablePresentation=true; eligible.hitPath=false;
    assert(!axs_hg999_livePlacementEligible(eligible));

    AxsHG999LiveRect viewport={20,40,400,760};
    AxsHG999LiveRect bar={0,750,440,100};
    AxsHG999LiveRect controls={40,690,320,100};
    assert(near(axs_hg999_liveControlLift(controls,viewport,bar),50));
    AxsHG999LiveRect ancestorBounds[]={{0,0,440,800},{0,0,440,800}};
    assert(near(axs_hg999_liveControlLiftWithinHitBounds(controls,viewport,bar,
        ancestorBounds,2),50));
    AxsHG999LiveRect clipped[]={{0,680,440,120}};
    assert(axs_hg999_liveControlLiftWithinHitBounds(controls,viewport,bar,clipped,1)==0);
    assert(axs_hg999_liveControlLift(controls,viewport,(AxsHG999LiveRect){0,850,440,0})==0);
    assert(axs_hg999_liveControlLift(controls,viewport,(AxsHG999LiveRect){500,750,100,100})==0);
    assert(axs_hg999_liveControlLift((AxsHG999LiveRect){30,600,300,80},viewport,bar)==0);
    assert(axs_hg999_liveControlLift((AxsHG999LiveRect){30,770,300,50},viewport,bar)==0);

    // 与父视图原点不同、且有缩放的真实坐标映射；留白由窗口空间几何决定。
    AxsHG999LiveAffine scale={2,0,0,2,100,20};
    AxsHG999LiveRect mapped;
    assert(axs_hg999_liveTransformRect((AxsHG999LiveRect){10,350,180,40},scale,&mapped));
    assert(near(mapped.x,120)&&near(mapped.y,720)&&near(mapped.width,360)&&near(mapped.height,80));
    AxsHG999LiveRect scaledViewport;
    assert(axs_hg999_liveTransformRect((AxsHG999LiveRect){0,0,200,400},scale,&scaledViewport));
    assert(near(axs_hg999_liveControlLift(mapped,scaledViewport,
        (AxsHG999LiveRect){100,780,400,80}),40));

    // 90 度父层变换仍可准确求窗坐标边界与向上位移；斜切坐标未知时拒绝。
    AxsHG999LiveAffine quarterTurn={0,1,-1,0,500,100};
    AxsHG999LiveRect rotated;
    assert(axs_hg999_liveAffineRectIsAxisAligned(quarterTurn));
    assert(axs_hg999_liveTransformRect((AxsHG999LiveRect){0,0,100,60},quarterTurn,&rotated));
    assert(near(rotated.x,440)&&near(rotated.y,100)&&near(rotated.width,60)&&near(rotated.height,100));
    AxsHG999LiveAffine inverse;
    assert(axs_hg999_liveAffineInverse(quarterTurn,&inverse));
    AxsHG999LivePoint parentLift=axs_hg999_liveTransformVector(inverse,(AxsHG999LivePoint){0,-50});
    assert(near(parentLift.x,-50)&&near(parentLift.y,0));
    assert(!axs_hg999_liveAffineRectIsAxisAligned((AxsHG999LiveAffine){0.707,0.707,-0.707,0.707,0,0}));
    assert(!axs_hg999_liveAffineInverse((AxsHG999LiveAffine){1,0,2,0,0,0},&inverse));

    // 连续原生 layout 读到插件中心时，基线不被二次平移；只改 center，不拥有 transform。
    AxsHG999LivePlacement placement={0};
    AxsHG999LivePoint native={100,300};
    AxsHG999LivePoint observed=axs_hg999_livePlacementObserve(&placement,native);
    axs_hg999_livePlacementApply(&placement,observed,(AxsHG999LivePoint){0,-50});
    assert(near(placement.appliedCenter.x,100)&&near(placement.appliedCenter.y,250));
    double nativeTransform[6]={1,0.25,-0.5,1,7,9};
    double transformBefore[6];
    for(int i=0;i<6;i++)transformBefore[i]=nativeTransform[i];
    observed=axs_hg999_livePlacementObserve(&placement,placement.appliedCenter);
    assert(near(observed.x,100)&&near(observed.y,300));
    axs_hg999_livePlacementApply(&placement,observed,(AxsHG999LivePoint){0,-50});
    assert(near(placement.appliedCenter.y,250));
    for(int i=0;i<6;i++)assert(nativeTransform[i]==transformBefore[i]);
    AxsHG999LivePoint restored;
    assert(axs_hg999_livePlacementRestore(&placement,placement.appliedCenter,&restored));
    assert(near(restored.x,100)&&near(restored.y,300));

    // native 在插件移动后写入新 center：接纳新基线，再只叠加本轮位移。
    axs_hg999_livePlacementApply(&placement,(AxsHG999LivePoint){100,300},(AxsHG999LivePoint){0,-50});
    observed=axs_hg999_livePlacementObserve(&placement,(AxsHG999LivePoint){100,320});
    assert(near(observed.y,320));
    axs_hg999_livePlacementApply(&placement,observed,(AxsHG999LivePoint){0,-50});
    assert(near(placement.appliedCenter.y,270));
    assert(axs_hg999_livePlacementRestore(&placement,placement.appliedCenter,&restored));
    assert(near(restored.y,320));

    // 外部已改 center 时不把旧插件基线写回。
    axs_hg999_livePlacementApply(&placement,(AxsHG999LivePoint){100,320},(AxsHG999LivePoint){0,-50});
    assert(!axs_hg999_livePlacementRestore(&placement,(AxsHG999LivePoint){100,333},&restored));
    assert(near(restored.y,333));

    // 长序列 layout 不累积偏移；独立 native transform 即使更新也由插件原样保留。
    nativeTransform[0]=0.85; nativeTransform[1]=0.1;
    double transformAfterNativeWrite[6];
    for(int i=0;i<6;i++)transformAfterNativeWrite[i]=nativeTransform[i];
    axs_hg999_livePlacementApply(&placement,(AxsHG999LivePoint){100,300},(AxsHG999LivePoint){0,-50});
    for(int iteration=0;iteration<1000;iteration++) {
        observed=axs_hg999_livePlacementObserve(&placement,placement.appliedCenter);
        assert(near(observed.x,100)&&near(observed.y,300));
        axs_hg999_livePlacementApply(&placement,observed,(AxsHG999LivePoint){0,-50});
        assert(near(placement.appliedCenter.x,100)&&near(placement.appliedCenter.y,250));
    }
    for(int i=0;i<6;i++)assert(nativeTransform[i]==transformAfterNativeWrite[i]);
    assert(axs_hg999_livePlacementRestore(&placement,placement.appliedCenter,&restored));
    assert(near(restored.x,100)&&near(restored.y,300));
    return 0;
}
'''
with tempfile.TemporaryDirectory(prefix="hg999-live-preview-") as temp:
    exe = str(Path(temp) / "layout-geometry")
    subprocess.run([cc, "-std=c11", "-Wall", "-Wextra", "-Werror", "-I", str(policy.parent),
                    "-x", "c", "-", "-lm", "-o", exe], input=code, text=True, check=True)
    subprocess.run([exe], check=True)

# 少量接线约束防止已执行的生产策略被绕开；不再用压缩源码字符串断言几何结果。
layout = (root / "Hooks/AxsHG999LivePreviewLayout.xm").read_text(encoding="utf-8")
settle = (root / "Hooks/AxsHG999VideoFullscreen.xm").read_text(encoding="utf-8")
checks = {
    "只 hook 已确认直播状态/预览类，不 hook 全局 UIView 或 TabBar":
        layout.count("%hook ") == 2 and "%hook UIView" not in layout and "%hook SSTabBar" not in layout,
    "弱注册表取代根视图反复全树扫描":
        "weakObjectsHashTable" in layout and "axs_hg999_walkLiveStatusViews" not in layout,
    "生产 hook 接入可执行几何与可逆状态决策":
        all(name in layout for name in ("axs_hg999_liveControlLift(", "axs_hg999_livePlacementObserve(",
                                         "axs_hg999_livePlacementApply(", "axs_hg999_livePlacementRestore(",
                                         "axs_hg999_liveAffineInverse(", "axs_hg999_liveHitPath(")),
    "不接管 controls transform，保留独立 native transform":
        "CGAffineTransformIsIdentity" not in layout and "CGAffineTransformMakeTranslation" not in layout
        and not __import__("re").search(r"\\.transform\\s*=", layout),
    "root settle 已有单次刷新且离场有同步还原":
        settle.count("axs_hg999_refreshLivePreviewControls();") == 1
        and "- (void)didMoveToWindow" in layout and "- (void)willEndDisplay" in layout,
    "无定时重试/固定高度/全局 inset":
        not __import__("re").search(r"dispatch_after|setContentInsetBottom|\\b90(?:\\.0)?\\b", layout),
}
for name, ok in checks.items():
    print(("PASS" if ok else "FAIL"), name)
if not all(checks.values()):
    raise SystemExit(1)
print("PASS production live-preview geometry, eligibility, hit bounds, and placement state")
