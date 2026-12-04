#import <objc/runtime.h>

#import "AxsHG999Private.h"
#import <math.h>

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

@interface AxsHG999MineBackgroundState : NSObject
@property (nonatomic, weak) UIView *background;
@property (nonatomic, weak) UIView *parent;
@property (nonatomic, assign) CGRect nativeFrame;
@property (nonatomic, assign) CGRect appliedFrame;
@end
@implementation AxsHG999MineBackgroundState
@end

static char axs_hg999_mineBackgroundKey;
static __weak SSMine737KMPViewController *axs_hg999_activeMineBackground;

static void axs_hg999_restoreMineBackground(SSMine737KMPViewController *controller) {
    if (!controller) return;
    AxsHG999MineBackgroundState *state = objc_getAssociatedObject(controller, &axs_hg999_mineBackgroundKey);
    UIView *background = state.background;
    objc_setAssociatedObject(controller, &axs_hg999_mineBackgroundKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (background && state.parent && background.superview == state.parent &&
        CGRectEqualToRect(background.frame, state.appliedFrame)) {
        [UIView performWithoutAnimation:^{ background.frame = state.nativeFrame; }];
    }
}

static void axs_hg999_updateMineBackground(SSTabBar *bar) {
    if (!axs_hg999_isRootTabBar(bar)) return;
    UIViewController *selected = axs_hg999_rootTabBarController().selectedViewController;
    Class mineClass = objc_lookUpClass("SSMine737KMPViewController");
    SSMine737KMPViewController *mine = mineClass && [selected isKindOfClass:mineClass] &&
        axs_hg999_shouldClearRootTabBar(bar) && bar.window && !bar.hidden && bar.alpha > 0.01
        ? (SSMine737KMPViewController *)selected : nil;
    if (axs_hg999_activeMineBackground != mine) {
        axs_hg999_restoreMineBackground(axs_hg999_activeMineBackground);
        axs_hg999_activeMineBackground = mine;
    }
    if (!mine) return;
    UIView *page = mine.viewIfLoaded;
    UIView *background = [mine respondsToSelector:@selector(bgView)] ? mine.bgView : nil;
    AxsHG999MineBackgroundState *state = objc_getAssociatedObject(mine, &axs_hg999_mineBackgroundKey);
    if (state && (state.background != background || state.parent != page)) {
        axs_hg999_restoreMineBackground(mine);
        state = nil;
    }
    if (!page || page.window != bar.window || background.superview != page || background.hidden ||
        !background.translatesAutoresizingMaskIntoConstraints || background.subviews.count ||
        !CGAffineTransformIsIdentity(background.transform)) {
        axs_hg999_restoreMineBackground(mine);
        return;
    }
    CGRect native = state && CGRectEqualToRect(background.frame, state.appliedFrame) ? state.nativeFrame : background.frame;
    CGRect barRect = [bar convertRect:bar.bounds toView:page];
    // Extend only the measured full-width backdrop ending at the top of the root bar.
    CGFloat bottom = MIN(CGRectGetMaxY(barRect), CGRectGetMaxY(page.bounds));
    if (fabs(CGRectGetMinX(native) - CGRectGetMinX(barRect)) > 0.5 ||
        fabs(CGRectGetWidth(native) - CGRectGetWidth(barRect)) > 0.5 ||
        fabs(CGRectGetMaxY(native) - CGRectGetMinY(barRect)) > 0.5 || bottom <= CGRectGetMaxY(native)) {
        axs_hg999_restoreMineBackground(mine);
        return;
    }
    CGRect target = native;
    target.size.height = bottom - CGRectGetMinY(native);
    if (!state) state = [AxsHG999MineBackgroundState new];
    state.background = background;
    state.parent = page;
    state.nativeFrame = native;
    state.appliedFrame = target;
    objc_setAssociatedObject(mine, &axs_hg999_mineBackgroundKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    if (!CGRectEqualToRect(background.frame, target)) [UIView performWithoutAnimation:^{ background.frame = target; }];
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
    axs_hg999_applyTabBarItems(tabBar);
    axs_hg999_updateMineBackground(tabBar);
}

%hook SSTabBar

// 原生重建/复用前归还按钮状态，避免旧 hidden 遗留到新的 item。
- (void)setItems:(NSArray *)items {
    axs_hg999_beginNativeTabBarUpdate(self);
    axs_hg999_prepareTabBarItemsForRebuild(self);
    %orig;
    axs_hg999_endNativeTabBarUpdate(self);
}

- (void)setItems:(NSArray *)items animated:(BOOL)animated {
    axs_hg999_beginNativeTabBarUpdate(self);
    axs_hg999_prepareTabBarItemsForRebuild(self);
    %orig;
    axs_hg999_endNativeTabBarUpdate(self);
}

- (void)setupTabBarButtons {
    axs_hg999_beginNativeTabBarUpdate(self);
    axs_hg999_prepareTabBarItemsForRebuild(self);
    %orig;
    axs_hg999_endNativeTabBarUpdate(self);
}

- (void)updateItem:(id)item index:(long long)index {
    axs_hg999_beginNativeTabBarUpdate(self);
    axs_hg999_prepareTabBarItemsForRebuild(self);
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

%hook SSMine737KMPViewController

- (void)viewDidLayoutSubviews {
    %orig;
    SSTabBarController *root = axs_hg999_rootTabBarController();
    if (root.selectedViewController == self) axs_hg999_updateMineBackground(root.customTabBar);
    else axs_hg999_restoreMineBackground(self);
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
