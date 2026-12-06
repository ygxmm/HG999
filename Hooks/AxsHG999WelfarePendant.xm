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
    BOOL suppress = view.window != nil && axs_hg999_shouldBlockWelfarePendant();
    if (!suppress) {
        if (state) axs_hg999_clearWelfarePendantState(view);
        return hidden;
    }
    if (!state) state = axs_hg999_welfarePendantState(view, YES);
    return axs_hg999_welfarePendantHidden(&state->visibility, YES, YES, hidden);
}

static void axs_hg999_refreshWelfarePendant(UIView *view, BOOL blocked) {
    BOOL suppress = view.window != nil && blocked;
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

%ctor {
    // 这些视图在同版中直接继承 UIView，避免同一 setter 沿挂件子类链被拦两次。
    Class viewClass = UIView.class;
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
