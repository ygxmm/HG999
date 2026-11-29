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

// 复制红果当前样式，只将底栏背景相关字段改为透明。
static SSTabBarAppearanceStyle *axs_hg999_transparentTabBarStyle(
    SSTabBarAppearanceStyle *nativeStyle) {
    if (!nativeStyle) {
        return nil;
    }

    Class styleClass = objc_getClass("SSTabBarAppearanceStyle");
    if (!styleClass) {
        return nil;
    }
    id allocated = ((id (*)(id, SEL))objc_msgSend)(styleClass, @selector(alloc));
    id styleObject = ((id (*)(id, SEL))objc_msgSend)(allocated, @selector(init));
    SSTabBarAppearanceStyle *style = styleObject;
    style.ratio = nativeStyle.ratio;
    style.darkMode = nativeStyle.darkMode;
    style.foregroundStyle = nativeStyle.foregroundStyle;
    style.backgroundColor = [UIColor clearColor];
    style.textColor = nativeStyle.textColor;
    style.selectedTextColor = nativeStyle.selectedTextColor;
    style.imageColor = nativeStyle.imageColor;
    style.selectedImageColor = nativeStyle.selectedImageColor;
    style.lightViewAlpha = 0.0;
    style.darkViewAlpha = 0.0;
    style.buttonAlpha = 1.0;
    return style;
}

// 判断目标是否为红果根控制器当前使用的 TabBar；背景透明不按页面类型设门槛。
static BOOL axs_hg999_shouldClearRootTabBar(SSTabBar *tabBar) {
    if (!tabBar ||
        ![[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] ||
        !axs_hg999_isTabBarBackgroundTransparent()) {
        return NO;
    }

    SSTabBarController *controller = axs_hg999_rootTabBarController();
    return controller && controller.customTabBar == tabBar;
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

static void axs_hg999_clearVisualEffectTree(UIView *view) {
    if (!view) {
        return;
    }

    NSString *className = NSStringFromClass(view.class);
    BOOL isEffectView = [view isKindOfClass:UIVisualEffectView.class];
    BOOL isEffectImplementation = [className hasPrefix:@"_UIVisualEffect"];
    if (!isEffectView && !isEffectImplementation) {
        return;
    }

    view.alpha = 0.0;
    view.hidden = YES;
    for (UIView *subview in view.subviews) {
        axs_hg999_clearVisualEffectTree(subview);
    }
}

static void axs_hg999_enforceRootTabBarTransparency(SSTabBar *tabBar) {
    if (!axs_hg999_shouldClearRootTabBar(tabBar)) {
        return;
    }

    tabBar.backgroundColor = [UIColor clearColor];
    for (NSString *key in @[@"lightEffectView", @"darkEffectView"]) {
        id value = axs_hg999_backgroundValueForKey(tabBar, key);
        if ([value isKindOfClass:UIView.class] && [value superview] == tabBar) {
            axs_hg999_clearVisualEffectTree((UIView *)value);
        }
    }

    id imageValue = axs_hg999_backgroundValueForKey(tabBar, @"backgroundImageView");
    if ([imageValue isKindOfClass:UIImageView.class] &&
        [imageValue superview] == tabBar) {
        UIImageView *backgroundImage = (UIImageView *)imageValue;
        if (backgroundImage.image || backgroundImage.layer.contents) {
            backgroundImage.alpha = 0.0;
            backgroundImage.hidden = YES;
        }
    }

    id lineValue = axs_hg999_backgroundValueForKey(tabBar, @"lineView");
    if ([lineValue isKindOfClass:UIView.class] && [lineValue superview] == tabBar) {
        UIView *lineView = (UIView *)lineValue;
        lineView.alpha = 0.0;
        lineView.hidden = YES;
    }

    // 红果的 appearanceStyle 某些状态会给 SSTabBarTextButton 传 alpha=0；恢复原生可见状态。
    id contentValue = axs_hg999_backgroundValueForKey(tabBar, @"contentView");
    if ([contentValue isKindOfClass:UIView.class] && [contentValue superview] == tabBar) {
        for (UIView *button in ((UIView *)contentValue).subviews) {
            if ([NSStringFromClass(button.class) containsString:@"SSTabBarTextButton"] &&
                button.alpha <= 0.01) {
                button.alpha = 1.0;
            }
        }
    }
}

%hook SSTabBar

- (void)applyTabBarAppearanceStyle:(SSTabBarAppearanceStyle *)style
                  refreshForeground:(BOOL)refreshForeground
                      refreshImages:(BOOL)refreshImages {
    SSTabBarAppearanceStyle *transparentStyle =
        axs_hg999_shouldClearRootTabBar(self)
            ? axs_hg999_transparentTabBarStyle(style) : nil;
    if (transparentStyle) {
        %orig(transparentStyle, refreshForeground, refreshImages);
    } else {
        %orig;
    }
    axs_hg999_enforceRootTabBarTransparency(self);
}

- (void)layoutSubviews {
    %orig;
    axs_hg999_enforceRootTabBarTransparency(self);
}

%end

%hook SSTabBarController

- (void)settleBottomTabBarAppearanceWithTabModel:(id)tabModel
                              useVideoFeedStyle:(BOOL)useVideoFeedStyle
                            sourceViewController:(id)sourceViewController {
    %orig;
    SSTabBarController *rootController = axs_hg999_rootTabBarController();
    if (rootController != self ||
        ![[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] ||
        !axs_hg999_isTabBarBackgroundTransparent() || !self.customTabBar) {
        return;
    }

    SSTabBarAppearanceStyle *transparentStyle =
        axs_hg999_transparentTabBarStyle(self.customTabBar.appearanceStyle);
    if (transparentStyle) {
        [self.customTabBar applyTabBarAppearanceStyle:transparentStyle
                                    refreshForeground:NO
                                        refreshImages:NO];
    }
    axs_hg999_enforceRootTabBarTransparency(self.customTabBar);
}

%end
