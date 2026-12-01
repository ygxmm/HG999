#import <objc/message.h>
#import <objc/runtime.h>

#import "AxsHG999Private.h"
#import "AxsHG999LivePreviewGeometry.h"

@interface AxsHG999LivePreviewControlPlacement : NSObject
@property (nonatomic, weak) UIView *controls;
@property (nonatomic, weak) UIView *parent;
@property (nonatomic) AxsHG999LivePlacement placement;
@end
@implementation AxsHG999LivePreviewControlPlacement
@end

static char axs_hg999_liveControlPlacementKey;
static NSHashTable<UIView *> *axs_hg999_liveStatusRegistry;

static id axs_hg999_liveObject(id object, SEL selector) {
    return object && [object respondsToSelector:selector]
        ? ((id (*)(id, SEL))objc_msgSend)(object, selector) : nil;
}

static BOOL axs_hg999_liveKind(id object, const char *className) {
    Class type = objc_lookUpClass(className);
    return type && [object isKindOfClass:type];
}

static void axs_hg999_registerLiveStatus(UIView *status) {
    if (![NSThread isMainThread] || !status) return;
    if (!axs_hg999_liveStatusRegistry)
        axs_hg999_liveStatusRegistry = [NSHashTable weakObjectsHashTable];
    [axs_hg999_liveStatusRegistry addObject:status];
}

static AxsHG999LivePoint axs_hg999_point(CGPoint point) {
    return (AxsHG999LivePoint){point.x, point.y};
}

static AxsHG999LiveRect axs_hg999_rect(CGRect rect) {
    return (AxsHG999LiveRect){rect.origin.x, rect.origin.y,
                              rect.size.width, rect.size.height};
}

static CGRect axs_hg999_cgRect(AxsHG999LiveRect rect) {
    return CGRectMake(rect.x, rect.y, rect.width, rect.height);
}

/* 由 UIKit 的点转换采样出精确的二维 affine；非轴对齐的斜切/任意旋转保守拒绝。 */
static BOOL axs_hg999_liveAffineToWindow(UIView *view, UIWindow *window,
                                         AxsHG999LiveAffine *result) {
    if (!view || !window || view.window != window || !result) return NO;
    CGPoint origin = [view convertPoint:CGPointZero toView:window];
    CGPoint unitX = [view convertPoint:CGPointMake(1, 0) toView:window];
    CGPoint unitY = [view convertPoint:CGPointMake(0, 1) toView:window];
    AxsHG999LiveAffine affine = {
        unitX.x - origin.x, unitX.y - origin.y,
        unitY.x - origin.x, unitY.y - origin.y,
        origin.x, origin.y
    };
    if (!axs_hg999_liveAffineRectIsAxisAligned(affine)) return NO;

    // 检查第四角，拒绝透视/非线性映射，避免用错误局部向量触控错位。
    CGPoint farCorner = [view convertPoint:CGPointMake(17, 23) toView:window];
    AxsHG999LivePoint predicted = axs_hg999_liveAffineApply(affine,
                                                           (AxsHG999LivePoint){17, 23});
    if (fabs(farCorner.x - predicted.x) > 0.25 ||
        fabs(farCorner.y - predicted.y) > 0.25) return NO;
    *result = affine;
    return YES;
}

static BOOL axs_hg999_liveRectInWindow(UIView *view, UIWindow *window,
                                       AxsHG999LiveRect *result) {
    AxsHG999LiveAffine affine;
    return axs_hg999_liveAffineToWindow(view, window, &affine) &&
        axs_hg999_liveTransformRect(axs_hg999_rect(view.bounds), affine, result);
}

static UIView *axs_hg999_livePreviewForStatus(UIView *status) {
    UIView *preview = status.superview;
    for (NSUInteger depth = 0; preview && depth < 12; depth++, preview = preview.superview) {
        if (axs_hg999_liveKind(preview, "SSFeedLiveRoomPreviewView") &&
            axs_hg999_liveObject(preview, NSSelectorFromString(@"statusView")) == status)
            return preview;
    }
    return nil;
}

static BOOL axs_hg999_liveVisibleInWindow(UIView *view, UIWindow *window) {
    if (!view || !window || view.window != window) return NO;
    BOOL foundWindow = NO;
    for (UIView *ancestor = view; ancestor; ancestor = ancestor.superview) {
        if (ancestor.hidden || ancestor.alpha <= 0.01 ||
            ancestor.layer.animationKeys.count != 0) return NO;
        if (ancestor == window) { foundWindow = YES; break; }
    }
    return foundWindow;
}

static BOOL axs_hg999_liveHasEnabledControl(UIView *root) {
    if (!root) return NO;
    NSMutableArray<UIView *> *pending = [NSMutableArray arrayWithObject:root];
    NSUInteger visited = 0;
    while (pending.count && visited++ < 128) {
        UIView *view = pending.lastObject;
        [pending removeLastObject];
        if ([view isKindOfClass:UIControl.class] &&
            ((UIControl *)view).enabled && view.userInteractionEnabled &&
            !view.hidden && view.alpha > 0.01) return YES;
        if (visited < 128) [pending addObjectsFromArray:view.subviews];
    }
    return NO;
}

static BOOL axs_hg999_liveConfirmedInteractiveControls(UIView *status, UIView *controls) {
    UIView *userInfo = axs_hg999_liveObject(status, NSSelectorFromString(@"userInfoView"));
    BOOL knownUserInfo = axs_hg999_liveKind(userInfo, "SSFeedLiveUserInfoView") ||
        axs_hg999_liveKind(userInfo, "SSFeedLiveUserInfoNewView");
    // 只认状态容器公布的 userInfo 和已知类中的真实 UIControl；在线标签的装饰视图不算点击证据。
    return controls && controls.userInteractionEnabled && userInfo && knownUserInfo &&
        [userInfo isDescendantOfView:controls] && axs_hg999_liveHasEnabledControl(userInfo);
}

static BOOL axs_hg999_liveControllerStable(UIViewController *controller, UIWindow *window) {
    return controller && controller.viewIfLoaded.window == window &&
        !controller.isBeingDismissed && !controller.isBeingPresented &&
        controller.transitionCoordinator == nil;
}

/* 只接受实际选中的 root customTabBar 与其当前选中直播预览，presentation/导航转场期间保守停用。 */
static BOOL axs_hg999_liveRootAndBar(UIView *preview, UIWindow *window,
                                     SSTabBarController **rootOut, SSTabBar **barOut) {
    Class manager = objc_getClass("SSNavigationManager");
    SSTabBarController *root = axs_hg999_liveObject(manager,
        @selector(getRootTabBarController));
    SSTabBar *bar = root.customTabBar;
    UIViewController *selected = root.selectedViewController;
    if ([selected isKindOfClass:UINavigationController.class])
        selected = ((UINavigationController *)selected).visibleViewController;

    if (!root || !bar || !selected || !window || bar.window != window ||
        root.viewIfLoaded.window != window || selected.viewIfLoaded.window != window ||
        ![preview isDescendantOfView:selected.viewIfLoaded] ||
        !axs_hg999_liveVisibleInWindow(bar, window) ||
        !axs_hg999_liveVisibleInWindow(preview, window) ||
        bar.bounds.size.width <= 0 || bar.bounds.size.height <= 0 ||
        !bar.userInteractionEnabled || bar.layer.animationKeys.count != 0 ||
        !axs_hg999_liveControllerStable(root, window) ||
        !axs_hg999_liveControllerStable(selected, window) ||
        root.presentedViewController || selected.presentedViewController) return NO;

    UINavigationController *navigation = root.navigationController;
    if ([navigation.viewControllers containsObject:root] && navigation.topViewController != root)
        return NO;
    if (rootOut) *rootOut = root;
    if (barOut) *barOut = bar;
    return YES;
}

static BOOL axs_hg999_liveHitPath(UIView *controls, UIWindow *window,
                                   AxsHG999LiveRect movedWindowRect) {
    BOOL reachedWindow = NO;
    for (UIView *ancestor = controls.superview; ancestor; ancestor = ancestor.superview) {
        AxsHG999LiveRect rect;
        if (ancestor.hidden || ancestor.alpha <= 0.01 || !ancestor.userInteractionEnabled ||
            !axs_hg999_liveRectInWindow(ancestor, window, &rect)) return NO;
        // UIWindow 本身不裁去越界触摸，仍以其可见 bounds 作安全边界。
        if (ancestor == window) {
            CGRect clipped = CGRectIntersection(axs_hg999_cgRect(rect), window.bounds);
            rect = axs_hg999_rect(clipped);
            reachedWindow = YES;
        }
        // 即便 clipsToBounds=NO，UIView hitTest 仍逐层以 bounds 做 pointInside。
        if (!axs_hg999_liveRectContains(rect, movedWindowRect)) return NO;
        if (ancestor == window) break;
    }
    return reachedWindow;
}

/* 输出父视图 center 的局部 delta；几何全在 window 坐标中计算，留白取原生控件到 viewport 底缘的间距。 */
static double axs_hg999_liveOffset(UIView *status, UIView *controls,
                                   AxsHG999LivePlacement *placement,
                                   AxsHG999LivePoint currentCenter,
                                   AxsHG999LivePoint *nativeCenterOut,
                                   AxsHG999LivePoint *parentDeltaOut) {
    UIWindow *window = status.window;
    UIView *preview = axs_hg999_livePreviewForStatus(status);
    UIView *parent = controls.superview;
    UIView *real = axs_hg999_liveObject(preview, NSSelectorFromString(@"realPreviewView"));
    UIView *stream = axs_hg999_liveObject(real, NSSelectorFromString(@"playerContainerView"));
    UIView *userInfo = axs_hg999_liveObject(status, NSSelectorFromString(@"userInfoView"));
    SSTabBar *bar = nil;
    BOOL rootsMatch = axs_hg999_liveRootAndBar(preview, window, NULL, &bar);
    BOOL renderSeparate = real && stream &&
        ![real isDescendantOfView:controls] && ![stream isDescendantOfView:controls] &&
        ![controls isDescendantOfView:stream] && ![controls isDescendantOfView:real];
    CGPoint anchor = controls.layer.anchorPoint;
    BOOL knownAnchor = fabs(anchor.x - 0.5) <= 1e-6 && fabs(anchor.y - 0.5) <= 1e-6;
    BOOL eligibility = axs_hg999_livePlacementEligible((AxsHG999LivePlacementEligibility){
        .featureEnabled = [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled],
        .confirmedStatusAndBottomContainer = axs_hg999_liveKind(status, "SSFeedLivePreviewStatusView") &&
            preview && axs_hg999_liveObject(preview, NSSelectorFromString(@"statusView")) == status &&
            axs_hg999_liveObject(status, NSSelectorFromString(@"bottomContainer")) == controls &&
            [controls isDescendantOfView:status] && userInfo &&
            [userInfo isDescendantOfView:controls],
        .confirmedInteractiveControl = axs_hg999_liveConfirmedInteractiveControls(status, controls),
        .rendererSeparate = renderSeparate,
        .sameWindow = window && parent && controls.window == window && real.window == window &&
            bar.window == window && axs_hg999_liveVisibleInWindow(controls, window),
        .visibleRootTabBar = rootsMatch,
        .selectedPreview = rootsMatch,
        .stablePresentation = rootsMatch && knownAnchor,
        .hitPath = YES
    });
    if (!eligibility || !axs_hg999_liveVisibleInWindow(status, window)) return 0.0;

    AxsHG999LiveAffine parentToWindow, controlsToWindow;
    if (!axs_hg999_liveAffineToWindow(parent, window, &parentToWindow) ||
        !axs_hg999_liveAffineToWindow(controls, window, &controlsToWindow)) return 0.0;
    AxsHG999LiveRect controlsRect, viewportRect, barRect;
    if (!axs_hg999_liveTransformRect(axs_hg999_rect(controls.bounds), controlsToWindow,
                                     &controlsRect) ||
        !axs_hg999_liveRectInWindow(preview, window, &viewportRect) ||
        !axs_hg999_liveRectInWindow(bar, window, &barRect)) return 0.0;

    // 由 center 基线移除当前插件位移，得到原生控件矩形；transform 从不读取或写回。
    AxsHG999LivePoint nativeCenter = axs_hg999_livePlacementObserve(placement, currentCenter);
    AxsHG999LivePoint removeCurrent = {nativeCenter.x - currentCenter.x,
                                       nativeCenter.y - currentCenter.y};
    AxsHG999LivePoint removeWindow = axs_hg999_liveTransformVector(parentToWindow, removeCurrent);
    controlsRect = axs_hg999_liveRectOffset(controlsRect, removeWindow);
    AxsHG999LiveRect windowRect;
    if (!axs_hg999_liveRectInWindow(window, window, &windowRect)) return 0.0;
    viewportRect = axs_hg999_rect(CGRectIntersection(axs_hg999_cgRect(viewportRect),
                                                     axs_hg999_cgRect(windowRect)));
    barRect = axs_hg999_rect(CGRectIntersection(axs_hg999_cgRect(barRect),
                                                 axs_hg999_cgRect(windowRect)));

    double lift = axs_hg999_liveControlLift(controlsRect, viewportRect, barRect);
    if (lift <= 0.0) return 0.0;
    AxsHG999LiveAffine windowToParent;
    if (!axs_hg999_liveAffineInverse(parentToWindow, &windowToParent)) return 0.0;
    AxsHG999LivePoint parentDelta = axs_hg999_liveTransformVector(windowToParent,
                                                (AxsHG999LivePoint){0.0, -lift});
    AxsHG999LiveRect movedRect = axs_hg999_liveRectOffset(controlsRect,
                                                           (AxsHG999LivePoint){0.0, -lift});
    if (!axs_hg999_livePointValid(parentDelta) || !axs_hg999_liveHitPath(controls, window, movedRect))
        return 0.0;
    if (nativeCenterOut) *nativeCenterOut = nativeCenter;
    if (parentDeltaOut) *parentDeltaOut = parentDelta;
    return lift;
}

static void axs_hg999_restoreLiveControls(UIView *status,
                                           AxsHG999LivePreviewControlPlacement *snapshot) {
    UIView *controls = snapshot.controls;
    UIView *parent = snapshot.parent;
    if (controls && parent && controls.superview == parent &&
        [controls isDescendantOfView:status]) {
        AxsHG999LivePoint restored;
        AxsHG999LivePlacement placement = snapshot.placement;
        BOOL owned = axs_hg999_livePlacementRestore(&placement,
            axs_hg999_point(controls.center), &restored);
        snapshot.placement = placement;
        if (owned) controls.center = CGPointMake(restored.x, restored.y);
    }
    if (status) objc_setAssociatedObject(status, &axs_hg999_liveControlPlacementKey,
                                          nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static void axs_hg999_updateLiveControls(UIView *status) {
    if (![NSThread isMainThread] || !status) return;
    axs_hg999_registerLiveStatus(status);
    UIView *controls = axs_hg999_liveObject(status, NSSelectorFromString(@"bottomContainer"));
    AxsHG999LivePreviewControlPlacement *snapshot = objc_getAssociatedObject(
        status, &axs_hg999_liveControlPlacementKey);
    if (snapshot && (snapshot.controls != controls || snapshot.parent != controls.superview)) {
        // 状态控件/父视图换绑时仅在旧父视图仍相同时还原；绝不把旧坐标写进新坐标系。
        axs_hg999_restoreLiveControls(status, snapshot);
        snapshot = nil;
    }
    if (!controls || ![[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] ||
        !status.window || !controls.superview) {
        axs_hg999_restoreLiveControls(status, snapshot);
        return;
    }

    if (!snapshot) {
        snapshot = [AxsHG999LivePreviewControlPlacement new];
        snapshot.controls = controls;
        snapshot.parent = controls.superview;
        objc_setAssociatedObject(status, &axs_hg999_liveControlPlacementKey, snapshot,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    AxsHG999LivePoint current = axs_hg999_point(controls.center);
    AxsHG999LivePoint nativeCenter = current;
    AxsHG999LivePoint parentDelta = {0, 0};
    AxsHG999LivePlacement placement = snapshot.placement;
    double lift = axs_hg999_liveOffset(status, controls, &placement, current,
                                        &nativeCenter, &parentDelta);
    snapshot.placement = placement;
    if (lift <= 0.0) {
        axs_hg999_restoreLiveControls(status, snapshot);
        return;
    }
    AxsHG999LivePoint target = {nativeCenter.x + parentDelta.x,
                                nativeCenter.y + parentDelta.y};
    if (placement.active &&
        axs_hg999_livePointEqual(placement.appliedCenter, target) &&
        axs_hg999_livePointEqual(current, target)) return;

    axs_hg999_livePlacementApply(&placement, nativeCenter, parentDelta);
    snapshot.placement = placement;
    if (!axs_hg999_livePointEqual(current, target))
        controls.center = CGPointMake(target.x, target.y);
}

void axs_hg999_refreshLivePreviewControls(void) {
    void (^refresh)(void) = ^{
        if (!axs_hg999_liveStatusRegistry) return;
        // 弱注册表只持有可见层级曾实际布局过的状态容器；无窗口对象恢复后退出注册。
        for (UIView *status in axs_hg999_liveStatusRegistry.allObjects) {
            if (!status.window) {
                axs_hg999_restoreLiveControls(status,
                    objc_getAssociatedObject(status, &axs_hg999_liveControlPlacementKey));
                [axs_hg999_liveStatusRegistry removeObject:status];
            } else {
                axs_hg999_updateLiveControls(status);
            }
        }
    };
    if ([NSThread isMainThread]) refresh();
    else dispatch_async(dispatch_get_main_queue(), refresh);
}

%hook SSFeedLivePreviewStatusView
- (void)layoutSubviews {
    %orig;
    axs_hg999_updateLiveControls((UIView *)self);
}
- (void)didMoveToWindow {
    %orig;
    axs_hg999_updateLiveControls((UIView *)self);
}
%end

%hook SSFeedLiveRoomPreviewView
- (void)viewDidAppear {
    %orig;
    UIView *status = axs_hg999_liveObject(self, NSSelectorFromString(@"statusView"));
    if (status) axs_hg999_updateLiveControls(status);
    axs_hg999_refreshLivePreviewControls();
}
- (void)viewWillDisAppear {
    UIView *status = axs_hg999_liveObject(self, NSSelectorFromString(@"statusView"));
    axs_hg999_restoreLiveControls(status,
        objc_getAssociatedObject(status, &axs_hg999_liveControlPlacementKey));
    %orig;
}
- (void)willEndDisplay {
    UIView *status = axs_hg999_liveObject(self, NSSelectorFromString(@"statusView"));
    axs_hg999_restoreLiveControls(status,
        objc_getAssociatedObject(status, &axs_hg999_liveControlPlacementKey));
    %orig;
}
%end
