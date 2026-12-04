#import <objc/runtime.h>

#import "AxsHG999Private.h"

// 根栏解析由集中原生接口头提供；不重复查找或链接红果私有类。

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

static char axs_hg999_tabBarStateKey;

static NSMutableDictionary *axs_hg999_tabBarState(SSTabBar *tabBar) {
    NSMutableDictionary *state = objc_getAssociatedObject(tabBar, &axs_hg999_tabBarStateKey);
    if (!state) {
        state = [@{@"snapshots": [NSMutableArray array],
                   @"updateDepth": @0,
                   @"itemsApplyScheduled": @NO,
                   @"writingClear": @NO,
                   @"writingNative": @NO} mutableCopy];
        objc_setAssociatedObject(tabBar, &axs_hg999_tabBarStateKey, state,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return state;
}

// 延迟到父栏和contentView原生布局均完成后统一写显隐/几何；hidden状态始终保持，不闪出隐藏项。
static void axs_hg999_scheduleTabBarItems(SSTabBar *tabBar) {
    if (!axs_hg999_isRootTabBar(tabBar)) return;
    NSMutableDictionary *state = axs_hg999_tabBarState(tabBar);
    if ([state[@"itemsApplyScheduled"] boolValue]) return;
    state[@"itemsApplyScheduled"] = @YES;
    __weak SSTabBar *weakTabBar = tabBar;
    dispatch_async(dispatch_get_main_queue(), ^{
        SSTabBar *currentBar = weakTabBar;
        if (!currentBar) return;
        NSMutableDictionary *currentState =
            objc_getAssociatedObject(currentBar, &axs_hg999_tabBarStateKey);
        if (!currentState) return;
        currentState[@"itemsApplyScheduled"] = @NO;
        if (!axs_hg999_isRootTabBar(currentBar)) return;
        if ([currentState[@"updateDepth"] integerValue] > 0) {
            axs_hg999_scheduleTabBarItems(currentBar);
            return;
        }
        axs_hg999_applyTabBarItems(currentBar);
    });
}

// 精确使用同版已声明的 typed getter；只处理仍由红果持有的直接背景视图。
static void axs_hg999_addDirectBackgroundView(NSMutableArray<UIView *> *views,
                                               UIView *view,
                                               SSTabBar *tabBar) {
    if ([view isKindOfClass:UIView.class] && view.superview == tabBar) {
        [views addObject:view];
    }
}

static NSArray<UIView *> *axs_hg999_rootTabBarBackgroundViews(SSTabBar *tabBar) {
    NSMutableArray<UIView *> *views = [NSMutableArray array];
    axs_hg999_addDirectBackgroundView(views, tabBar.lightEffectView, tabBar);
    axs_hg999_addDirectBackgroundView(views, tabBar.darkEffectView, tabBar);
    axs_hg999_addDirectBackgroundView(views, tabBar.lineView, tabBar);

    UIImageView *backgroundImage = tabBar.backgroundImageView;
    if ([backgroundImage isKindOfClass:UIImageView.class] &&
        backgroundImage.superview == tabBar &&
        (backgroundImage.image || backgroundImage.layer.contents)) {
        [views addObject:backgroundImage];
    }
    return views;
}

static NSArray<UIView *> *axs_hg999_rootTabBarButtons(SSTabBar *tabBar) {
    UIView *contentView = tabBar.contentView;
    if (![contentView isKindOfClass:UIView.class] || contentView.superview != tabBar) {
        return @[];
    }

    // 用同版确切类名作运行时类型检查，保留 KVO/HMD 子类的 isKindOfClass 语义；
    // 仅修复实际归属于该 contentView 的直接按钮，不更改点击和层级。
    Class buttonClass = objc_getClass("SSTabBarTextButton");
    if (!buttonClass) {
        return @[];
    }

    NSMutableArray<UIView *> *buttons = [NSMutableArray array];
    for (UIView *view in contentView.subviews) {
        if ([view isKindOfClass:buttonClass] && view.superview == contentView) {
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
    NSMutableDictionary *state = axs_hg999_tabBarState(tabBar);
    if ([state[@"updateDepth"] integerValue] == 0) {
        // 原生布局前恢复按钮几何但保留 hidden，避免布局事务期间短暂露出被隐藏项。
        axs_hg999_restoreTabBarItemGeometry(tabBar);
    }
    axs_hg999_restoreRootTabBarBackgroundViews(tabBar);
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
    // 等原生contentView布局结束后提交，否则按钮将回到两侧的原四槽位；期间hidden保持不变。
    axs_hg999_scheduleTabBarItems(tabBar);
}

%hook SSTabBar

// 原生重建/复用前归还按钮状态，避免旧 hidden 遗留到新的 item。
- (void)setItems:(NSArray *)items {
    axs_hg999_beginNativeTabBarUpdate(self);
    %orig;
    axs_hg999_endNativeTabBarUpdate(self);
}

- (void)setItems:(NSArray *)items animated:(BOOL)animated {
    axs_hg999_beginNativeTabBarUpdate(self);
    %orig;
    axs_hg999_endNativeTabBarUpdate(self);
}

- (void)setupTabBarButtons {
    axs_hg999_beginNativeTabBarUpdate(self);
    %orig;
    axs_hg999_endNativeTabBarUpdate(self);
}

- (void)updateItem:(id)item index:(long long)index {
    axs_hg999_beginNativeTabBarUpdate(self);
    %orig;
    axs_hg999_endNativeTabBarUpdate(self);
}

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
