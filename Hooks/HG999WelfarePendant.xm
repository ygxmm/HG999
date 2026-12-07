#import <objc/runtime.h>
#import "HG999Private.h"
#import "HG999WelfarePendantPolicy.h"

@interface HG999WelfarePendantState : NSObject {
@public
    HG999WelfarePendantVisibility visibility;
    BOOL applyingHidden;
}
@end
@implementation HG999WelfarePendantState
@end

static char hg999_welfarePendantStateKey;
static NSHashTable<UIView *> *hg999_mountedWelfarePendants;
static Class hg999_welfareBridgeClass;

static BOOL hg999_bridgeOwnsPendant(SSWelfareKmpHoverBridgeView *bridge) {
    UIView *bound = bridge.pendantView;
    if (![bound isKindOfClass:UIView.class] || bound == bridge || bound.window != bridge.window) return NO;

    id owner = bridge.context;
    if (!([owner isKindOfClass:objc_lookUpClass("SSWelfareShortVideoPendantManager")] ||
          [owner isKindOfClass:objc_lookUpClass("SSWelfareGlobalPendantManager")] ||
          [owner isKindOfClass:objc_lookUpClass("SSWelfareListenPendantManager")])) return NO;
    if (![owner respondsToSelector:@selector(kmpHoverBridgeView)] ||
        [(id<HG999WelfareBridgeOwner>)owner kmpHoverBridgeView] != bridge) return NO;

    // 桥也可能只是定位代理。仅当绑定内容独占桥的子视图路径时隐藏桥。
    for (UIView *child = bound; child != bridge; ) {
        UIView *parent = child.superview;
        NSArray<UIView *> *siblings = parent.subviews;
        if (siblings.count != 1 || siblings.firstObject != child) return NO;
        child = parent;
    }
    return YES;
}

static BOOL hg999_welfarePendantCanHide(UIView *view) {
    if (!view.window) return NO;
    return !hg999_welfareBridgeClass || ![view isKindOfClass:hg999_welfareBridgeClass] ||
        hg999_bridgeOwnsPendant((SSWelfareKmpHoverBridgeView *)view);
}

static BOOL hg999_shouldBlockWelfarePendant(void) {
    return [[HG999Config hg999_shared] hg999_isEnabled] &&
        hg999_isWelfarePendantBlocked();
}

static HG999WelfarePendantState *hg999_welfarePendantState(UIView *view, BOOL create) {
    HG999WelfarePendantState *state = objc_getAssociatedObject(view, &hg999_welfarePendantStateKey);
    if (!state && create) {
        state = [[HG999WelfarePendantState alloc] init];
        objc_setAssociatedObject(view, &hg999_welfarePendantStateKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

static void hg999_clearWelfarePendantState(UIView *view) {
    objc_setAssociatedObject(view, &hg999_welfarePendantStateKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static BOOL hg999_welfarePendantNativeHidden(UIView *view, BOOL hidden) {
    if (![NSThread isMainThread]) return hidden;
    HG999WelfarePendantState *state = hg999_welfarePendantState(view, NO);
    if (state && state->applyingHidden) return hidden;
    BOOL suppress = hg999_shouldBlockWelfarePendant() && hg999_welfarePendantCanHide(view);
    if (!suppress) {
        if (state) hg999_clearWelfarePendantState(view);
        return hidden;
    }
    if (!state) state = hg999_welfarePendantState(view, YES);
    return hg999_welfarePendantHidden(&state->visibility, YES, YES, hidden);
}

static void hg999_refreshWelfarePendant(UIView *view, BOOL blocked) {
    BOOL suppress = blocked && hg999_welfarePendantCanHide(view);
    HG999WelfarePendantState *state = hg999_welfarePendantState(view, suppress);
    if (!state || state->applyingHidden) return;
    BOOL current = view.hidden;
    BOOL hidden = hg999_welfarePendantHidden(&state->visibility, suppress, NO, current);
    if (current != hidden) {
        state->applyingHidden = YES;
        @try { view.hidden = hidden; }
        @finally { state->applyingHidden = NO; }
    }
    if (!suppress) hg999_clearWelfarePendantState(view);
}

static void hg999_welfarePendantMovedToWindow(UIView *view) {
    if (![NSThread isMainThread]) return;
    if (!view.window) {
        [hg999_mountedWelfarePendants removeObject:view];
        hg999_refreshWelfarePendant(view, NO);
        return;
    }
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        hg999_mountedWelfarePendants = [NSHashTable weakObjectsHashTable];
        [[NSNotificationCenter defaultCenter] addObserverForName:HG999PreferencesChanged
            object:[HG999Config hg999_shared] queue:[NSOperationQueue mainQueue]
            usingBlock:^(__unused NSNotification *note) {
                BOOL blocked = hg999_shouldBlockWelfarePendant();
                for (UIView *mounted in hg999_mountedWelfarePendants.allObjects) {
                    hg999_refreshWelfarePendant(mounted, blocked);
                }
            }];
    });
    [hg999_mountedWelfarePendants addObject:view];
    hg999_refreshWelfarePendant(view, hg999_shouldBlockWelfarePendant());
}

%group HG999WelfareCloseView
%hook SSWelfarePendantCloseView
- (void)didMoveToWindow {
    %orig;
    hg999_welfarePendantMovedToWindow(self);
}
- (void)setHidden:(BOOL)hidden {
    %orig(hg999_welfarePendantNativeHidden(self, hidden));
}
%end
%end

%group HG999WelfareAssembleView
%hook SSPendantAssembleView
- (void)didMoveToWindow {
    %orig;
    hg999_welfarePendantMovedToWindow(self);
}
- (void)setHidden:(BOOL)hidden {
    %orig(hg999_welfarePendantNativeHidden(self, hidden));
}
%end
%end

%group HG999WelfareCyberStudioView
%hook SSCyberStudioPendantAssembleView
- (void)didMoveToWindow {
    %orig;
    hg999_welfarePendantMovedToWindow(self);
}
- (void)setHidden:(BOOL)hidden {
    %orig(hg999_welfarePendantNativeHidden(self, hidden));
}
%end
%end

%group HG999WelfareCoinView
%hook SSWelfareGoldCoinPendantView
- (void)didMoveToWindow {
    %orig;
    hg999_welfarePendantMovedToWindow(self);
}
- (void)setHidden:(BOOL)hidden {
    %orig(hg999_welfarePendantNativeHidden(self, hidden));
}
%end
%end

%group HG999WelfareCircleView
%hook SSWelfarePendantCircleView
- (void)didMoveToWindow {
    %orig;
    hg999_welfarePendantMovedToWindow(self);
}
- (void)setHidden:(BOOL)hidden {
    %orig(hg999_welfarePendantNativeHidden(self, hidden));
}
%end
%end

%group HG999WelfareCouponView
%hook SSWelfarePendantBookCouponView
- (void)didMoveToWindow {
    %orig;
    hg999_welfarePendantMovedToWindow(self);
}
- (void)setHidden:(BOOL)hidden {
    %orig(hg999_welfarePendantNativeHidden(self, hidden));
}
%end
%end

%group HG999WelfareEdgeArrowView
%hook SSWelfarePendantHiddenArrowView
- (void)didMoveToWindow {
    %orig;
    hg999_welfarePendantMovedToWindow(self);
}
- (void)setHidden:(BOOL)hidden {
    %orig(hg999_welfarePendantNativeHidden(self, hidden));
}
%end
%end

%group HG999WelfareKmpBridge
%hook SSWelfareKmpHoverBridgeView
- (void)didMoveToWindow {
    %orig;
    hg999_welfarePendantMovedToWindow(self);
}
- (void)setHidden:(BOOL)hidden {
    %orig(hg999_welfarePendantNativeHidden(self, hidden));
}
- (void)bindPendantView:(id)view {
    %orig;
    hg999_welfarePendantMovedToWindow(self);
}
- (void)syncBridgeStateWithPendantView:(id)view forceLayout:(BOOL)force {
    %orig;
    hg999_welfarePendantMovedToWindow(self);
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
        hg999_welfareBridgeClass = bridgeClass;
        %init(HG999WelfareKmpBridge);
    }
    if (class_getSuperclass(objc_lookUpClass("SSWelfarePendantCloseView")) == viewClass) {
        %init(HG999WelfareCloseView);
    }
    if (class_getSuperclass(objc_lookUpClass("SSPendantAssembleView")) == viewClass) {
        %init(HG999WelfareAssembleView);
    }
    if (class_getSuperclass(objc_lookUpClass("SSCyberStudioPendantAssembleView")) == viewClass) {
        %init(HG999WelfareCyberStudioView);
    }
    if (class_getSuperclass(objc_lookUpClass("SSWelfareGoldCoinPendantView")) == viewClass) {
        %init(HG999WelfareCoinView);
    }
    if (class_getSuperclass(objc_lookUpClass("SSWelfarePendantCircleView")) == viewClass) {
        %init(HG999WelfareCircleView);
    }
    if (class_getSuperclass(objc_lookUpClass("SSWelfarePendantBookCouponView")) == viewClass) {
        %init(HG999WelfareCouponView);
    }
    if (class_getSuperclass(objc_lookUpClass("SSWelfarePendantHiddenArrowView")) == viewClass) {
        %init(HG999WelfareEdgeArrowView);
    }
}
