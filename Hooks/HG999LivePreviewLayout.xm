#import <objc/runtime.h>

#import "HG999Private.h"
#import "HG999LivePreviewGeometry.h"

@interface HG999LivePreviewControlPlacement : NSObject
@property (nonatomic, weak) UIView *controls;
@property (nonatomic, weak) UIView *parent;
@property (nonatomic) HG999LivePlacement placement;
@end
@implementation HG999LivePreviewControlPlacement
@end

static char hg999_liveControlPlacementKey;
static NSHashTable<SSFeedLivePreviewStatusView *> *hg999_liveStatusRegistry;

static void hg999_registerLiveStatus(SSFeedLivePreviewStatusView *status) {
    if (![NSThread isMainThread] || !status) return;
    if (!hg999_liveStatusRegistry)
        hg999_liveStatusRegistry = [NSHashTable weakObjectsHashTable];
    [hg999_liveStatusRegistry addObject:status];
}

static HG999LivePoint hg999_point(CGPoint point) {
    return (HG999LivePoint){point.x, point.y};
}

static HG999LiveRect hg999_rect(CGRect rect) {
    return (HG999LiveRect){rect.origin.x, rect.origin.y,
                              rect.size.width, rect.size.height};
}

static CGRect hg999_cgRect(HG999LiveRect rect) {
    return CGRectMake(rect.x, rect.y, rect.width, rect.height);
}

/* 通过 UIKit 的点转换采样得到精确的二维仿射变换；对于不与坐标轴对齐的斜切/任意旋转，保守拒绝。 */
static BOOL hg999_liveAffineToWindow(UIView *view, UIWindow *window,
                                         HG999LiveAffine *result) {
    if (!view || !window || view.window != window || !result) return NO;
    CGPoint origin = [view convertPoint:CGPointZero toView:window];
    CGPoint unitX = [view convertPoint:CGPointMake(1, 0) toView:window];
    CGPoint unitY = [view convertPoint:CGPointMake(0, 1) toView:window];
    HG999LiveAffine affine = {
        unitX.x - origin.x, unitX.y - origin.y,
        unitY.x - origin.x, unitY.y - origin.y,
        origin.x, origin.y
    };
    if (!hg999_liveAffineRectIsAxisAligned(affine)) return NO;

    // 检查第四角，拒绝透视/非线性映射，避免用错误局部向量触控错位。
    CGPoint farCorner = [view convertPoint:CGPointMake(17, 23) toView:window];
    HG999LivePoint predicted = hg999_liveAffineApply(affine,
                                                           (HG999LivePoint){17, 23});
    if (fabs(farCorner.x - predicted.x) > 0.25 ||
        fabs(farCorner.y - predicted.y) > 0.25) return NO;
    *result = affine;
    return YES;
}

static BOOL hg999_liveRectInWindow(UIView *view, UIWindow *window,
                                       HG999LiveRect *result) {
    HG999LiveAffine affine;
    return hg999_liveAffineToWindow(view, window, &affine) &&
        hg999_liveTransformRect(hg999_rect(view.bounds), affine, result);
}

static SSFeedLiveRoomPreviewView *hg999_livePreviewForStatus(
    SSFeedLivePreviewStatusView *status) {
    UIView *ancestor = status.superview;
    for (NSUInteger depth = 0; ancestor && depth < 12; depth++, ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:objc_lookUpClass("SSFeedLiveRoomPreviewView")]) {
            SSFeedLiveRoomPreviewView *preview = (SSFeedLiveRoomPreviewView *)ancestor;
            if (preview.statusView == status) return preview;
        }
    }
    return nil;
}

static BOOL hg999_liveVisibleInWindow(UIView *view, UIWindow *window) {
    if (!view || !window || view.window != window) return NO;
    BOOL foundWindow = NO;
    for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview) {
        if (ancestor.hidden || ancestor.alpha <= 0.01 ||
            ancestor.layer.animationKeys.count != 0) return NO;
        if (ancestor == window) { foundWindow = YES; break; }
    }
    return foundWindow;
}

static BOOL hg999_liveConfirmedInteractiveControls(SSFeedLivePreviewStatusView *status,
                                                         UIView *controls) {
    SSFeedLiveUserInfoNewView *userInfo = status.userInfoNewView;
    if (![userInfo isKindOfClass:objc_lookUpClass("SSFeedLiveUserInfoNewView")] ||
        ![userInfo respondsToSelector:@selector(followButton)]) return NO;
    SSFeedLiveFollowButton *button = userInfo.followButton;
    // 仅认新版官方关注按钮；旧版文本和装饰标签不是交互证据。
    return controls && controls.userInteractionEnabled &&
        status.userInfoView == userInfo && [userInfo isDescendantOfView:controls] &&
        [button isKindOfClass:objc_lookUpClass("SSFeedLiveFollowButton")] && button.enabled &&
        button.userInteractionEnabled && !button.hidden &&
        button.alpha > 0.01 && [button isDescendantOfView:controls];
}

static BOOL hg999_liveControllerStable(UIViewController *controller, UIWindow *window) {
    return controller && controller.viewIfLoaded.window == window &&
        !controller.isBeingDismissed && !controller.isBeingPresented &&
        controller.transitionCoordinator == nil;
}

/* 只接受实际选中的 root customTabBar 与其当前选中的直播预览，呈现或导航转场期间保守停用。 */
static BOOL hg999_liveRootAndBar(UIView *preview, UIWindow *window,
                                     SSTabBarController **rootOut, SSTabBar **barOut) {
    SSTabBarController *root = hg999_rootTabBarController();
    if (!root) return NO;
    SSTabBar *bar = root.customTabBar;
    UIViewController *selected = root.selectedViewController;
    if ([selected isKindOfClass:UINavigationController.class])
        selected = ((UINavigationController *)selected).visibleViewController;

    if (!root || !bar || !selected || !window || bar.window != window ||
        root.viewIfLoaded.window != window || selected.viewIfLoaded.window != window ||
        ![preview isDescendantOfView:selected.viewIfLoaded] ||
        !hg999_liveVisibleInWindow(bar, window) ||
        !hg999_liveVisibleInWindow(preview, window) ||
        bar.bounds.size.width <= 0 || bar.bounds.size.height <= 0 ||
        !bar.userInteractionEnabled || bar.layer.animationKeys.count != 0 ||
        !hg999_liveControllerStable(root, window) ||
        !hg999_liveControllerStable(selected, window) ||
        root.presentedViewController || selected.presentedViewController) return NO;

    UINavigationController *navigation = root.navigationController;
    if ([navigation.viewControllers containsObject:root] && navigation.topViewController != root)
        return NO;
    if (rootOut) *rootOut = root;
    if (barOut) *barOut = bar;
    return YES;
}

static BOOL hg999_liveHitPath(UIView *controls, UIWindow *window,
                                   HG999LiveRect movedWindowRect) {
    BOOL reachedWindow = NO;
    for (UIView *ancestor = controls.superview; ancestor; ancestor = ancestor.superview) {
        HG999LiveRect rect;
        if (ancestor.hidden || ancestor.alpha <= 0.01 || !ancestor.userInteractionEnabled ||
            !hg999_liveRectInWindow(ancestor, window, &rect)) return NO;
        // UIWindow 本身不裁去越界触摸，仍以其可见 bounds 作安全边界。
        if (ancestor == window) {
            CGRect clipped = CGRectIntersection(hg999_cgRect(rect), window.bounds);
            rect = hg999_rect(clipped);
            reachedWindow = YES;
        }
        // 即便 clipsToBounds=NO，UIView hitTest 仍逐层以 bounds 做 pointInside。
        if (!hg999_liveRectContains(rect, movedWindowRect)) return NO;
        if (ancestor == window) break;
    }
    return reachedWindow;
}

/* 输出父视图 center 的局部 delta；几何全在 window 坐标中计算，留白取原生控件到视口底缘的间距。 */
static double hg999_liveOffset(SSFeedLivePreviewStatusView *status, UIView *controls,
                                   HG999LivePlacement *placement,
                                   HG999LivePoint currentCenter,
                                   HG999LivePoint *nativeCenterOut,
                                   HG999LivePoint *parentDeltaOut) {
    UIWindow *window = status.window;
    SSFeedLiveRoomPreviewView *preview = hg999_livePreviewForStatus(status);
    UIView *parent = controls.superview;
    UIView *real = preview.realPreviewView;
    SSLiveRoomPreviewView *knownReal = [real isKindOfClass:objc_lookUpClass("SSLiveRoomPreviewView")]
        ? (SSLiveRoomPreviewView *)real : nil;
    UIView *stream = knownReal.playerContainerView;
    UIView *userInfo = status.userInfoView;
    SSTabBar *bar = nil;
    BOOL rootsMatch = hg999_liveRootAndBar(preview, window, NULL, &bar);
    BOOL renderSeparate = real && stream &&
        ![real isDescendantOfView:controls] && ![stream isDescendantOfView:controls] &&
        ![controls isDescendantOfView:stream] && ![controls isDescendantOfView:real];
    CGPoint anchor = controls.layer.anchorPoint;
    BOOL knownAnchor = fabs(anchor.x - 0.5) <= 1e-6 && fabs(anchor.y - 0.5) <= 1e-6;
    BOOL eligibility = hg999_livePlacementEligible((HG999LivePlacementEligibility){
        .featureEnabled = [[HG999Config hg999_shared] hg999_isEnabled],
        .confirmedStatusAndBottomContainer = status && preview &&
            preview.statusView == status && status.bottomContainer == controls &&
            [controls isDescendantOfView:status] && userInfo &&
            [userInfo isDescendantOfView:controls],
        .confirmedInteractiveControl = hg999_liveConfirmedInteractiveControls(status, controls),
        .rendererSeparate = renderSeparate,
        .sameWindow = window && parent && controls.window == window && real.window == window &&
            stream.window == window && bar.window == window &&
            hg999_liveVisibleInWindow(controls, window),
        .visibleRootTabBar = rootsMatch,
        .selectedPreview = rootsMatch,
        .stablePresentation = rootsMatch && knownAnchor,
        .hitPath = YES
    });
    if (!eligibility || !hg999_liveVisibleInWindow(status, window)) return 0.0;

    HG999LiveAffine parentToWindow, controlsToWindow;
    if (!hg999_liveAffineToWindow(parent, window, &parentToWindow) ||
        !hg999_liveAffineToWindow(controls, window, &controlsToWindow)) return 0.0;
    HG999LiveRect controlsRect, viewportRect, barRect;
    if (!hg999_liveTransformRect(hg999_rect(controls.bounds), controlsToWindow,
                                     &controlsRect) ||
        !hg999_liveRectInWindow(preview, window, &viewportRect) ||
        !hg999_liveRectInWindow(bar, window, &barRect)) return 0.0;

    // 由 center 基线移除当前插件位移，得到原生控件矩形；transform 从不读取或写回。
    HG999LivePoint nativeCenter = hg999_livePlacementObserve(placement, currentCenter);
    HG999LivePoint removeCurrent = {nativeCenter.x - currentCenter.x,
                                       nativeCenter.y - currentCenter.y};
    HG999LivePoint removeWindow = hg999_liveTransformVector(parentToWindow, removeCurrent);
    controlsRect = hg999_liveRectOffset(controlsRect, removeWindow);
    HG999LiveRect windowRect;
    if (!hg999_liveRectInWindow(window, window, &windowRect)) return 0.0;
    viewportRect = hg999_rect(CGRectIntersection(hg999_cgRect(viewportRect),
                                                     hg999_cgRect(windowRect)));
    barRect = hg999_rect(CGRectIntersection(hg999_cgRect(barRect),
                                                 hg999_cgRect(windowRect)));

    double lift = hg999_liveControlLift(controlsRect, viewportRect, barRect);
    if (lift <= 0.0) return 0.0;
    HG999LiveAffine windowToParent;
    if (!hg999_liveAffineInverse(parentToWindow, &windowToParent)) return 0.0;
    HG999LivePoint parentDelta = hg999_liveTransformVector(windowToParent,
                                                (HG999LivePoint){0.0, -lift});
    HG999LiveRect movedRect = hg999_liveRectOffset(controlsRect,
                                                           (HG999LivePoint){0.0, -lift});
    if (!hg999_livePointValid(parentDelta) || !hg999_liveHitPath(controls, window, movedRect))
        return 0.0;
    if (nativeCenterOut) *nativeCenterOut = nativeCenter;
    if (parentDeltaOut) *parentDeltaOut = parentDelta;
    return lift;
}

static void hg999_restoreLiveControls(UIView *status,
                                           HG999LivePreviewControlPlacement *snapshot) {
    UIView *controls = snapshot.controls;
    UIView *parent = snapshot.parent;
    if (controls && parent && controls.superview == parent &&
        [controls isDescendantOfView:status]) {
        HG999LivePoint restored;
        HG999LivePlacement placement = snapshot.placement;
        BOOL owned = hg999_livePlacementRestore(&placement,
            hg999_point(controls.center), &restored);
        snapshot.placement = placement;
        if (owned) controls.center = CGPointMake(restored.x, restored.y);
    }
    if (status) objc_setAssociatedObject(status, &hg999_liveControlPlacementKey,
                                          nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void hg999_updateLiveControls(SSFeedLivePreviewStatusView *status) {
    if (![NSThread isMainThread] || !status) return;
    hg999_registerLiveStatus(status);
    UIView *controls = status.bottomContainer;
    HG999LivePreviewControlPlacement *snapshot = objc_getAssociatedObject(
        status, &hg999_liveControlPlacementKey);
    if (snapshot && (snapshot.controls != controls || snapshot.parent != controls.superview)) {
        // 状态控件/父视图换绑时仅在旧父视图仍相同时还原；绝不把旧坐标写进新坐标系。
        hg999_restoreLiveControls(status, snapshot);
        snapshot = nil;
    }
    if (!controls || ![[HG999Config hg999_shared] hg999_isEnabled] ||
        !status.window || !controls.superview) {
        hg999_restoreLiveControls(status, snapshot);
        return;
    }

    if (!snapshot) {
        snapshot = [HG999LivePreviewControlPlacement new];
        snapshot.controls = controls;
        snapshot.parent = controls.superview;
        objc_setAssociatedObject(status, &hg999_liveControlPlacementKey, snapshot,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    HG999LivePoint current = hg999_point(controls.center);
    HG999LivePoint nativeCenter = current;
    HG999LivePoint parentDelta = {0, 0};
    HG999LivePlacement placement = snapshot.placement;
    double lift = hg999_liveOffset(status, controls, &placement, current,
                                        &nativeCenter, &parentDelta);
    snapshot.placement = placement;
    if (lift <= 0.0) {
        hg999_restoreLiveControls(status, snapshot);
        return;
    }
    HG999LivePoint target = {nativeCenter.x + parentDelta.x,
                                nativeCenter.y + parentDelta.y};
    if (placement.active &&
        hg999_livePointEqual(placement.appliedCenter, target) &&
        hg999_livePointEqual(current, target)) return;

    hg999_livePlacementApply(&placement, nativeCenter, parentDelta);
    snapshot.placement = placement;
    if (!hg999_livePointEqual(current, target))
        controls.center = CGPointMake(target.x, target.y);
}

void hg999_refreshLivePreviewControls(void) {
    void (^refresh)(void) = ^{
        if (!hg999_liveStatusRegistry) return;
        // 弱注册表只持有可见层级曾实际布局过的状态容器；无窗口对象恢复后退出注册。
        for (SSFeedLivePreviewStatusView *status in hg999_liveStatusRegistry.allObjects) {
            if (!status.window) {
                hg999_restoreLiveControls(status,
                    objc_getAssociatedObject(status, &hg999_liveControlPlacementKey));
                [hg999_liveStatusRegistry removeObject:status];
            } else {
                hg999_updateLiveControls(status);
            }
        }
    };
    if ([NSThread isMainThread]) refresh();
    else dispatch_async(dispatch_get_main_queue(), refresh);
}

%hook SSFeedLivePreviewStatusView
- (void)layoutSubviews {
    %orig;
    hg999_updateLiveControls((SSFeedLivePreviewStatusView *)self);
}
- (void)didMoveToWindow {
    %orig;
    hg999_updateLiveControls((SSFeedLivePreviewStatusView *)self);
}
%end

%hook SSFeedLiveRoomPreviewView
- (void)viewDidAppear {
    %orig;
    SSFeedLivePreviewStatusView *status = self.statusView;
    if (status) hg999_updateLiveControls(status);
    hg999_refreshLivePreviewControls();
}
- (void)viewWillDisAppear {
    SSFeedLivePreviewStatusView *status = self.statusView;
    hg999_restoreLiveControls(status,
        objc_getAssociatedObject(status, &hg999_liveControlPlacementKey));
    %orig;
}
- (void)willEndDisplay {
    SSFeedLivePreviewStatusView *status = self.statusView;
    hg999_restoreLiveControls(status,
        objc_getAssociatedObject(status, &hg999_liveControlPlacementKey));
    %orig;
}
%end
