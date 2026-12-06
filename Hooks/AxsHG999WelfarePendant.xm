#import <objc/runtime.h>
#import "AxsHG999Private.h"
#import "AxsHG999WelfarePendantPolicy.h"

@interface AxsHG999WelfarePendantState : NSObject {
@public
    AxsHG999WelfarePendantVisibility visibility;
    BOOL applyingHidden;
}
@end
@implementation AxsHG999WelfarePendantState
@end

static char axs_hg999_welfarePendantStateKey;
static NSHashTable<UIView *> *axs_hg999_mountedWelfarePendants;
static Class axs_hg999_welfareBridgeClass;

static BOOL axs_hg999_bridgeOwnsPendant(SSWelfareKmpHoverBridgeView *bridge) {
    UIView *bound = bridge.pendantView;
    if (![bound isKindOfClass:UIView.class] || bound == bridge || bound.window != bridge.window) return NO;

    id owner = bridge.context;
    if (!([owner isKindOfClass:objc_lookUpClass("SSWelfareShortVideoPendantManager")] ||
          [owner isKindOfClass:objc_lookUpClass("SSWelfareGlobalPendantManager")] ||
          [owner isKindOfClass:objc_lookUpClass("SSWelfareListenPendantManager")])) return NO;
    if (![owner respondsToSelector:@selector(kmpHoverBridgeView)] ||
        [(id<AxsHG999WelfareBridgeOwner>)owner kmpHoverBridgeView] != bridge) return NO;

    // 桥也可能只是定位代理。仅当绑定内容独占桥的子视图路径时隐藏桥。
    for (UIView *child = bound; child != bridge; ) {
        UIView *parent = child.superview;
        NSArray<UIView *> *siblings = parent.subviews;
        if (siblings.count != 1 || siblings.firstObject != child) return NO;
        child = parent;
    }
    return YES;
}

static BOOL axs_hg999_welfarePendantCanHide(UIView *view) {
    if (!view.window) return NO;
    return !axs_hg999_welfareBridgeClass || ![view isKindOfClass:axs_hg999_welfareBridgeClass] ||
        axs_hg999_bridgeOwnsPendant((SSWelfareKmpHoverBridgeView *)view);
}

static BOOL axs_hg999_shouldBlockWelfarePendant(void) {
    return [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] &&
        axs_hg999_isWelfarePendantBlocked();
}

static AxsHG999WelfarePendantState *axs_hg999_welfarePendantState(UIView *view, BOOL create) {
    AxsHG999WelfarePendantState *state = objc_getAssociatedObject(view, &axs_hg999_welfarePendantStateKey);
    if (!state && create) {
        state = [[AxsHG999WelfarePendantState alloc] init];
        objc_setAssociatedObject(view, &axs_hg999_welfarePendantStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

static void axs_hg999_clearWelfarePendantState(UIView *view) {
    objc_setAssociatedObject(view, &axs_hg999_welfarePendantStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL axs_hg999_welfarePendantNativeHidden(UIView *view, BOOL hidden) {
    if (![NSThread isMainThread]) return hidden;
    AxsHG999WelfarePendantState *state = axs_hg999_welfarePendantState(view, NO);
    if (state && state->applyingHidden) return hidden;
    BOOL suppress = axs_hg999_shouldBlockWelfarePendant() && axs_hg999_welfarePendantCanHide(view);
    if (!suppress) {
        if (state) axs_hg999_clearWelfarePendantState(view);
        return hidden;
    }
    if (!state) state = axs_hg999_welfarePendantState(view, YES);
    return axs_hg999_welfarePendantHidden(&state->visibility, YES, YES, hidden);
}

static void axs_hg999_refreshWelfarePendant(UIView *view, BOOL blocked) {
    BOOL suppress = blocked && axs_hg999_welfarePendantCanHide(view);
    AxsHG999WelfarePendantState *state = axs_hg999_welfarePendantState(view, suppress);
    if (!state || state->applyingHidden) return;
    BOOL current = view.hidden;
    BOOL hidden = axs_hg999_welfarePendantHidden(&state->visibility, suppress, NO, current);
    if (current != hidden) {
        state->applyingHidden = YES;
        @try { view.hidden = hidden; }
        @finally { state->applyingHidden = NO; }
    }
    if (!suppress) axs_hg999_clearWelfarePendantState(view);
}

static void axs_hg999_welfarePendantMovedToWindow(UIView *view) {
    if (![NSThread isMainThread]) return;
    if (!view.window) {
        [axs_hg999_mountedWelfarePendants removeObject:view];
        axs_hg999_refreshWelfarePendant(view, NO);
        return;
    }
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        axs_hg999_mountedWelfarePendants = [NSHashTable weakObjectsHashTable];
        [[NSNotificationCenter defaultCenter] addObserverForName:AxsHG999PreferencesChanged
            object:[AxsHG999Config axs_hg999_shared] queue:[NSOperationQueue mainQueue]
            usingBlock:^(__unused NSNotification *note) {
                BOOL blocked = axs_hg999_shouldBlockWelfarePendant();
                for (UIView *mounted in axs_hg999_mountedWelfarePendants.allObjects) {
                    axs_hg999_refreshWelfarePendant(mounted, blocked);
                }
            }];
    });
    [axs_hg999_mountedWelfarePendants addObject:view];
    axs_hg999_refreshWelfarePendant(view, axs_hg999_shouldBlockWelfarePendant());
}

%group AxsHG999WelfareCloseView
%hook SSWelfarePendantCloseView
- (void)didMoveToWindow {
    %orig;
    axs_hg999_welfarePendantMovedToWindow(self);
}
- (void)setHidden:(BOOL)hidden {
    %orig(axs_hg999_welfarePendantNativeHidden(self, hidden));
}
%end
%end

%group AxsHG999WelfareAssembleView
%hook SSPendantAssembleView
- (void)didMoveToWindow {
    %orig;
    axs_hg999_welfarePendantMovedToWindow(self);
}
- (void)setHidden:(BOOL)hidden {
    %orig(axs_hg999_welfarePendantNativeHidden(self, hidden));
}
%end
%end

%group AxsHG999WelfareCyberStudioView
%hook SSCyberStudioPendantAssembleView
- (void)didMoveToWindow {
    %orig;
    axs_hg999_welfarePendantMovedToWindow(self);
}
- (void)setHidden:(BOOL)hidden {
    %orig(axs_hg999_welfarePendantNativeHidden(self, hidden));
}
%end
%end

%group AxsHG999WelfareCoinView
%hook SSWelfareGoldCoinPendantView
- (void)didMoveToWindow {
    %orig;
    axs_hg999_welfarePendantMovedToWindow(self);
}
- (void)setHidden:(BOOL)hidden {
    %orig(axs_hg999_welfarePendantNativeHidden(self, hidden));
}
%end
%end

%group AxsHG999WelfareCircleView
%hook SSWelfarePendantCircleView
- (void)didMoveToWindow {
    %orig;
    axs_hg999_welfarePendantMovedToWindow(self);
}
- (void)setHidden:(BOOL)hidden {
    %orig(axs_hg999_welfarePendantNativeHidden(self, hidden));
}
%end
%end

%group AxsHG999WelfareCouponView
%hook SSWelfarePendantBookCouponView
- (void)didMoveToWindow {
    %orig;
    axs_hg999_welfarePendantMovedToWindow(self);
}
- (void)setHidden:(BOOL)hidden {
    %orig(axs_hg999_welfarePendantNativeHidden(self, hidden));
}
%end
%end

%group AxsHG999WelfareEdgeArrowView
%hook SSWelfarePendantHiddenArrowView
- (void)didMoveToWindow {
    %orig;
    axs_hg999_welfarePendantMovedToWindow(self);
}
- (void)setHidden:(BOOL)hidden {
    %orig(axs_hg999_welfarePendantNativeHidden(self, hidden));
}
%end
%end

%group AxsHG999WelfareKmpBridge
%hook SSWelfareKmpHoverBridgeView
- (void)didMoveToWindow {
    %orig;
    axs_hg999_welfarePendantMovedToWindow(self);
}
- (void)setHidden:(BOOL)hidden {
    %orig(axs_hg999_welfarePendantNativeHidden(self, hidden));
}
- (void)bindPendantView:(id)view {
    %orig;
    axs_hg999_welfarePendantMovedToWindow(self);
}
- (void)syncBridgeStateWithPendantView:(id)view forceLayout:(BOOL)force {
    %orig;
    axs_hg999_welfarePendantMovedToWindow(self);
}
%end
%end

%ctor {
    // 这些视图在同版中直接继承 UIView，避免同一 setter 沿挂件子类链被拦两次。
    Class viewClass = UIView.class;
    Class bridgeClass = objc_lookUpClass("SSWelfareKmpHoverBridgeView");
    if (bridgeClass && class_getSuperclass(bridgeClass) == viewClass &&
        class_getInstanceMethod(bridgeClass, @selector(bindPendantView:)) &&
        class_getInstanceMethod(bridgeClass, @selector(syncBridgeStateWithPendantView:forceLayout:)) &&
        class_getInstanceMethod(bridgeClass, @selector(context)) &&
        class_getInstanceMethod(bridgeClass, @selector(pendantView))) {
        axs_hg999_welfareBridgeClass = bridgeClass;
        %init(AxsHG999WelfareKmpBridge);
    }
    if (class_getSuperclass(objc_lookUpClass("SSWelfarePendantCloseView")) == viewClass) {
        %init(AxsHG999WelfareCloseView);
    }
    if (class_getSuperclass(objc_lookUpClass("SSPendantAssembleView")) == viewClass) {
        %init(AxsHG999WelfareAssembleView);
    }
    if (class_getSuperclass(objc_lookUpClass("SSCyberStudioPendantAssembleView")) == viewClass) {
        %init(AxsHG999WelfareCyberStudioView);
    }
    if (class_getSuperclass(objc_lookUpClass("SSWelfareGoldCoinPendantView")) == viewClass) {
        %init(AxsHG999WelfareCoinView);
    }
    if (class_getSuperclass(objc_lookUpClass("SSWelfarePendantCircleView")) == viewClass) {
        %init(AxsHG999WelfareCircleView);
    }
    if (class_getSuperclass(objc_lookUpClass("SSWelfarePendantBookCouponView")) == viewClass) {
        %init(AxsHG999WelfareCouponView);
    }
    if (class_getSuperclass(objc_lookUpClass("SSWelfarePendantHiddenArrowView")) == viewClass) {
        %init(AxsHG999WelfareEdgeArrowView);
    }
}
