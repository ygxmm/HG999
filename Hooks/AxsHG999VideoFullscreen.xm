#import <objc/message.h>
#import <objc/runtime.h>

#import "AxsHG999Private.h"

// 通过运行时获取红果根标签栏控制器，避免生成私有类链接符号。
static SSTabBarController *axs_hg999_rootTabBarController(void) {
    Class managerClass = objc_getClass("SSNavigationManager");
    if (!managerClass) {
        return nil;
    }
    return ((id (*)(id, SEL))objc_msgSend)(managerClass,
                                           @selector(getRootTabBarController));
}

// 根栏判定独立于开关；透明关闭时仍需识别并恢复已处理的背景视图。
static BOOL axs_hg999_isRootTabBar(SSTabBar *tabBar) {
    if (!tabBar) {
        return NO;
    }

    SSTabBarController *controller = axs_hg999_rootTabBarController();
    return controller && controller.customTabBar == tabBar;
}

static BOOL axs_hg999_shouldClearRootTabBar(SSTabBar *tabBar) {
    return axs_hg999_isRootTabBar(tabBar) &&
           [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] &&
           axs_hg999_isTabBarBackgroundTransparent();
}

// 动态读取私有背景 ivar，避免产生私有类或 ivar 的静态链接依赖。
static id axs_hg999_backgroundValueForKey(SSTabBar *tabBar, NSString *key) {
    @try {
        return [tabBar valueForKey:key];
    } @catch (NSException *exception) {
        (void)exception;
        return nil;
    }
}

static char axs_hg999_tabBarStateKey;

static NSMutableDictionary *axs_hg999_tabBarState(SSTabBar *tabBar) {
    NSMutableDictionary *state = objc_getAssociatedObject(tabBar, &axs_hg999_tabBarStateKey);
    if (!state) {
        state = [@{@"snapshots": [NSMutableArray array],
                   @"updateDepth": @0,
                   @"writingClear": @NO,
                   @"writingNative": @NO} mutableCopy];
        objc_setAssociatedObject(tabBar, &axs_hg999_tabBarStateKey, state,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

// 只操作已确认的直接背景子视图；不遍历 UIVisualEffectView 内部树。
static NSArray<UIView *> *axs_hg999_rootTabBarBackgroundViews(SSTabBar *tabBar) {
    NSMutableArray<UIView *> *views = [NSMutableArray array];
    for (NSString *key in @[@"lightEffectView", @"darkEffectView", @"lineView"]) {
        id value = axs_hg999_backgroundValueForKey(tabBar, key);
        if ([value isKindOfClass:UIView.class] && [value superview] == tabBar) {
            [views addObject:(UIView *)value];
        }
    }

    id imageValue = axs_hg999_backgroundValueForKey(tabBar, @"backgroundImageView");
    if ([imageValue isKindOfClass:UIImageView.class] && [imageValue superview] == tabBar) {
        UIImageView *backgroundImage = (UIImageView *)imageValue;
        if (backgroundImage.image || backgroundImage.layer.contents) {
            [views addObject:backgroundImage];
        }
    }
    return views;
}

static NSArray<UIView *> *axs_hg999_rootTabBarButtons(SSTabBar *tabBar) {
    id value = axs_hg999_backgroundValueForKey(tabBar, @"contentView");
    if (![value isKindOfClass:UIView.class] || [value superview] != tabBar) {
        return @[];
    }

    NSMutableArray<UIView *> *buttons = [NSMutableArray array];
    for (UIView *view in ((UIView *)value).subviews) {
        if ([NSStringFromClass(view.class) containsString:@"SSTabBarTextButton"]) {
            [buttons addObject:view];
        }
    }
    return buttons;
}

static void axs_hg999_rememberNativeBackgroundColor(SSTabBar *tabBar, UIColor *color) {
    axs_hg999_tabBarState(tabBar)[@"nativeBackgroundColor"] = color ?: NSNull.null;
}

static void axs_hg999_restoreRootTabBarBackgroundViews(SSTabBar *tabBar) {
    NSMutableArray *snapshots = axs_hg999_tabBarState(tabBar)[@"snapshots"];
    for (NSDictionary *snapshot in [snapshots copy]) {
        UIView *view = snapshot[@"view"];
        view.alpha = [snapshot[@"alpha"] doubleValue];
        if (!snapshot[@"alphaOnly"]) {
            view.hidden = [snapshot[@"hidden"] boolValue];
        }
    }
    [snapshots removeAllObjects];
}

static void axs_hg999_maskRootTabBarBackgroundViews(SSTabBar *tabBar) {
    NSMutableDictionary *state = axs_hg999_tabBarState(tabBar);
    NSMutableArray *snapshots = state[@"snapshots"];
    for (UIView *view in axs_hg999_rootTabBarBackgroundViews(tabBar)) {
        BOOL hasSnapshot = NO;
        for (NSDictionary *snapshot in snapshots) {
            if (snapshot[@"view"] == view) {
                hasSnapshot = YES;
                break;
            }
        }
        if (!hasSnapshot) {
            [snapshots addObject:@{@"view": view,
                                  @"alpha": @(view.alpha),
                                  @"hidden": @(view.hidden)}];
        }
        view.alpha = 0.0;
        view.hidden = YES;
    }

    for (UIView *button in axs_hg999_rootTabBarButtons(tabBar)) {
        if (button.alpha > 0.01) {
            continue;
        }
        BOOL hasSnapshot = NO;
        for (NSDictionary *snapshot in snapshots) {
            if (snapshot[@"view"] == button) {
                hasSnapshot = YES;
                break;
            }
        }
        if (!hasSnapshot) {
            [snapshots addObject:@{@"view": button,
                                  @"alpha": @(button.alpha),
                                  @"alphaOnly": @YES}];
        }
        button.alpha = 1.0;
    }
}

static void axs_hg999_writeClearBackground(SSTabBar *tabBar) {
    NSMutableDictionary *state = axs_hg999_tabBarState(tabBar);
    state[@"writingClear"] = @YES;
    tabBar.backgroundColor = [UIColor clearColor];
    state[@"writingClear"] = @NO;
}

static void axs_hg999_writeNativeBackgroundColor(SSTabBar *tabBar) {
    id nativeColor = axs_hg999_tabBarState(tabBar)[@"nativeBackgroundColor"];
    if (!nativeColor) {
        return;
    }
    UIColor *color = nativeColor == NSNull.null ? nil : nativeColor;
    if (![tabBar.backgroundColor isEqual:color]) {
        NSMutableDictionary *state = axs_hg999_tabBarState(tabBar);
        state[@"writingNative"] = @YES;
        tabBar.backgroundColor = color;
        state[@"writingNative"] = @NO;
    }
}

static void axs_hg999_beginNativeTabBarUpdate(SSTabBar *tabBar) {
    if (!axs_hg999_isRootTabBar(tabBar)) {
        return;
    }
    axs_hg999_restoreRootTabBarBackgroundViews(tabBar);
    NSMutableDictionary *state = axs_hg999_tabBarState(tabBar);
    if (!state[@"nativeBackgroundColor"]) {
        axs_hg999_rememberNativeBackgroundColor(tabBar, tabBar.backgroundColor);
    }
    state[@"updateDepth"] = @([state[@"updateDepth"] integerValue] + 1);
}

static void axs_hg999_endNativeTabBarUpdate(SSTabBar *tabBar) {
    if (!tabBar) {
        return;
    }
    NSMutableDictionary *state = objc_getAssociatedObject(tabBar, &axs_hg999_tabBarStateKey);
    if (!state) {
        return;
    }
    NSInteger depth = MAX(0, [state[@"updateDepth"] integerValue] - 1);
    state[@"updateDepth"] = @(depth);
    if (depth > 0) {
        return;
    }

    if (axs_hg999_shouldClearRootTabBar(tabBar)) {
        if (![tabBar.backgroundColor isEqual:[UIColor clearColor]]) {
            axs_hg999_writeClearBackground(tabBar);
        }
        axs_hg999_maskRootTabBarBackgroundViews(tabBar);
    } else {
        axs_hg999_restoreRootTabBarBackgroundViews(tabBar);
        axs_hg999_writeNativeBackgroundColor(tabBar);
    }
}

%hook SSTabBar

- (void)setBackgroundColor:(UIColor *)color {
    if (!axs_hg999_isRootTabBar(self)) {
        %orig(color);
        return;
    }

    NSMutableDictionary *state = axs_hg999_tabBarState(self);
    BOOL writingClear = [state[@"writingClear"] boolValue];
    BOOL writingNative = [state[@"writingNative"] boolValue];
    BOOL transparent = axs_hg999_shouldClearRootTabBar(self);
    BOOL nestedInNativeUpdate = [state[@"updateDepth"] integerValue] > 0;
    if (!nestedInNativeUpdate) {
        axs_hg999_restoreRootTabBarBackgroundViews(self);
    }
    if (!writingClear && !writingNative) {
        axs_hg999_rememberNativeBackgroundColor(self, color);
    }

    if (transparent) {
        %orig([UIColor clearColor]);
        if (!nestedInNativeUpdate && !writingClear) {
            axs_hg999_maskRootTabBarBackgroundViews(self);
        }
    } else {
        %orig(color);
    }
}

- (void)applyTabBarAppearanceStyle:(SSTabBarAppearanceStyle *)style
                  refreshForeground:(BOOL)refreshForeground
                      refreshImages:(BOOL)refreshImages {
    axs_hg999_beginNativeTabBarUpdate(self);
    %orig;
    axs_hg999_endNativeTabBarUpdate(self);
}

- (void)layoutSubviews {
    axs_hg999_beginNativeTabBarUpdate(self);
    %orig;
    axs_hg999_endNativeTabBarUpdate(self);
}

%end

%hook SSTabBarController

- (void)settleBottomTabBarAppearanceWithTabModel:(id)tabModel
                              useVideoFeedStyle:(BOOL)useVideoFeedStyle
                            sourceViewController:(id)sourceViewController {
    SSTabBarController *rootController = axs_hg999_rootTabBarController();
    SSTabBar *tabBar = rootController == self ? self.customTabBar : nil;
    axs_hg999_beginNativeTabBarUpdate(tabBar);
    %orig;
    axs_hg999_endNativeTabBarUpdate(tabBar);
    if (rootController == self) {
        axs_hg999_refreshLivePreviewControls();
    }
}

%end
