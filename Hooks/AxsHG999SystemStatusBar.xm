#import "AxsHG999Private.h"

static NSHashTable<UIViewController *> *axs_hg999_statusBarContainers;

static BOOL axs_hg999_shouldHideSystemStatusBar(UIViewController *controller) {
    // 在 UIKit 的实际查询入口登记，不依赖业务子类是否调用 super 的显示回调。
    // 这里只登记弱引用，不在 getter 内触发布局或再次请求状态栏更新。
    if (NSThread.isMainThread) {
        if (!axs_hg999_statusBarContainers) {
            axs_hg999_statusBarContainers = [NSHashTable weakObjectsHashTable];
        }
        [axs_hg999_statusBarContainers addObject:controller];
    }
    return axs_hg999_systemStatusBarShouldHide(
        [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled],
        axs_hg999_isSystemStatusBarHidden());
}

// 只请求 UIKit 重读当前规则，不写窗口、safeArea、状态栏视图或页面缓存。
void axs_hg999_refreshSystemStatusBar(void) {
    void (^refresh)(void) = ^{
        for (UIViewController *controller in axs_hg999_statusBarContainers.allObjects) {
            if (controller.viewIfLoaded.window) {
                [controller setNeedsStatusBarAppearanceUpdate];
            }
        }
    };
    if (NSThread.isMainThread) refresh();
    else dispatch_async(dispatch_get_main_queue(), refresh);
}

// SSRootViewController 继承此原生导航。开启时由导航自己隐藏；
// 关闭时重新查询 %orig，而不是强制显示或恢复过期的页面状态。
%group AxsHG999StatusBarMainNavigation
%hook FQReaderSaaSBaseNavigationController

- (BOOL)prefersStatusBarHidden {
    if (axs_hg999_shouldHideSystemStatusBar(self)) return YES;
    return %orig;
}

- (UIViewController *)childViewControllerForStatusBarHidden {
    if (axs_hg999_shouldHideSystemStatusBar(self)) return nil;
    return %orig;
}

%end
%end

// 视频原生模态导航是独立的 UINavigationController 子类，不经过上面实现。
%group AxsHG999StatusBarModalNavigation
%hook FQVModalNavigationController

- (BOOL)prefersStatusBarHidden {
    if (axs_hg999_shouldHideSystemStatusBar(self)) return YES;
    return %orig;
}

- (UIViewController *)childViewControllerForStatusBarHidden {
    if (axs_hg999_shouldHideSystemStatusBar(self)) return nil;
    return %orig;
}

%end
%end

%ctor {
    @autoreleasepool {
        // Info.plist 缺省即由控制器管理；旧式全局模式不强行接管。
        id based = [NSBundle.mainBundle objectForInfoDictionaryKey:@"UIViewControllerBasedStatusBarAppearance"];
        BOOL controllerBased = !based || ([based respondsToSelector:@selector(boolValue)] && [based boolValue]);
        if ([NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.phoenix.video"] && controllerBased) {
            Class mainNavigation = objc_lookUpClass("FQReaderSaaSBaseNavigationController");
            Class modalNavigation = objc_lookUpClass("FQVModalNavigationController");
            if (mainNavigation && class_getSuperclass(mainNavigation) == UINavigationController.class &&
                class_getInstanceMethod(mainNavigation, @selector(childViewControllerForStatusBarHidden))) {
                %init(AxsHG999StatusBarMainNavigation);
            }
            if (modalNavigation && class_getSuperclass(modalNavigation) == UINavigationController.class &&
                class_getInstanceMethod(modalNavigation, @selector(childViewControllerForStatusBarHidden))) {
                %init(AxsHG999StatusBarModalNavigation);
            }
        }
    }
}
