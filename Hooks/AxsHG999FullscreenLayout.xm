#import <objc/runtime.h>
#import <QuartzCore/QuartzCore.h>

#import "AxsHG999Private.h"
#import "AxsHG999FeedPagePolicy.h"

static char axs_hg999_nativeViewportHeightsKey;
static char axs_hg999_nativeViewportAppliedHeightsKey;
static char axs_hg999_nativeViewportGapKey;
static char axs_hg999_playerControlGeometryKey;
static char axs_hg999_reconcilingPlayerControlsKey;
static char axs_hg999_recyclingPlayerCellKey;
static char axs_hg999_playerRenderBindingKey;
static char axs_hg999_playerRenderGuardKey;
static char axs_hg999_shortVideoAdAppliedStateKey;

static BOOL axs_hg999_reloadShortVideoAdSectionsInList(UIViewController *listController);
static void axs_hg999_refreshShortVideoAdSectionsIfNeeded(UIViewController *listController);
static UIViewController *axs_hg999_visibleShortVideoListForAdRefresh(
    SSTabBarController *root);
static void axs_hg999_refreshVisiblePlayerRenderCells(UIViewController *listController);

// 压入分集播放页后，根标签仍指向首页；外层导航栈才决定当前页面归属。
static UIViewController *axs_hg999_rootNavigationHost(SSTabBarController *root) {
    UINavigationController *navigation = root.navigationController;
    return [navigation.viewControllers containsObject:root] ? navigation.topViewController : root;
}

static UIViewController *axs_hg999_selectedTabTopController(SSTabBarController *root) {
    UIViewController *selected = root.selectedViewController;
    if ([selected isKindOfClass:[UINavigationController class]]) {
        return ((UINavigationController *)selected).topViewController;
    }
    UINavigationController *navigation = selected.navigationController;
    return navigation && [navigation.viewControllers containsObject:selected]
        ? navigation.topViewController : selected;
}

static UIViewController *axs_hg999_activeEpisodeListController(void) {
    SSTabBarController *root = axs_hg999_rootTabBarController();
    UIViewController *top = axs_hg999_rootNavigationHost(root);
    Class listClass = objc_getClass("FQVShortVideoListViewController");
    if (!listClass || ![top isKindOfClass:listClass] || !top.viewIfLoaded.window) {
        return nil;
    }
    CGSize size = top.view.bounds.size;
    return size.width > 0.0 && size.height > size.width ? top : nil;
}

// 只认底栏实际选中的页面；isBottomFeedTab 在其他底栏页也可能为真。
static UIViewController *axs_hg999_homePortraitFeedController(void) {
    SSTabBarController *tabController = axs_hg999_rootTabBarController();
    UIViewController *host = axs_hg999_rootNavigationHost(tabController);
    if (host != tabController && ![host isKindOfClass:[AxsHG999SettingsViewController class]]) {
        return nil;
    }
    UIViewController *selected = axs_hg999_selectedTabTopController(tabController);
    Class feedClass = objc_getClass("SSVideoSeriesFeedViewController");
    UINavigationController *navigation = selected.navigationController;
    // 只有 HG999 设置覆盖的原首页导航栈允许从栈底刷新，其他详情页不回找缓存首页。
    if ([selected isKindOfClass:[AxsHG999SettingsViewController class]]) {
        selected = navigation.viewControllers.firstObject;
    }
    if (!feedClass || ![selected isKindOfClass:feedClass] || !selected.isViewLoaded) {
        return nil;
    }
    CGSize size = selected.view.bounds.size;
    return size.height > size.width ? selected : nil;
}
// 关态恢复只找根标签直接持有的首页，避免从其他页面的容器树猜测。
static UIViewController *axs_hg999_retainedHomeFeedController(SSTabBarController *root) {
    UIViewController *match = nil;
    Class type = objc_lookUpClass("SSVideoSeriesFeedViewController");
    for (UIViewController *tab in root.viewControllers) {
        UIViewController *page = [tab isKindOfClass:[UINavigationController class]]
            ? ((UINavigationController *)tab).viewControllers.firstObject : tab;
        if (type && [page isKindOfClass:type]) {
            if (match) return nil;
            match = page;
        }
    }
    return match;
}

static UIViewController *axs_hg999_findActiveHomeFeedListController(
    UIViewController *feedController) {
    if (![feedController isKindOfClass:objc_lookUpClass("SSVideoSeriesFeedViewController")] ||
        !feedController.isViewLoaded || ![feedController respondsToSelector:@selector(containerView)]) {
        return nil;
    }
    SSVideoSeriesFeedViewController *feed = (SSVideoSeriesFeedViewController *)feedController;
    FQRJXCategoryListContainerView *container = feed.containerView;
    if (![container isKindOfClass:objc_lookUpClass("FQRJXCategoryListContainerView")] ||
        ![container isDescendantOfView:feed.viewIfLoaded] ||
        ![container respondsToSelector:@selector(currentSelectedListViewController)]) {
        return nil;
    }
    UIViewController *selected = [container currentSelectedListViewController];
    Class type = objc_lookUpClass("FQVShortVideoListViewController");
    if (![selected isKindOfClass:[UIViewController class]]) return nil;
    if (type && [selected isKindOfClass:type]) return selected;
    UIView *selectedView = selected.viewIfLoaded;
    if (!type || !selectedView) return nil;
    // 推荐容器由实际选中分类持有；用同版原生 getter 直达其列表。
    if ([selected isKindOfClass:objc_lookUpClass("SSVideoFeedContainerViewController")]) {
        SSVideoFeedContainerViewController *host = (SSVideoFeedContainerViewController *)selected;
        UIViewController *list = [host respondsToSelector:@selector(listViewController)]
            ? host.listViewController : nil;
        return [list isKindOfClass:type] && list.parentViewController == host &&
            [list.viewIfLoaded isDescendantOfView:selectedView] ? list : nil;
    }
    // 其他分类维持唯一、已加载子列表的检查。
    UIViewController *match = nil;
    for (UIViewController *child in selected.childViewControllers) {
        if ([child isKindOfClass:type] && [child.viewIfLoaded isDescendantOfView:selectedView]) {
            if (match) return nil;
            match = child;
        }
    }
    return match;
}

static BOOL axs_hg999_isHomeFeedListController(UIViewController *listController,
                                                UIViewController *feedController) {
    UIViewController *parent = listController;
    while (parent && parent != feedController) {
        parent = parent.parentViewController;
    }
    return parent == feedController;
}

static FQVShortVideoListPlayer *axs_hg999_listPlayerForController(UIViewController *controller) {
    if (![controller isKindOfClass:objc_lookUpClass("FQVShortVideoListViewController")] ||
        ![controller respondsToSelector:@selector(listPlayer)]) {
        return nil;
    }
    FQVShortVideoListPlayer *player = ((FQVShortVideoListViewController *)controller).listPlayer;
    return [player isKindOfClass:objc_lookUpClass("FQVShortVideoListPlayer")] &&
        [player respondsToSelector:@selector(viewController)] && player.viewController == controller ? player : nil;
}

// 首页显隐复用同一归属判定，不把该功能绑定到全屏或底栏设置。
BOOL axs_hg999_homeElementContextIsSelected(id context) {
    if (![NSThread isMainThread] || !context) return NO;
    UIViewController *list = axs_hg999_findActiveHomeFeedListController(
        axs_hg999_homePortraitFeedController());
    return list && context == axs_hg999_listPlayerForController(list);
}

// 只认该列表实际持有且仍作为 uiContext 的原生组件，不改其 portrait/landscape 缓存。
static FQVShortVideoListVCUIComponent *axs_hg999_uiComponentForList(UIViewController *controller) {
    FQVShortVideoListPlayer *player = axs_hg999_listPlayerForController(controller);
    if (![player respondsToSelector:@selector(uiComponent)] ||
        ![player respondsToSelector:@selector(uiContext)]) return nil;
    FQVShortVideoListVCUIComponent *component = player.uiComponent;
    return [component isKindOfClass:objc_lookUpClass("FQVShortVideoListVCUIComponent")] &&
        [component respondsToSelector:@selector(listVCContext)] && component.listVCContext == player &&
        player.uiContext == component && [component respondsToSelector:@selector(viewController)] &&
        component.viewController == controller ? component : nil;
}

// 使用该 listPlayer 原生持有的集合，不从视图树挑一个名字相似的 IGList 数据源。
static UICollectionView *axs_hg999_videoCollectionForList(UIViewController *controller) {
    UIView *listView = controller.viewIfLoaded;
    if (!listView) return nil;
    FQVShortVideoListPlayer *player = axs_hg999_listPlayerForController(controller);
    UICollectionView *collection =
        [player respondsToSelector:@selector(collectionView)] ? player.collectionView : nil;
    return [collection isKindOfClass:objc_lookUpClass("FQVCollectionView")] &&
        [collection isDescendantOfView:listView] &&
        [(id)collection.dataSource isKindOfClass:objc_lookUpClass("IGListAdapter")] ? collection : nil;
}

static BOOL axs_hg999_videoSizeIsPortrait(double width, double height) {
    return isfinite(width) && isfinite(height) && width > 0.0 && height > width;
}

static BOOL axs_hg999_videoModelSize(id dataModel, double *width, double *height) {
    if (!width || !height || ![dataModel isKindOfClass:objc_lookUpClass("FQVShortVideoDataModel")]) {
        return NO;
    }
    FQVShortVideoDataModel *model = dataModel;
    FQVPlayerVideoInfo *info = [model respondsToSelector:@selector(videoInfo)] ? model.videoInfo : nil;
    double w = 0.0, h = 0.0;
    if ([info isKindOfClass:objc_lookUpClass("FQVPlayerVideoInfo")] &&
        [info respondsToSelector:@selector(videoWidth)] && [info respondsToSelector:@selector(videoHeight)]) {
        w = info.videoWidth;
        h = info.videoHeight;
    }
    if (!isfinite(w) || !isfinite(h) || w <= 0.0 || h <= 0.0) {
        FQVShortVideoModel *source = [model respondsToSelector:@selector(shortVideoModel)] ? model.shortVideoModel : nil;
        if (![source isKindOfClass:objc_lookUpClass("FQVShortVideoModel")] ||
            ![source respondsToSelector:@selector(videoWidth)] || ![source respondsToSelector:@selector(videoHeight)]) {
            return NO;
        }
        w = source.videoWidth;
        h = source.videoHeight;
    }
    if (!isfinite(w) || !isfinite(h) || w <= 0.0 || h <= 0.0) return NO;
    *width = w;
    *height = h;
    return YES;
}

// 仅依据红果短视频数据模型中的实际宽高判方向；未知尺寸按原生尺寸处理。
static BOOL axs_hg999_videoModelIsPortrait(id dataModel) {
    double width = 0.0;
    double height = 0.0;
    return axs_hg999_videoModelSize(dataModel, &width, &height) &&
           axs_hg999_videoSizeIsPortrait(width, height);
}

// 从播放器 cell 的外层数据模型读取方向；模型尺寸缺失时再读播放器引擎。
static BOOL axs_hg999_videoPlayerCellIsPortrait(UIView *cellView) {
    Class outerCellClass = objc_getClass("FQVShortVideoCell");
    UIView *view = cellView;
    for (NSUInteger depth = 0; view && depth < 10; depth++, view = view.superview) {
        if (outerCellClass && [view isKindOfClass:outerCellClass] &&
            [view respondsToSelector:@selector(model)]) {
            FQVShortVideoDataModel *model = ((FQVShortVideoCell *)view).model;
            double width = 0.0;
            double height = 0.0;
            if (axs_hg999_videoModelSize(model, &width, &height)) {
                return axs_hg999_videoSizeIsPortrait(width, height);
            }
            break;
        }
    }

    FQVShortVideoPlayerCellView *cell = (FQVShortVideoPlayerCellView *)cellView;
    FQVPlayer *player = [cell respondsToSelector:@selector(vPlayer)] ? cell.vPlayer : nil;
    TTVideoEngine *engine = [player respondsToSelector:@selector(videoEngine)] ? [player videoEngine] : nil;
    if ([engine isKindOfClass:objc_lookUpClass("TTVideoEngine")] &&
        [engine respondsToSelector:@selector(getVideoWidth)] && [engine respondsToSelector:@selector(getVideoHeight)]) {
        return axs_hg999_videoSizeIsPortrait([engine getVideoWidth], [engine getVideoHeight]);
    }
    return NO;
}

static NSString *axs_hg999_viewportHeightKey(CGSize size) {
    return [NSString stringWithFormat:@"%.1f-%.1f", size.width, size.height];
}

// 按方向保存原生列表高度，用于关闭开关时精确恢复。
static NSMutableDictionary *axs_hg999_viewportHeightMap(UIViewController *listController) {
    NSMutableDictionary *map = objc_getAssociatedObject(
        listController, &axs_hg999_nativeViewportHeightsKey);
    if (!map) {
        map = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(listController, &axs_hg999_nativeViewportHeightsKey,
                                 map, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return map;
}

static NSMutableDictionary *axs_hg999_viewportAppliedHeightMap(
    UIViewController *listController) {
    NSMutableDictionary *map = objc_getAssociatedObject(
        listController, &axs_hg999_nativeViewportAppliedHeightsKey);
    if (!map) {
        map = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(listController, &axs_hg999_nativeViewportAppliedHeightsKey,
                                 map, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return map;
}

static CGFloat axs_hg999_savedNativeViewportHeight(UIViewController *listController) {
    if (!listController.isViewLoaded) {
        return 0.0;
    }
    NSDictionary *map = objc_getAssociatedObject(listController, &axs_hg999_nativeViewportHeightsKey);
    return [map[axs_hg999_viewportHeightKey(listController.view.bounds.size)] doubleValue];
}

// 取得原生视频内容与底栏之间的保留间距，并跨尺寸方向复用。
static CGFloat axs_hg999_nativeViewportGap(UIViewController *listController,
                                           UICollectionView *collectionView,
                                           SSTabBarController *tabController,
                                           CGFloat originalHeight) {
    NSNumber *savedGap = objc_getAssociatedObject(listController,
                                                  &axs_hg999_nativeViewportGapKey);
    if (savedGap) {
        return savedGap.doubleValue;
    }

    CGFloat gap = 6.0;
    SSTabBar *tabBar = tabController.customTabBar;
    if (tabBar && collectionView.superview &&
        fabs(originalHeight - collectionView.frame.size.height) < 0.5) {
        CGRect tabBarFrame = [tabBar convertRect:tabBar.bounds
                                           toView:collectionView.superview];
        CGFloat observedGap = CGRectGetMinY(tabBarFrame) -
                              CGRectGetMaxY(collectionView.frame);
        if (observedGap > 0.0 && observedGap < 24.0) {
            gap = observedGap;
        }
    }

    objc_setAssociatedObject(listController, &axs_hg999_nativeViewportGapKey,
                             @(gap), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return gap;
}

// 尺寸变更只同步保住同一播放模型；adapter 更新、手势和身份变化交还原生刷新决定落点。
static void axs_hg999_reanchorViewportModel(UIViewController *controller,
                                             UICollectionView *collection,
                                             IGListAdapter *adapter,
                                             FQVShortVideoDataModel *model) {
    FQVShortVideoListPlayer *player = axs_hg999_listPlayerForController(controller);
    UIViewController *feedController = axs_hg999_homePortraitFeedController();
    if (!model || player.currentVideoDataModel != model ||
        axs_hg999_findActiveHomeFeedListController(feedController) != controller ||
        axs_hg999_videoCollectionForList(controller) != collection ||
        ![adapter isKindOfClass:objc_lookUpClass("IGListAdapter")] ||
        collection.dataSource != adapter || adapter.collectionView != collection ||
        adapter.viewController != controller ||
        ![adapter respondsToSelector:@selector(isInUpdateBlock)] || adapter.isInUpdateBlock ||
        collection.isTracking || collection.isDragging || collection.isDecelerating ||
        ![adapter respondsToSelector:@selector(sectionForObject:)] ||
        ![adapter respondsToSelector:@selector(objectAtSection:)]) return;
    long long section = [adapter sectionForObject:model];
    if (section < 0 || section >= [collection numberOfSections] ||
        [adapter objectAtSection:section] != model ||
        [collection numberOfItemsInSection:section] != 1) return;
    NSIndexPath *path = [NSIndexPath indexPathForItem:0 inSection:section];
    [collection scrollToItemAtIndexPath:path
                     atScrollPosition:UICollectionViewScrollPositionTop animated:NO];
}

// 把视频分页视口扩到整屏，同时记录原生高度供关闭时还原。
static void axs_hg999_updateVideoListViewport(UIViewController *listController) {
    SSTabBarController *tabController = axs_hg999_rootTabBarController();
    if (!tabController || !listController.isViewLoaded ||
        ![listController.view respondsToSelector:@selector(bounds)]) {
        return;
    }

    UIViewController *activeFeedController = axs_hg999_homePortraitFeedController();
    UIViewController *feedController = activeFeedController ?:
        axs_hg999_retainedHomeFeedController(tabController);
    if (!feedController ||
        !axs_hg999_isHomeFeedListController(listController, feedController)) {
        return;
    }

    UICollectionView *collectionView =
        axs_hg999_videoCollectionForList(listController);
    if (!collectionView || !collectionView.superview) {
        return;
    }

    CGRect frame = collectionView.frame;
    CGSize boundsSize = listController.view.bounds.size;
    if (!axs_hg999_videoSizeIsPortrait(boundsSize.width, boundsSize.height)) {
        return;
    }
    BOOL isActiveList = activeFeedController == feedController &&
        axs_hg999_findActiveHomeFeedListController(feedController) == listController;
    FQVShortVideoListVCUIComponent *ui = axs_hg999_uiComponentForList(listController);
    CGSize nativeSize = [ui respondsToSelector:@selector(portraitVideoSize)]
        ? ui.portraitVideoSize : CGSizeZero;
    BOOL fullscreenRequested =
        [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] &&
        axs_hg999_isVideoFullscreenEnabled();
    NSString *key = axs_hg999_viewportHeightKey(boundsSize);
    NSMutableDictionary *heightMap = nil;
    NSMutableDictionary *appliedHeightMap = nil;
    if (isActiveList) {
        heightMap = axs_hg999_viewportHeightMap(listController);
        appliedHeightMap = axs_hg999_viewportAppliedHeightMap(listController);
    } else {
        // 关开关时跨标签仅处理有快照且仍由插件写入的已加载列表；不创建缓存或新尺寸。
        heightMap = objc_getAssociatedObject(listController,
                                             &axs_hg999_nativeViewportHeightsKey);
        appliedHeightMap = objc_getAssociatedObject(
            listController, &axs_hg999_nativeViewportAppliedHeightsKey);
        CGFloat saved = [heightMap[key] doubleValue];
        NSNumber *ownedHeight = appliedHeightMap[key];
        if (fullscreenRequested || saved <= 0.0 || !ownedHeight ||
            !isfinite(frame.size.height) ||
            fabs(frame.size.height - ownedHeight.doubleValue) > 0.5) {
            return;
        }
    }
    CGFloat originalHeight = [heightMap[key] doubleValue];
    NSNumber *lastAppliedHeight = appliedHeightMap[key];
    if (lastAppliedHeight && isfinite(frame.size.height) && frame.size.height > 0.0 &&
        frame.size.height <= boundsSize.height + 0.5 &&
        fabs(frame.size.height - lastAppliedHeight.doubleValue) > 0.5) {
        // 原生布局后来写了不同高度：更新快照，并放弃旧的插件所有权标记。
        originalHeight = frame.size.height;
        heightMap[key] = @(originalHeight);
        [appliedHeightMap removeObjectForKey:key];
        if (!isActiveList) {
            return;
        }
    }
    if (originalHeight <= 0.0) {
        if (!isActiveList || frame.size.height <= 0.0) {
            return;
        }
        if (isfinite(nativeSize.width) && isfinite(nativeSize.height) &&
            fabs(nativeSize.width - boundsSize.width) <= 0.5 && nativeSize.height > 0.0 &&
            nativeSize.height <= boundsSize.height + 0.5) {
            // native section 取 collectionContext.containerSize；uiContext 仍保有原生页高。
            originalHeight = nativeSize.height;
        } else if (frame.size.height < boundsSize.height - 1.0) {
            originalHeight = frame.size.height;
            axs_hg999_nativeViewportGap(listController, collectionView,
                                         tabController, originalHeight);
        } else {
            CGFloat gap = axs_hg999_nativeViewportGap(listController, collectionView,
                                                      tabController, frame.size.height);
            SSTabBar *tabBar = tabController.customTabBar;
            CGRect tabBarFrame = tabBar
                ? [tabBar convertRect:tabBar.bounds toView:collectionView.superview]
                : CGRectZero;
            originalHeight = tabBar
                ? MIN(boundsSize.height, MAX(0.0,
                    CGRectGetMinY(tabBarFrame) - frame.origin.y - gap))
                : frame.size.height;
            if (originalHeight <= 0.0) {
                originalHeight = frame.size.height;
            }
        }
        heightMap[key] = @(originalHeight);
    }
    BOOL enabled = isActiveList && fullscreenRequested && ui;
    CGFloat targetHeight = axs_hg999_feedPageHeight(enabled, isActiveList,
        nativeSize.width, nativeSize.height, boundsSize.width, boundsSize.height);
    if (!enabled || !isfinite(targetHeight) || targetHeight <= 0.0) {
        targetHeight = originalHeight;
    }
    if (fabs(frame.size.height - targetHeight) <= 0.5) {
        if (enabled && targetHeight > originalHeight + 0.5) {
            appliedHeightMap[key] = @(targetHeight);
        } else {
            [appliedHeightMap removeObjectForKey:key];
        }
        return;
    }

    FQVShortVideoDataModel *modelAtResize = isActiveList
        ? axs_hg999_listPlayerForController(listController).currentVideoDataModel : nil;
    IGListAdapter *adapterAtResize = (IGListAdapter *)collectionView.dataSource;
    frame.size.height = targetHeight;
    collectionView.frame = frame;
    if (enabled) {
        appliedHeightMap[key] = @(targetHeight);
    } else {
        [appliedHeightMap removeObjectForKey:key];
    }
    [collectionView.collectionViewLayout invalidateLayout];
    [collectionView setNeedsLayout];
    [collectionView layoutIfNeeded];

    axs_hg999_reanchorViewportModel(listController, collectionView, adapterAtResize, modelAtResize);
}

// 在原生布局完成后更新首页视频集合的可视高度。
%hook FQVShortVideoListViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    // 从设置返回或切换首页分类后，按实际选中列表刷新；不依赖全屏功能。
    axs_hg999_refreshHomeElementVisibility();
    UIViewController *listController = (UIViewController *)self;
    SSTabBarController *root = axs_hg999_rootTabBarController();
    if (root && axs_hg999_visibleShortVideoListForAdRefresh(root) == listController) {
        axs_hg999_refreshShortVideoAdSectionsIfNeeded(listController);
    }
    UIViewController *activeListController = axs_hg999_findActiveHomeFeedListController(
        axs_hg999_homePortraitFeedController());
    if (activeListController == listController) {
        axs_hg999_refreshVideoFeedLayout();
    } else if (axs_hg999_activeEpisodeListController() == listController) {
        // 也在功能关闭时协调：这会撤销旧 surface-only frame，而不会碰选集控件。
        axs_hg999_refreshVisiblePlayerRenderCells(listController);
    }
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    axs_hg999_refreshHomeElementVisibility();
    // 导航栈已离开此列表后，收回其可见 cell 的插件几何；旧 owner 不再保留快照。
    axs_hg999_refreshVisiblePlayerRenderCells((UIViewController *)self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    axs_hg999_updateVideoListViewport((UIViewController *)self);
}

%end

typedef struct {
    CGRect playerCache;
    CGRect containerCache;
    CGRect containerFrame;
    CGRect renderFrame;
    CGRect mediaContainerFrame;
    CGRect playerViewFrame;
} AxsHG999PlayerRects;

typedef enum AxsHG999PlayerRenderAction {
    AxsHG999PlayerRenderActionIgnore = 0,
    AxsHG999PlayerRenderActionRestore = 1,
    AxsHG999PlayerRenderActionApply = 2,
} AxsHG999PlayerRenderAction;

static AxsHG999PlayerRenderAction axs_hg999_playerRenderAction(BOOL active, BOOL bound,
                                                               BOOL applying, BOOL recycling) {
    if (applying || recycling) {
        return AxsHG999PlayerRenderActionIgnore;
    }
    return active && bound ? AxsHG999PlayerRenderActionApply : AxsHG999PlayerRenderActionRestore;
}

@interface AxsHG999EpisodeCorner : NSObject
@property (nonatomic, weak) UIImageView *view;
@property (nonatomic, weak) UIView *parent;
@property (nonatomic, assign) CGFloat nativeAlpha;
@end

@implementation AxsHG999EpisodeCorner
@end

@interface AxsHG999BottomGradientFade : NSObject
@property (nonatomic, weak) CAGradientLayer *layer;
@property (nonatomic, weak) CAGradientLayer *fadeMask;
@end

@implementation AxsHG999BottomGradientFade
@end

// 弱归属与可选几何快照分开：未挂载 surface 或尺寸已齐时也要接收播放器回调。
@interface AxsHG999PlayerRenderGeometry : NSObject
@property (nonatomic, weak) UIView *containerView;
@property (nonatomic, weak) UIView *containerSuperview;
@property (nonatomic, weak) UIView *renderView;
@property (nonatomic, weak) UIView *renderSuperview;
@property (nonatomic, assign) BOOL surfaceOnly;
@property (nonatomic, assign) AxsHG999PlayerRects baseline;
@property (nonatomic, assign) AxsHG999PlayerRects applied;
@property (nonatomic, strong) AxsHG999EpisodeCorner *leftCorner;
@property (nonatomic, strong) AxsHG999EpisodeCorner *rightCorner;
@end

@implementation AxsHG999PlayerRenderGeometry
@end

@interface AxsHG999PlayerRenderBinding : NSObject
@property (nonatomic, weak) UIView *owner;
@property (nonatomic, weak) UIView *player;
@property (nonatomic, weak) UIView *mediaContainer;
@property (nonatomic, weak) UIView *mediaSuperview;
@property (nonatomic, strong) AxsHG999PlayerRenderGeometry *geometry;
@property (nonatomic, strong) AxsHG999BottomGradientFade *bottomGradientFade;
@property (nonatomic, assign) BOOL applying;
@property (nonatomic, assign) BOOL recycling;
@end

@implementation AxsHG999PlayerRenderBinding
@end

static CGRect axs_hg999_originalPlayerRect(CGRect native,
                                           CGRect applied,
                                           CGRect current) {
    return CGRectEqualToRect(current, applied) ? native : current;
}

static BOOL axs_hg999_playerCacheSelectorsAvailable(id player) {
    return player && [player respondsToSelector:@selector(playerViewFrame)] &&
        [player respondsToSelector:@selector(setPlayerViewFrame:)] &&
        [player respondsToSelector:@selector(containerViewFrame)] &&
        [player respondsToSelector:@selector(setContainerViewFrame:)];
}

static BOOL axs_hg999_playerRenderSelectorsAvailable(id player) {
    return axs_hg999_playerCacheSelectorsAvailable(player) &&
        [player respondsToSelector:@selector(playerViewContainerView)] &&
        [player respondsToSelector:@selector(playerView)] &&
        [player respondsToSelector:@selector(updatePlayerLayout)];
}

static BOOL axs_hg999_readPlayerRects(FQVPlayer *player,
                                      UIView *mediaContainer,
                                      UIView *containerView,
                                      UIView *renderView,
                                      AxsHG999PlayerRects *rects) {
    if (!rects || !axs_hg999_playerCacheSelectorsAvailable(player) ||
        !mediaContainer || !containerView || !renderView) {
        return NO;
    }
    rects->playerCache = player.playerViewFrame;
    rects->containerCache = player.containerViewFrame;
    rects->containerFrame = containerView.frame;
    rects->renderFrame = renderView.frame;
    rects->mediaContainerFrame = mediaContainer.frame;
    rects->playerViewFrame = ((UIView *)player).frame;
    return YES;
}

static void axs_hg999_writePlayerCaches(FQVPlayer *player, AxsHG999PlayerRects rects) {
    if (!axs_hg999_playerCacheSelectorsAvailable(player)) {
        return;
    }
    CGRect currentPlayerCache = player.playerViewFrame;
    CGRect currentContainerCache = player.containerViewFrame;
    if (!CGRectEqualToRect(currentPlayerCache, rects.playerCache)) {
        player.playerViewFrame = rects.playerCache;
    }
    if (!CGRectEqualToRect(currentContainerCache, rects.containerCache)) {
        player.containerViewFrame = rects.containerCache;
    }
}

static CGRect axs_hg999_fullscreenRenderRect(CGRect cellBounds) {
    return CGRectMake(0.0, 0.0, cellBounds.size.width, cellBounds.size.height);
}

static FQVPlayer *axs_hg999_cellPlayer(UIView *view) {
    FQVShortVideoPlayerCellView *cell = (FQVShortVideoPlayerCellView *)view;
    FQVPlayer *player = [cell respondsToSelector:@selector(vPlayer)] ? cell.vPlayer : nil;
    return [player isKindOfClass:objc_lookUpClass("FQVPlayer")] ? player : nil;
}

static UIView *axs_hg999_cellMediaContainer(UIView *view) {
    FQVShortVideoPlayerCellView *cell = (FQVShortVideoPlayerCellView *)view;
    return [cell respondsToSelector:@selector(playerSuperView)] ? cell.playerSuperView : nil;
}

static FQVShortVideoVPlayerControlView *axs_hg999_cellControls(UIView *view) {
    FQVShortVideoPlayerCellView *cell = (FQVShortVideoPlayerCellView *)view;
    return [cell respondsToSelector:@selector(vPlayerControlView)] ? cell.vPlayerControlView : nil;
}

static UIView *axs_hg999_playerSurface(UIView *view) {
    FQVPlayer *player = (FQVPlayer *)view;
    return [player respondsToSelector:@selector(playerView)] ? player.playerView : nil;
}

static UIView *axs_hg999_playerContainer(UIView *view) {
    FQVPlayer *player = (FQVPlayer *)view;
    return [player respondsToSelector:@selector(playerViewContainerView)] ? player.playerViewContainerView : nil;
}

static BOOL axs_hg999_playerBelongsToCell(UIView *cellView, UIView *mediaContainer,
                                         UIView *playerView) {
    return cellView && mediaContainer.superview && playerView &&
        playerView.superview == mediaContainer && [mediaContainer isDescendantOfView:cellView];
}

static AxsHG999PlayerRenderBinding *axs_hg999_playerRenderBinding(UIView *view) {
    return view ? objc_getAssociatedObject(view, &axs_hg999_playerRenderBindingKey) : nil;
}

static AxsHG999PlayerRenderBinding *axs_hg999_playerRenderGuard(UIView *view) {
    return view ? objc_getAssociatedObject(view, &axs_hg999_playerRenderGuardKey) : nil;
}

static BOOL axs_hg999_playerRenderBindingMatches(AxsHG999PlayerRenderBinding *binding) {
    UIView *owner = binding.owner;
    UIView *playerView = binding.player;
    UIView *mediaContainer = binding.mediaContainer;
    return axs_hg999_playerBelongsToCell(owner, mediaContainer, playerView) &&
        mediaContainer.superview == binding.mediaSuperview &&
        axs_hg999_cellPlayer(owner) == playerView &&
        axs_hg999_cellMediaContainer(owner) == mediaContainer;
}

static AxsHG999PlayerRenderBinding *axs_hg999_bindPlayerRender(
    UIView *cellView, UIView *mediaContainer, UIView *playerView) {
    AxsHG999PlayerRenderBinding *binding = [AxsHG999PlayerRenderBinding new];
    binding.owner = cellView;
    binding.player = playerView;
    binding.mediaContainer = mediaContainer;
    binding.mediaSuperview = mediaContainer.superview;
    objc_setAssociatedObject(cellView, &axs_hg999_playerRenderBindingKey, binding,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(playerView, &axs_hg999_playerRenderBindingKey, binding,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return binding;
}

static void axs_hg999_restoreBottomGradientFade(AxsHG999BottomGradientFade *state) {
    CAGradientLayer *layer = state.layer;
    CAGradientLayer *mask = state.fadeMask;
    if (!mask || layer.mask != mask) return;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    @try {
        layer.mask = nil;
    } @finally {
        [CATransaction commit];
    }
}

static void axs_hg999_clearBindingBottomGradient(AxsHG999PlayerRenderBinding *binding) {
    axs_hg999_restoreBottomGradientFade(binding.bottomGradientFade);
    binding.bottomGradientFade = nil;
}

static void axs_hg999_clearPlayerRenderBinding(AxsHG999PlayerRenderBinding *binding) {
    // 旧 cell 换绑或回收时也只拆自己的遮罩，不依赖旧几何快照。
    axs_hg999_clearBindingBottomGradient(binding);
    UIView *owner = binding.owner;
    UIView *playerView = binding.player;
    if (owner && axs_hg999_playerRenderBinding(owner) == binding) {
        objc_setAssociatedObject(owner, &axs_hg999_playerRenderBindingKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (playerView && axs_hg999_playerRenderBinding(playerView) == binding) {
        objc_setAssociatedObject(playerView, &axs_hg999_playerRenderBindingKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static BOOL axs_hg999_playerRenderSurfaceMatches(AxsHG999PlayerRenderGeometry *state,
                                                UIView *containerView, UIView *renderView) {
    return containerView && renderView &&
        containerView == state.containerView && renderView == state.renderView &&
        containerView.superview == state.containerSuperview &&
        renderView.superview == state.renderSuperview;
}

static void axs_hg999_restorePlayerRenderFrame(UIView *view, CGRect baseline, CGRect applied) {
    CGRect current = view.frame;
    CGRect restored = axs_hg999_originalPlayerRect(baseline, applied, current);
    if (!CGRectEqualToRect(restored, current)) {
        view.frame = restored;
        [view setNeedsLayout];
    }
}

static UIImageView *axs_hg999_episodeCorner(FQVShortVideoPlayerCellView *cell, BOOL right) {
    if (right) {
        return [cell respondsToSelector:@selector(rightBottomCorRadiusImageView)]
            ? cell.rightBottomCorRadiusImageView : nil;
    }
    return [cell respondsToSelector:@selector(leftBottomCorRadiusImageView)]
        ? cell.leftBottomCorRadiusImageView : nil;
}

static FQVShortVideoGradientLayerView *axs_hg999_cellBottomGradient(
    FQVShortVideoPlayerCellView *cell) {
    FQVShortVideoVPlayerControlView *control = axs_hg999_cellControls(cell);
    if (![control isKindOfClass:objc_lookUpClass("FQVShortVideoVPlayerControlView")] ||
        control.superview != cell || ![control respondsToSelector:@selector(bottomGradientView)]) {
        return nil;
    }
    FQVShortVideoGradientLayerView *view = control.bottomGradientView;
    return [view isKindOfClass:objc_lookUpClass("FQVShortVideoGradientLayerView")] &&
        view.superview == control && [view respondsToSelector:@selector(gradientLayer)] ? view : nil;
}

static void axs_hg999_restoreEpisodeCorner(AxsHG999EpisodeCorner *state, UIImageView *view) {
    if (state && view && view == state.view && view.superview == state.parent && view.alpha == 0.0) {
        view.alpha = state.nativeAlpha;
    }
}

static BOOL axs_hg999_canRestoreEpisodeSurface(BOOL ownsBinding,
                                                   BOOL surfaceOnly,
                                                   BOOL sameRenderer,
                                                   BOOL sameSuperview) {
    return ownsBinding && surfaceOnly && sameRenderer && sameSuperview;
}

static void axs_hg999_restoreEpisodeRenderGeometry(AxsHG999PlayerRenderBinding *binding,
                                                     AxsHG999PlayerRenderGeometry *state) {
    UIView *playerView = binding.player;
    UIView *renderView = axs_hg999_playerSurface(playerView);
    BOOL ownsBinding = playerView &&
        axs_hg999_playerRenderBinding(playerView) == binding;
    FQVShortVideoPlayerCellView *cell = (FQVShortVideoPlayerCellView *)binding.owner;
    if (cell && axs_hg999_playerRenderBinding(cell) == binding) {
        [UIView performWithoutAnimation:^{
            // 只恢复 getter 仍指向、且还挂在这个 cell 下的装饰。
            UIImageView *left = axs_hg999_episodeCorner(cell, NO);
            UIImageView *right = axs_hg999_episodeCorner(cell, YES);
            if ([left isDescendantOfView:cell]) {
                axs_hg999_restoreEpisodeCorner(state.leftCorner, left);
            }
            if ([right isDescendantOfView:cell]) {
                axs_hg999_restoreEpisodeCorner(state.rightCorner, right);
            }
        }];
    }
    BOOL sameRenderer = renderView && renderView == state.renderView;
    BOOL sameSuperview = state.renderSuperview == playerView &&
        renderView.superview == state.renderSuperview;
    if (axs_hg999_canRestoreEpisodeSurface(ownsBinding, state.surfaceOnly,
                                            sameRenderer, sameSuperview)) {
        axs_hg999_restorePlayerRenderFrame(renderView, state.baseline.renderFrame,
                                         state.applied.renderFrame);
    }
}

static void axs_hg999_restorePlayerRenderGeometry(AxsHG999PlayerRenderBinding *binding) {
    axs_hg999_clearBindingBottomGradient(binding);
    AxsHG999PlayerRenderGeometry *state = binding.geometry;
    binding.geometry = nil;
    UIView *owner = binding.owner;
    UIView *playerView = binding.player;
    if (!state) {
        return;
    }
    if (state.surfaceOnly) {
        axs_hg999_restoreEpisodeRenderGeometry(binding, state);
        return;
    }
    if (!playerView || axs_hg999_playerRenderBinding(playerView) != binding) {
        return;
    }

    // player仍持有本binding时，先独立恢复仍等于插件写值的缓存；
    // owner已释放或media parent变化时，跳过不再归属旧cell的UIView frame。
    if (axs_hg999_playerCacheSelectorsAvailable(playerView)) {
        AxsHG999PlayerRects restored = state.baseline;
        FQVPlayer *player = (FQVPlayer *)playerView;
        CGRect playerCache = player.playerViewFrame;
        CGRect containerCache = player.containerViewFrame;
        restored.playerCache = axs_hg999_originalPlayerRect(
            state.baseline.playerCache, state.applied.playerCache, playerCache);
        restored.containerCache = axs_hg999_originalPlayerRect(
            state.baseline.containerCache, state.applied.containerCache, containerCache);
        axs_hg999_writePlayerCaches(player, restored);
    }
    if (!owner || axs_hg999_playerRenderBinding(owner) != binding ||
        !axs_hg999_playerRenderBindingMatches(binding)) {
        return;
    }
    axs_hg999_restorePlayerRenderFrame(binding.mediaContainer, state.baseline.mediaContainerFrame,
                                     state.applied.mediaContainerFrame);
    if (!axs_hg999_playerRenderBindingMatches(binding)) {
        return;
    }
    axs_hg999_restorePlayerRenderFrame(playerView, state.baseline.playerViewFrame,
                                     state.applied.playerViewFrame);

    // 原生负责下一轮布局，不在恢复时强制布局一个可能已换绑的子树。
    if (!axs_hg999_playerRenderBindingMatches(binding)) {
        return;
    }
    UIView *containerView = axs_hg999_playerContainer(playerView);
    UIView *renderView = axs_hg999_playerSurface(playerView);
    if (axs_hg999_playerRenderSurfaceMatches(state, containerView, renderView)) {
        axs_hg999_restorePlayerRenderFrame(containerView, state.baseline.containerFrame,
                                         state.applied.containerFrame);
        if (axs_hg999_playerRenderBindingMatches(binding) &&
            axs_hg999_playerRenderSurfaceMatches(state, containerView, renderView) &&
            axs_hg999_playerSurface(playerView) == renderView) {
            axs_hg999_restorePlayerRenderFrame(renderView, state.baseline.renderFrame,
                                             state.applied.renderFrame);
        }
    }
}

// 先解除双向归属，再尝试恢复；临时闸挡住恢复过程中旧 cell 或播放器引发的布局。
static void axs_hg999_retirePlayerRenderBinding(AxsHG999PlayerRenderBinding *binding,
                                                 BOOL keepRecyclingBinding) {
    if (!binding) {
        return;
    }
    UIView *owner = binding.owner;
    UIView *playerView = binding.player;
    BOOL ownsCell = owner && axs_hg999_playerRenderBinding(owner) == binding;
    BOOL ownsPlayer = playerView && axs_hg999_playerRenderBinding(playerView) == binding;
    binding.applying = YES;
    if (ownsCell) {
        objc_setAssociatedObject(owner, &axs_hg999_playerRenderGuardKey, binding,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (ownsPlayer) {
        objc_setAssociatedObject(playerView, &axs_hg999_playerRenderGuardKey, binding,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    @try {
        // 在撤销双向关联前恢复，恢复函数据此确认快照仍由原cell/player持有；
        // 若parent已改变，它仍能恢复自己写入的cache，但不会回放旧子树frame。
        if (ownsPlayer || (ownsCell && binding.geometry.surfaceOnly)) {
            axs_hg999_restorePlayerRenderGeometry(binding);
        }
        if (!keepRecyclingBinding) {
            axs_hg999_clearPlayerRenderBinding(binding);
        }
        if (keepRecyclingBinding) {
            binding.recycling = YES;
        }
    } @finally {
        binding.geometry = nil;
        if (!keepRecyclingBinding) {
            axs_hg999_clearPlayerRenderBinding(binding);
        }
        if (ownsCell) {
            objc_setAssociatedObject(owner, &axs_hg999_playerRenderGuardKey, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (ownsPlayer) {
            objc_setAssociatedObject(playerView, &axs_hg999_playerRenderGuardKey, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        binding.applying = NO;
    }
}

static void axs_hg999_applyBoundPlayerRenderGeometry(
    AxsHG999PlayerRenderBinding *binding, BOOL playerLayoutCompleted) {
    UIView *cellView = binding.owner;
    UIView *mediaContainer = binding.mediaContainer;
    UIView *playerView = binding.player;
    if (!axs_hg999_playerRenderBindingMatches(binding) ||
        !axs_hg999_playerRenderSelectorsAvailable(playerView)) {
        return;
    }

    // owner/player 弱绑定已安装；surface 可能尚未出现，不能在这里丢掉晚布局通知。
    UIView *containerView = axs_hg999_playerContainer(playerView);
    UIView *renderView = axs_hg999_playerSurface(playerView);
    if (!containerView || !renderView) {
        return;
    }
    AxsHG999PlayerRects current = {};
    if (!axs_hg999_readPlayerRects((FQVPlayer *)playerView, mediaContainer, containerView,
                                   renderView, &current)) {
        return;
    }

    CGRect targetFrame = axs_hg999_fullscreenRenderRect(cellView.bounds);
    AxsHG999PlayerRects target = {};
    target.playerCache = targetFrame;
    target.containerCache = targetFrame;
    target.containerFrame = targetFrame;
    target.renderFrame = targetFrame;
    target.mediaContainerFrame = cellView.bounds;
    target.playerViewFrame = targetFrame;
    BOOL needsChange =
        !CGRectEqualToRect(current.playerCache, target.playerCache) ||
        !CGRectEqualToRect(current.containerCache, target.containerCache) ||
        !CGRectEqualToRect(current.containerFrame, target.containerFrame) ||
        !CGRectEqualToRect(current.renderFrame, target.renderFrame) ||
        !CGRectEqualToRect(current.mediaContainerFrame, target.mediaContainerFrame) ||
        !CGRectEqualToRect(current.playerViewFrame, target.playerViewFrame);
    AxsHG999PlayerRenderGeometry *state = binding.geometry;
    if (!needsChange && !state) {
        return;
    }

    if (!state) {
        state = [AxsHG999PlayerRenderGeometry new];
        state.baseline = current;
    } else {
        // 每轮先吸收原生晚写；之后只恢复插件确实改写且仍由插件拥有的矩形。
        state.baseline.playerCache = axs_hg999_originalPlayerRect(
            state.baseline.playerCache, state.applied.playerCache, current.playerCache);
        state.baseline.containerCache = axs_hg999_originalPlayerRect(
            state.baseline.containerCache, state.applied.containerCache, current.containerCache);
        state.baseline.mediaContainerFrame = axs_hg999_originalPlayerRect(
            state.baseline.mediaContainerFrame, state.applied.mediaContainerFrame,
            current.mediaContainerFrame);
        state.baseline.playerViewFrame = axs_hg999_originalPlayerRect(
            state.baseline.playerViewFrame, state.applied.playerViewFrame, current.playerViewFrame);
        if (containerView != state.containerView ||
            containerView.superview != state.containerSuperview) {
            state.baseline.containerFrame = current.containerFrame;
        } else {
            state.baseline.containerFrame = axs_hg999_originalPlayerRect(
                state.baseline.containerFrame, state.applied.containerFrame, current.containerFrame);
        }
        if (renderView != state.renderView || renderView.superview != state.renderSuperview) {
            state.baseline.renderFrame = current.renderFrame;
        } else {
            state.baseline.renderFrame = axs_hg999_originalPlayerRect(
                state.baseline.renderFrame, state.applied.renderFrame, current.renderFrame);
        }
    }
    state.containerView = containerView;
    state.containerSuperview = containerView.superview;
    state.renderView = renderView;
    state.renderSuperview = renderView.superview;
    binding.geometry = state;

    if (!needsChange) {
        return;
    }

    // 先发布弱闸，避免 setter、updatePlayerLayout 或 UIKit 回调重入时创建第二份快照。
    mediaContainer.frame = cellView.bounds;
    playerView.frame = mediaContainer.bounds;
    axs_hg999_writePlayerCaches((FQVPlayer *)playerView, target);
    // cell事件需要先通知原生FQVPlayer；post-layout事件已执行过%orig，
    // 此时再调用会重复进入同一原生布局链，且其后帧写入更难形成闭合顺序。
    if (!playerLayoutCompleted) {
        [(FQVPlayer *)playerView updatePlayerLayout];
    }
    if (!axs_hg999_playerRenderBindingMatches(binding) ||
        axs_hg999_playerContainer(playerView) != containerView ||
        axs_hg999_playerSurface(playerView) != renderView) {
        return;
    }
    containerView.frame = targetFrame;
    [containerView setNeedsLayout];
    [containerView layoutIfNeeded];
    if (axs_hg999_playerRenderBindingMatches(binding) &&
        axs_hg999_playerSurface(playerView) == renderView) {
        [renderView setNeedsLayout];
        [renderView layoutIfNeeded];
    }

    // 原生 updatePlayerLayout/layoutSubviews 可能重设私有 renderer frame；
    // 仅当 frame 仍是本轮原生基线或插件上次值时，才将实际视频面同步到 portrait cell bounds。
    CGRect currentRenderFrame = renderView.frame;
    BOOL rendererFrameOwned =
        CGRectEqualToRect(currentRenderFrame, state.baseline.renderFrame) ||
        CGRectEqualToRect(currentRenderFrame, state.applied.renderFrame);
    if (rendererFrameOwned &&
        !CGRectEqualToRect(currentRenderFrame, targetFrame) &&
        axs_hg999_playerRenderBindingMatches(binding) &&
        axs_hg999_playerSurface(playerView) == renderView) {
        renderView.frame = targetFrame;
        [renderView setNeedsLayout];
        [renderView layoutIfNeeded];
    }

    AxsHG999PlayerRects applied = {};
    if (axs_hg999_playerRenderBindingMatches(binding) &&
        axs_hg999_playerContainer(playerView) == containerView &&
        axs_hg999_playerSurface(playerView) == renderView &&
        axs_hg999_readPlayerRects((FQVPlayer *)playerView, mediaContainer, containerView, renderView, &applied)) {
        state.applied = applied;
    }
}

// 分集只允许当前导航页中的原生竖屏 episode；预加载或已退出的 cell 不写画面。
static BOOL axs_hg999_isActiveEpisodeCell(UIView *cellView) {
    if (!cellView.window || ![[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] ||
        !axs_hg999_isVideoFullscreenEnabled()) {
        return NO;
    }
    // 原生导航和当前分集模型决定归属，控件可能尚未装好或使用不同样式。
    SSTabBarController *root = axs_hg999_rootTabBarController();
    UIViewController *list = axs_hg999_rootNavigationHost(root);
    Class listClass = objc_getClass("FQVShortVideoListViewController");
    if (!listClass || ![list isKindOfClass:listClass] ||
        cellView.window != list.viewIfLoaded.window ||
        ![cellView isDescendantOfView:list.view]) {
        return NO;
    }
    FQVShortVideoPlayerCellView *cell = (FQVShortVideoPlayerCellView *)cellView;
    id context = [cell respondsToSelector:@selector(listVCContext)] ? cell.listVCContext : nil;
    FQVShortVideoListPlayer *listPlayer = axs_hg999_listPlayerForController(list);
    FQVShortVideoDataModel *model = [cell respondsToSelector:@selector(model)] ? cell.model : nil;
    return context && context == listPlayer &&
        [model isKindOfClass:objc_lookUpClass("FQVShortVideoDataModel")] &&
        [model respondsToSelector:@selector(isEpisodeModel)] && [model isEpisodeModel] &&
        [listPlayer respondsToSelector:@selector(currentVideoDataModel)] &&
        model == listPlayer.currentVideoDataModel &&
        [listPlayer respondsToSelector:@selector(isFullScreen)] && ![listPlayer isFullScreen] &&
        axs_hg999_videoModelIsPortrait(model);
}

// 首次播放器布局可能晚于 cell 布局；仅沿挂载祖先确认实际分集 owner。
static UIView *axs_hg999_mountedEpisodeCellForPlayer(UIView *playerView) {
    UIWindow *window = playerView.window;
    Class cellClass = objc_getClass("FQVShortVideoPlayerCellView");
    if (!window || !cellClass) {
        return nil;
    }
    UIView *mediaContainer = playerView.superview;
    for (UIView *ancestor = mediaContainer.superview; ancestor && ancestor != window;
         ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:cellClass]) {
            return axs_hg999_cellPlayer(ancestor) == playerView &&
                axs_hg999_cellMediaContainer(ancestor) == mediaContainer &&
                axs_hg999_isActiveEpisodeCell(ancestor) ? ancestor : nil;
        }
    }
    return nil;
}

// 分集原生外层已铺到页底；只填补视频面末端的留空，不改变原点或宽度。
static CGRect axs_hg999_episodeSurfaceRect(CGRect native, CGRect viewport) {
    if (!(viewport.size.width > 0.0 && viewport.size.height > viewport.size.width &&
          native.size.height > 0.0 && native.size.width > 0.0) ||
        !isfinite(viewport.size.height) || !isfinite(native.size.height) ||
        !(fabs(native.origin.x - viewport.origin.x) <= 0.5 &&
          fabs(native.size.width - viewport.size.width) <= 0.5 &&
          fabs(CGRectGetMinY(native) - CGRectGetMinY(viewport)) <= 0.5)) {
        return native;
    }
    CGFloat gap = CGRectGetMaxY(viewport) - CGRectGetMaxY(native);
    if (gap > 0.5) {
        native.size.height += gap;
    }
    return native;
}

static BOOL axs_hg999_episodeCornerAtOldEdge(CGRect box, CGRect native, BOOL right) {
    return box.size.width > 0.0 && box.size.height > 0.0 &&
        box.size.width < native.size.width && box.size.height < native.size.height &&
        fabs(CGRectGetMaxY(box) - CGRectGetMaxY(native)) <= 0.5 &&
        fabs((box.origin.x - native.origin.x) +
             (right ? box.size.width - native.size.width : 0.0)) <= 0.5;
}

static BOOL axs_hg999_bottomGradientAtOldEdge(CGRect box, CGRect native, CGRect target) {
    return box.size.height > 0.0 && CGRectGetMaxY(target) > CGRectGetMaxY(native) + 0.5 &&
        fabs(box.origin.x - native.origin.x) <= 0.5 && fabs(box.size.width - native.size.width) <= 0.5 &&
        fabs(CGRectGetMaxY(box) - CGRectGetMaxY(native)) <= 0.5;
}

static AxsHG999EpisodeCorner *axs_hg999_reconcileEpisodeCorner(
    AxsHG999EpisodeCorner *state, UIImageView *view, UIView *player, CGRect native, BOOL right) {
    if (![view isKindOfClass:[UIImageView class]] || view.userInteractionEnabled ||
        ![view isDescendantOfView:player] || !axs_hg999_episodeCornerAtOldEdge(
            [view convertRect:view.bounds toView:player], native, right)) {
        axs_hg999_restoreEpisodeCorner(state, view);
        return nil;
    }
    if (state.view != view || state.parent != view.superview) {
        state = nil;
    }
    if (view.alpha > 0.0) {
        state = state ?: [AxsHG999EpisodeCorner new];
        state.view = view;
        state.parent = view.superview;
        state.nativeAlpha = view.alpha;
        view.alpha = 0.0;
    }
    return state;
}

static AxsHG999BottomGradientFade *axs_hg999_reconcileBottomGradientFade(
    AxsHG999BottomGradientFade *state, FQVShortVideoGradientLayerView *view,
    UIView *coordinateView, CGRect native, CGRect target) {
    CAGradientLayer *layer = view.gradientLayer;
    if (![layer isKindOfClass:[CAGradientLayer class]] || layer != view.layer ||
        !axs_hg999_bottomGradientAtOldEdge([view convertRect:view.bounds toView:coordinateView], native, target)) {
        axs_hg999_restoreBottomGradientFade(state);
        return nil;
    }
    CAGradientLayer *mask = state.fadeMask;
    if (state.layer != layer || !mask || layer.mask != mask) {
        axs_hg999_restoreBottomGradientFade(state);
        if (layer.mask) return nil;
        mask = [CAGradientLayer layer];
        id opaque = (__bridge id)[UIColor blackColor].CGColor;
        id clear = (__bridge id)[UIColor clearColor].CGColor;
        mask.colors = @[opaque, opaque, clear];
        mask.locations = @[@0.0, @0.82, @1.0];
        mask.startPoint = (CGPoint){0.5, 0.0};
        mask.endPoint = (CGPoint){0.5, 1.0};
        state = [AxsHG999BottomGradientFade new];
        state.layer = layer;
        state.fadeMask = mask;
    }
    if (layer.mask != mask || !CGRectEqualToRect(mask.frame, layer.bounds)) {
        // 只淡出旧边界，保留原生渐变与触控几何。
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        @try {
            mask.frame = layer.bounds;
            layer.mask = mask;
        } @finally {
            [CATransaction commit];
        }
    }
    return state;
}

static void axs_hg999_applyEpisodeRenderGeometry(AxsHG999PlayerRenderBinding *binding) {
    UIView *cellView = binding.owner;
    UIView *playerView = binding.player;
    UIView *renderView = axs_hg999_playerSurface(playerView);
    Class renderClass = objc_getClass("TTPlayerView");
    if (!axs_hg999_playerRenderBindingMatches(binding) || !renderClass ||
        ![renderView isKindOfClass:renderClass] || renderView.superview != playerView ||
        renderView.layer.mask || playerView.layer.mask ||
        !CGAffineTransformIsIdentity(renderView.transform) ||
        !CGAffineTransformIsIdentity(playerView.transform) ||
        !CGRectEqualToRect([cellView convertRect:cellView.bounds toView:playerView], playerView.bounds)) {
        axs_hg999_restorePlayerRenderGeometry(binding);
        return;
    }
    AxsHG999PlayerRenderGeometry *state = binding.geometry;
    if (state && (state.renderView != renderView || state.renderSuperview != playerView)) {
        axs_hg999_restorePlayerRenderGeometry(binding);
        state = nil;
    }
    CGRect current = renderView.frame;
    CGRect baseline = state ? axs_hg999_originalPlayerRect(state.baseline.renderFrame,
                                    state.applied.renderFrame, current) : current;
    CGRect target = axs_hg999_episodeSurfaceRect(baseline, playerView.bounds);
    if (CGRectEqualToRect(baseline, target)) {
        axs_hg999_restorePlayerRenderGeometry(binding);
        return;
    }
    if (!state) {
        state = [AxsHG999PlayerRenderGeometry new];
        state.surfaceOnly = YES;
        state.renderView = renderView;
        state.renderSuperview = playerView;
        binding.geometry = state;
    }
    AxsHG999PlayerRects saved = state.baseline;
    AxsHG999PlayerRects written = state.applied;
    saved.renderFrame = baseline;
    written.renderFrame = target;
    state.baseline = saved;
    state.applied = written;
    FQVShortVideoPlayerCellView *cell = (FQVShortVideoPlayerCellView *)cellView;
    // 与分集 surface 同一事务；不搬动选集栏或进度条，不强制子树布局。
    [UIView performWithoutAnimation:^{
        if (!CGRectEqualToRect(current, target)) {
            renderView.frame = target;
            [renderView setNeedsLayout];
        }
        state.leftCorner = axs_hg999_reconcileEpisodeCorner(state.leftCorner,
            axs_hg999_episodeCorner(cell, NO), playerView, baseline, NO);
        state.rightCorner = axs_hg999_reconcileEpisodeCorner(state.rightCorner,
            axs_hg999_episodeCorner(cell, YES), playerView, baseline, YES);
        binding.bottomGradientFade = axs_hg999_reconcileBottomGradientFade(binding.bottomGradientFade,
            axs_hg999_cellBottomGradient(cell), playerView, baseline, target);
    }];
}

static UIViewController *axs_hg999_fullscreenHomeListForCell(UIView *cellView) {
    if (![[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] ||
        !axs_hg999_isVideoFullscreenEnabled()) {
        return nil;
    }
    UIViewController *listController = axs_hg999_findActiveHomeFeedListController(
        axs_hg999_homePortraitFeedController());
    if (!listController.isViewLoaded || ![cellView isDescendantOfView:listController.view]) {
        return nil;
    }
    return listController;
}

static void axs_hg999_reconcileHomeBottomGradient(AxsHG999PlayerRenderBinding *binding) {
    if (!binding || binding.recycling || binding.geometry.surfaceOnly) return;
    UIView *cellView = binding.owner;
    UIView *player = binding.player;
    UIWindow *window = cellView.window;
    if (!window || axs_hg999_playerRenderBinding(cellView) != binding ||
        axs_hg999_playerRenderBinding(binding.player) != binding ||
        !axs_hg999_playerRenderBindingMatches(binding)) {
        axs_hg999_clearBindingBottomGradient(binding);
        return;
    }

    UIViewController *list = axs_hg999_fullscreenHomeListForCell(cellView);
    CGFloat nativeHeight = axs_hg999_savedNativeViewportHeight(list);
    CGRect viewport = cellView.bounds;
    if (!list || !isfinite(nativeHeight) || nativeHeight <= 0.0 ||
        viewport.size.height <= nativeHeight + 0.5 ||
        !axs_hg999_videoPlayerCellIsPortrait(cellView)) {
        axs_hg999_clearBindingBottomGradient(binding);
        return;
    }

    UIView *renderer = axs_hg999_playerSurface(player);
    Class rendererClass = objc_lookUpClass("TTPlayerView");
    if (!rendererClass || ![renderer isKindOfClass:rendererClass] ||
        renderer.superview != player || renderer.window != window ||
        renderer.hidden || player.hidden || renderer.alpha <= 0.01 || player.alpha <= 0.01 ||
        renderer.layer.mask || player.layer.mask ||
        !CGAffineTransformIsIdentity(renderer.transform) ||
        !CGAffineTransformIsIdentity(player.transform)) {
        axs_hg999_clearBindingBottomGradient(binding);
        return;
    }

    // 覆盖视口的是实际 TTPlayerView，而不是底部仍停在原生高度的控件根。
    CGRect video = [renderer convertRect:renderer.bounds toView:cellView];
    FQVShortVideoGradientLayerView *shade = axs_hg999_cellBottomGradient(
        (FQVShortVideoPlayerCellView *)cellView);
    if (!CGRectEqualToRect(video, viewport) || shade.window != window || shade.hidden) {
        axs_hg999_clearBindingBottomGradient(binding);
        return;
    }

    CGRect native = viewport;
    native.size.height = nativeHeight;
    binding.bottomGradientFade = axs_hg999_reconcileBottomGradientFade(
        binding.bottomGradientFade, shade, cellView, native, video);
}

// cell布局与原生播放器晚布局均从此处决策；仅几何确实改变时才创建快照。
static void axs_hg999_coordinateCellPlayerRender(UIView *cellView, BOOL forceRestore,
                                                 BOOL playerLayoutCompleted) {
    if (!cellView || (!forceRestore && objc_getAssociatedObject(cellView, &axs_hg999_recyclingPlayerCellKey))) {
        return;
    }
    UIView *playerView = axs_hg999_cellPlayer(cellView);
    UIView *mediaContainer = axs_hg999_cellMediaContainer(cellView);
    AxsHG999PlayerRenderBinding *binding = axs_hg999_playerRenderBinding(cellView);
    AxsHG999PlayerRenderBinding *playerBinding = axs_hg999_playerRenderBinding(playerView);
    AxsHG999PlayerRenderBinding *guard = axs_hg999_playerRenderGuard(cellView);
    if (!guard) {
        guard = axs_hg999_playerRenderGuard(playerView);
    }
    BOOL episode = !forceRestore && axs_hg999_isActiveEpisodeCell(cellView);
    BOOL active = !forceRestore && (episode || (axs_hg999_fullscreenHomeListForCell(cellView) &&
        axs_hg999_videoPlayerCellIsPortrait(cellView)));
    BOOL bindingIsCurrent = binding && binding.owner == cellView &&
        binding.player == playerView && binding.mediaContainer == mediaContainer &&
        axs_hg999_playerRenderBindingMatches(binding);
    if (axs_hg999_playerRenderAction(active, bindingIsCurrent,
            binding.applying || guard.applying, binding.recycling || guard.recycling) ==
        AxsHG999PlayerRenderActionIgnore) {
        return;
    }

    BOOL validPair = axs_hg999_playerBelongsToCell(cellView, mediaContainer, playerView);
    if (binding && !bindingIsCurrent) {
        axs_hg999_retirePlayerRenderBinding(binding, NO);
        binding = nil;
    }
    if (playerBinding && playerBinding != binding) {
        // 只有当前活动且真实挂接此 player 的 cell 才能接管它。
        // 已回收的旧 cell 即使仍保留同一 vPlayer 指针，也不能清除新 owner 的关联或快照。
        if (active && validPair) {
            axs_hg999_retirePlayerRenderBinding(playerBinding, NO);
            binding = nil;
        }
    }
    if (active && validPair && !binding) {
        // 必须早于 surface getter：playerView 首次布局时渲染子树可能仍为 nil。
        binding = axs_hg999_bindPlayerRender(cellView, mediaContainer, playerView);
    }

    bindingIsCurrent = binding && binding.owner == cellView &&
        binding.player == playerView && binding.mediaContainer == mediaContainer &&
        axs_hg999_playerRenderBindingMatches(binding);
    BOOL recycling = binding.recycling;
    AxsHG999PlayerRenderAction action = axs_hg999_playerRenderAction(
        active, bindingIsCurrent, binding.applying, recycling);
    if (action == AxsHG999PlayerRenderActionIgnore) {
        return;
    }
    if (action == AxsHG999PlayerRenderActionRestore) {
        if (binding) {
            axs_hg999_retirePlayerRenderBinding(binding, forceRestore);
        }
        return;
    }

    AxsHG999PlayerRenderBinding *currentGuard = axs_hg999_playerRenderGuard(cellView);
    if (currentGuard && currentGuard != binding) {
        return;
    }
    binding.applying = YES;
    objc_setAssociatedObject(cellView, &axs_hg999_playerRenderGuardKey, binding,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(playerView, &axs_hg999_playerRenderGuardKey, binding,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        if (binding.geometry && binding.geometry.surfaceOnly != episode) {
            axs_hg999_restorePlayerRenderGeometry(binding);
        }
        if (episode) {
            axs_hg999_applyEpisodeRenderGeometry(binding);
        } else {
            axs_hg999_applyBoundPlayerRenderGeometry(binding, playerLayoutCompleted);
            if (playerLayoutCompleted) axs_hg999_reconcileHomeBottomGradient(binding);
        }
    } @finally {
        if (axs_hg999_playerRenderGuard(cellView) == binding) {
            objc_setAssociatedObject(cellView, &axs_hg999_playerRenderGuardKey, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (axs_hg999_playerRenderGuard(playerView) == binding) {
            objc_setAssociatedObject(playerView, &axs_hg999_playerRenderGuardKey, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        binding.applying = NO;
    }
}

// 原生 FQVPlayer 最后一次 frame 写入完成后，让同一 cell renderer 重新协调。
%hook FQVPlayer

- (void)layoutSubviews {
    %orig;
    UIView *playerView = (UIView *)self;
    AxsHG999PlayerRenderBinding *guard = axs_hg999_playerRenderGuard(playerView);
    AxsHG999PlayerRenderBinding *binding = axs_hg999_playerRenderBinding(playerView);
    if (guard.applying || guard.recycling || binding.applying || binding.recycling ||
        (binding && binding.player != playerView)) {
        return;
    }
    UIView *owner = axs_hg999_playerRenderBindingMatches(binding) ? binding.owner : nil;
    if (!owner) {
        // 换绑时不能用旧 owner 驱动其已经换掉的播放器。
        owner = axs_hg999_mountedEpisodeCellForPlayer(playerView);
    }
    if (owner) {
        axs_hg999_coordinateCellPlayerRender(owner, NO, YES);
    }
}

%end



// 两个矩形都在控件父视图坐标中；只收回真正越过底栏上缘的原生控件。
static CGFloat axs_hg999_landscapeControlHeightLimit(CGRect nativeControl, CGRect barFrame,
                                                       CGFloat nativeBottom) {
    CGFloat controlBottom = CGRectGetMaxY(nativeControl);
    CGFloat barTop = barFrame.origin.y;
    if (!isfinite(nativeBottom) || !isfinite(controlBottom) || !isfinite(barTop) ||
        !(nativeControl.size.width > 0.0 && nativeControl.size.height > 0.0 &&
          barFrame.size.width > 0.0 && barFrame.size.height > 0.0) ||
        !(nativeControl.origin.x + nativeControl.size.width > barFrame.origin.x &&
          barFrame.origin.x + barFrame.size.width > nativeControl.origin.x) ||
        controlBottom <= barTop + 0.5) {
        return 0.0;
    }
    CGFloat limit = MIN(nativeBottom, barTop) - nativeControl.origin.y;
    return limit > 0.0 ? limit : 0.0;
}

static CGFloat axs_hg999_homeLandscapeControlHeight(
    UIViewController *listController, FQVShortVideoPlayerCellView *cell, UIView *controlView,
    FQVShortVideoDataModel *model, CGRect nativeControl, CGFloat originalHeight) {
    FQVShortVideoListPlayer *listPlayer = axs_hg999_listPlayerForController(listController);
    if (!listPlayer || ![cell respondsToSelector:@selector(listVCContext)] ||
        cell.listVCContext != listPlayer ||
        ![listPlayer respondsToSelector:@selector(currentVideoDataModel)] ||
        listPlayer.currentVideoDataModel != model ||
        ![listPlayer respondsToSelector:@selector(isFullScreen)] || [listPlayer isFullScreen]) {
        return 0.0;
    }
    double width = 0.0, height = 0.0;
    if (!axs_hg999_videoModelSize(model, &width, &height) || !(width > height)) {
        return 0.0;
    }

    SSTabBarController *root = axs_hg999_rootTabBarController();
    SSTabBar *bar = root.customTabBar;
    UIWindow *window = cell.window;
    UIView *parent = controlView.superview;
    if (!window || !parent || parent != cell || controlView.window != window ||
        root.viewIfLoaded.window != window || bar.window != window || bar.hidden || bar.alpha <= 0.01 ||
        axs_hg999_rootNavigationHost(root) != root || root.presentedViewController ||
        !CGAffineTransformIsIdentity(controlView.transform) ||
        !CGAffineTransformIsIdentity(parent.transform) ||
        !CGAffineTransformIsIdentity(bar.transform) ||
        CGRectIsEmpty(CGRectIntersection([bar convertRect:bar.bounds toView:window], window.bounds))) {
        return 0.0;
    }
    UICollectionView *collection = axs_hg999_videoCollectionForList(listController);
    if (collection.window != window || ![cell isDescendantOfView:collection] ||
        collection.bounds.size.height <= originalHeight + 0.5 ||
        !CGAffineTransformIsIdentity(collection.transform)) {
        return 0.0;
    }
    // 保留当前列表记录的原生留白；底栏位置变化时以上缘为硬边界。
    CGRect nativeViewport = collection.bounds;
    nativeViewport.size.height = originalHeight;
    CGFloat nativeBottom = CGRectGetMaxY([collection convertRect:nativeViewport toView:parent]);
    CGRect barFrame = [bar convertRect:bar.bounds toView:parent];
    return axs_hg999_landscapeControlHeightLimit(nativeControl, barFrame, nativeBottom);
}

static CGRect axs_hg999_playerControlRect(CGRect native,
                                           CGFloat originalHeight) {
    if (originalHeight <= 0.0) {
        return native;
    }
    CGRect target = native;
    target.size.height = MIN(native.size.height, originalHeight);
    return target;
}

static BOOL axs_hg999_shouldRestorePlayerControlRect(CGRect cellBoundsAtApply,
                                                      CGRect currentCellBounds,
                                                      CGRect currentControl,
                                                      CGRect appliedControl) {
    return CGRectEqualToRect(cellBoundsAtApply, currentCellBounds) &&
           CGRectEqualToRect(currentControl, appliedControl);
}

@interface AxsHG999PlayerControlGeometry : NSObject
@property (nonatomic, weak) UIView *owner;
@property (nonatomic, weak) UIView *controlView;
@property (nonatomic, weak) UIView *superview;
@property (nonatomic, weak) FQVShortVideoDataModel *model;
@property (nonatomic, assign) CGRect cellBounds;
@property (nonatomic, assign) CGRect baseline;
@property (nonatomic, assign) CGRect applied;
@end

@implementation AxsHG999PlayerControlGeometry
@end

static AxsHG999PlayerControlGeometry *axs_hg999_cellControlGeometry(UIView *cellView) {
    id value = objc_getAssociatedObject(cellView, &axs_hg999_playerControlGeometryKey);
    return [value isKindOfClass:[AxsHG999PlayerControlGeometry class]]
        ? (AxsHG999PlayerControlGeometry *)value : nil;
}

static void axs_hg999_clearPlayerControlGeometry(UIView *cellView,
                                                  AxsHG999PlayerControlGeometry *state) {
    if (cellView && state &&
        objc_getAssociatedObject(cellView, &axs_hg999_playerControlGeometryKey) == state) {
        objc_setAssociatedObject(cellView, &axs_hg999_playerControlGeometryKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static FQVShortVideoDataModel *axs_hg999_controlModelForCell(UIView *cellView) {
    FQVShortVideoPlayerCellView *cell = (FQVShortVideoPlayerCellView *)cellView;
    FQVShortVideoDataModel *model = [cell respondsToSelector:@selector(model)] ? cell.model : nil;
    return [model isKindOfClass:objc_lookUpClass("FQVShortVideoDataModel")] ? model : nil;
}

static BOOL axs_hg999_ownsPlayerControlFrame(AxsHG999PlayerControlGeometry *state,
                                             UIView *cellView, UIView *controlView,
                                             FQVShortVideoDataModel *model) {
    return state && model && state.model == model && state.owner == cellView &&
        controlView && state.controlView == controlView && state.superview &&
        controlView.superview == state.superview && [controlView isDescendantOfView:cellView] &&
        axs_hg999_shouldRestorePlayerControlRect(state.cellBounds, cellView.bounds,
                                                controlView.frame, state.applied);
}

static void axs_hg999_restoreCellControlGeometry(UIView *cellView) {
    AxsHG999PlayerControlGeometry *state = axs_hg999_cellControlGeometry(cellView);
    if (!state) return;
    UIView *controlView = axs_hg999_cellControls(cellView);
    BOOL ownsFrame = axs_hg999_ownsPlayerControlFrame(state, cellView, controlView,
                                                     axs_hg999_controlModelForCell(cellView));
    axs_hg999_clearPlayerControlGeometry(cellView, state);
    if (!ownsFrame) return;
    CGRect restored = axs_hg999_originalPlayerRect(state.baseline, state.applied,
                                                   controlView.frame);
    if (!CGRectEqualToRect(restored, controlView.frame)) {
        controlView.frame = restored;
        [controlView setNeedsLayout];
        [controlView layoutIfNeeded];
    }
}

static void axs_hg999_applyPlayerControlGeometry(UIView *cellView, UIView *controlView,
                                                 FQVShortVideoDataModel *model, CGRect baseline,
                                                 CGFloat heightLimit) {
    AxsHG999PlayerControlGeometry *state = axs_hg999_cellControlGeometry(cellView);
    BOOL ownsFrame = axs_hg999_ownsPlayerControlFrame(state, cellView, controlView, model);
    CGRect target = axs_hg999_playerControlRect(baseline, heightLimit);
    if (CGRectEqualToRect(controlView.frame, target)) {
        if (!ownsFrame) axs_hg999_clearPlayerControlGeometry(cellView, state);
        return;
    }

    if (!ownsFrame) state = [AxsHG999PlayerControlGeometry new];
    state.owner = cellView;
    state.controlView = controlView;
    state.superview = controlView.superview;
    state.model = model;
    state.cellBounds = cellView.bounds;
    state.baseline = baseline;
    state.applied = target;
    objc_setAssociatedObject(cellView, &axs_hg999_playerControlGeometryKey, state,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    // 同一个控件根按原生约束重排，不直接改内部按钮、合集或进度条。
    controlView.frame = target;
    [controlView setNeedsLayout];
    [controlView layoutIfNeeded];
}

// cell、控件晚布局及退出全屏只共用这一处控件写入；不能依赖横版不存在的 renderer binding。
static void axs_hg999_reconcilePlayerCellControls(UIView *cellView) {
    AxsHG999PlayerRenderBinding *guard = axs_hg999_playerRenderGuard(cellView);
    if (!cellView || guard.applying || axs_hg999_playerRenderBinding(cellView).recycling ||
        objc_getAssociatedObject(cellView, &axs_hg999_recyclingPlayerCellKey) ||
        objc_getAssociatedObject(cellView, &axs_hg999_reconcilingPlayerControlsKey)) {
        return;
    }
    objc_setAssociatedObject(cellView, &axs_hg999_reconcilingPlayerControlsKey, @YES,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        UIViewController *listController = axs_hg999_fullscreenHomeListForCell(cellView);
        CGFloat originalHeight = axs_hg999_savedNativeViewportHeight(listController);
        UIView *controlView = axs_hg999_cellControls(cellView);
        FQVShortVideoDataModel *model = axs_hg999_controlModelForCell(cellView);
        CGRect baseline = CGRectZero;
        CGFloat heightLimit = 0.0;
        if (model && isfinite(originalHeight) && originalHeight > 0.0 &&
            cellView.bounds.size.height > originalHeight + 0.5 &&
            [controlView isDescendantOfView:cellView]) {
            AxsHG999PlayerControlGeometry *state = axs_hg999_cellControlGeometry(cellView);
            // 已限高时仍用原生框算越界，避免把插件处理后的高度误当原生高度。
            baseline = axs_hg999_ownsPlayerControlFrame(state, cellView, controlView, model)
                ? state.baseline : controlView.frame;
            heightLimit = axs_hg999_videoPlayerCellIsPortrait(cellView) ? originalHeight :
                axs_hg999_homeLandscapeControlHeight(listController, (FQVShortVideoPlayerCellView *)cellView,
                                                    controlView, model, baseline, originalHeight);
        }
        if (heightLimit > 0.0) {
            axs_hg999_applyPlayerControlGeometry(cellView, controlView, model, baseline, heightLimit);
        } else {
            axs_hg999_restoreCellControlGeometry(cellView);
        }
    } @finally {
        objc_setAssociatedObject(cellView, &axs_hg999_reconcilingPlayerControlsKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

// 回首页可能只有列表出现回调；原有画面、渐变协调次序保持不变。
static void axs_hg999_reconcilePlayerCellLayout(UIView *cellView) {
    AxsHG999PlayerRenderBinding *guard = axs_hg999_playerRenderGuard(cellView);
    if (guard.applying || axs_hg999_playerRenderBinding(cellView).recycling ||
        objc_getAssociatedObject(cellView, &axs_hg999_recyclingPlayerCellKey)) return;
    axs_hg999_coordinateCellPlayerRender(cellView, NO, NO);
    axs_hg999_reconcilePlayerCellControls(cellView);
    axs_hg999_reconcileHomeBottomGradient(axs_hg999_playerRenderBinding(cellView));
}

static void axs_hg999_reconcilePlayerCellPresentation(UIView *cellView, BOOL modelDisplayed) {
    // 横屏没有 renderer 绑定，但展示时仍需核对当下控件，离窗也要清理旧记录。
    if (((modelDisplayed || !cellView.window) &&
         (axs_hg999_playerRenderBinding(cellView) || axs_hg999_cellControlGeometry(cellView))) ||
        (modelDisplayed && axs_hg999_fullscreenHomeListForCell(cellView)) ||
        axs_hg999_isActiveEpisodeCell(cellView)) {
        axs_hg999_reconcilePlayerCellLayout(cellView);
    }
}

// 只从当前挂载树找归属，不缓存横版控件或跨作品复用旧 owner。
static FQVShortVideoPlayerCellView *axs_hg999_mountedCellForPlayerControl(UIView *controlView) {
    if (!controlView.window) return nil;
    Class cellClass = objc_lookUpClass("FQVShortVideoPlayerCellView");
    for (UIView *ancestor = controlView.superview; ancestor; ancestor = ancestor.superview) {
        if (![ancestor isKindOfClass:cellClass]) continue;
        FQVShortVideoPlayerCellView *cell = (FQVShortVideoPlayerCellView *)ancestor;
        id context = cell.listVCContext;
        if (![context isKindOfClass:objc_lookUpClass("FQVShortVideoListPlayer")]) return nil;
        FQVShortVideoListPlayer *listPlayer = context;
        FQVShortVideoVPlayerControlView *control = (FQVShortVideoVPlayerControlView *)controlView;
        return cell.vPlayerControlView == control && cell.window == control.window &&
            cell.model && cell.model == listPlayer.currentVideoDataModel &&
            control.videoDataModel == cell.model && control.listVCContext == context ? cell : nil;
    }
    return nil;
}

%hook FQVShortVideoVPlayerControlView

- (void)layoutSubviews {
    %orig;
    FQVShortVideoPlayerCellView *cell = axs_hg999_mountedCellForPlayerControl((UIView *)self);
    if (cell) axs_hg999_reconcilePlayerCellControls(cell);
}

%end

%hook FQVShortVideoListVCLandscapeComponent

- (void)didExitFullscreen {
    id context = self.listVCContext;
    %orig;
    if (context != self.listVCContext ||
        ![context isKindOfClass:objc_lookUpClass("FQVShortVideoListPlayer")]) return;
    FQVShortVideoListPlayer *listPlayer = context;
    FQVShortVideoListViewController *list = listPlayer.viewController;
    UICollectionView *collection = axs_hg999_videoCollectionForList(list);
    if (list.listPlayer != listPlayer || listPlayer.isFullScreen ||
        ![[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] ||
        !axs_hg999_isVideoFullscreenEnabled() ||
        axs_hg999_findActiveHomeFeedListController(axs_hg999_homePortraitFeedController()) != list ||
        collection != listPlayer.collectionView || !list.view.window ||
        collection.window != list.view.window) return;
    Class outerClass = objc_lookUpClass("FQVShortVideoCell");
    Class modelClass = objc_lookUpClass("FQVShortVideoDataModel");
    Class cellClass = objc_lookUpClass("FQVShortVideoPlayerCellView");
    if (!outerClass || !modelClass || !cellClass) return;
    // 沿原生 outer.model.cellView 的实际身份找当前作品，不做递归类名搜索。
    for (FQVShortVideoCell *outer in collection.visibleCells) {
        if (![outer isKindOfClass:outerClass]) continue;
        FQVShortVideoDataModel *model = outer.model;
        if (![model isKindOfClass:modelClass] || model != listPlayer.currentVideoDataModel) continue;
        FQVShortVideoPlayerCellView *cell = model.cellView;
        if (![cell isKindOfClass:cellClass] || ![cell isDescendantOfView:outer] ||
            cell.model != model || cell.listVCContext != context) continue;
        UIView *controlView = cell.vPlayerControlView;
        if (axs_hg999_mountedCellForPlayerControl(controlView) != cell) continue;
        axs_hg999_reconcilePlayerCellControls(cell);
        // 根 frame 已等于目标也须让原生内部约束收尾；递归布局由同一控件闸防重入。
        [controlView setNeedsLayout];
        [controlView layoutIfNeeded];
    }
}

%end

%hook FQVShortVideoPlayerCellView

- (void)layoutSubviews {
    %orig;
    axs_hg999_reconcilePlayerCellLayout((UIView *)self);
}

- (void)modelDidDisplay {
    %orig;
    axs_hg999_reconcilePlayerCellPresentation((UIView *)self, YES);
}

- (void)didMoveToWindow {
    %orig;
    axs_hg999_reconcilePlayerCellPresentation((UIView *)self, NO);
}

- (void)resetToRecycle {
    UIView *cellView = (UIView *)self;
    AxsHG999PlayerRenderBinding *recyclingBinding =
        axs_hg999_playerRenderBinding(cellView);
    objc_setAssociatedObject(cellView, &axs_hg999_recyclingPlayerCellKey, @YES,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        axs_hg999_coordinateCellPlayerRender(cellView, YES, NO);
        axs_hg999_restoreCellControlGeometry(cellView);
        %orig;
    } @finally {
        // 保持 recycling 闸贯穿原生拆卸；结束后仅清旧弱链接，不恢复或新建快照。
        if (recyclingBinding) {
            axs_hg999_clearPlayerRenderBinding(recyclingBinding);
            recyclingBinding.geometry = nil;
            recyclingBinding.recycling = NO;
        }
        objc_setAssociatedObject(cellView, &axs_hg999_recyclingPlayerCellKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

%end

static UIViewController *axs_hg999_listOwningSection(IGListSectionController *section) {
    id context = [section respondsToSelector:@selector(collectionContext)] ? section.collectionContext : nil;
    IGListAdapter *adapter = [context isKindOfClass:objc_lookUpClass("IGListAdapter")] ? context : nil;
    UIViewController *list = [adapter respondsToSelector:@selector(viewController)] ? adapter.viewController : nil;
    return [list isKindOfClass:objc_lookUpClass("FQVShortVideoListViewController")] ? list : nil;
}

static BOOL axs_hg999_isShortVideoAdInsertPage(FQVShortVideoListPageSectionController *section) {
    if (!axs_hg999_isShortVideoAdFilterEnabled() || !axs_hg999_listOwningSection(section) ||
        ![section respondsToSelector:@selector(model)]) {
        return NO;
    }
    FQVShortVideoListPageModel *pageModel = [section model];
    if (![pageModel isKindOfClass:objc_lookUpClass("FQVShortVideoListPageModel")] ||
        ![pageModel respondsToSelector:@selector(isInsertPageModel)] || ![pageModel isInsertPageModel] ||
        ![pageModel respondsToSelector:@selector(getInsertModel)]) {
        return NO;
    }
    SSShortVideoInsertModel *insert = [pageModel getInsertModel];
    if (![insert isKindOfClass:objc_lookUpClass("SSShortVideoInsertModel")] ||
        ![insert respondsToSelector:@selector(materielData)]) {
        return NO;
    }
    BDADShortVideoAdMaterielData *material = [insert materielData];
    return [material isKindOfClass:objc_lookUpClass("BDADShortVideoAdMaterielData")] &&
        [material respondsToSelector:@selector(isEmpty)] && ![material isEmpty];
}

// IGList 以 collectionContext 的容器大小作为视频分页高度；跟随整屏视口重算。
%hook FQVShortVideoListPageSectionController

- (long long)numberOfItems {
    long long originalCount = %orig;
    return axs_hg999_isShortVideoAdInsertPage(self) ? 0 : originalCount;
}

%end

// 原生 section 以 collectionContext.containerSize 建卡片；跳页以 uiContext.videoSize 算落点。
// 两者共享视口策略；素材 portrait/landscape 尺寸、renderer 和控件缓存保持原生。
%hook FQVShortVideoListVCUIComponent

- (CGSize)videoSize {
    CGSize originalSize = %orig;
    UIViewController *listController = [self respondsToSelector:@selector(viewController)]
        ? self.viewController : nil;
    UIViewController *feedController = axs_hg999_homePortraitFeedController();
    if (!listController.isViewLoaded || !feedController ||
        axs_hg999_uiComponentForList(listController) != self ||
        axs_hg999_findActiveHomeFeedListController(feedController) != listController) {
        return originalSize;
    }
    CGSize viewport = listController.view.bounds.size;
    BOOL enabled = [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] &&
        axs_hg999_isVideoFullscreenEnabled();
    originalSize.height = axs_hg999_feedPageHeight(enabled, YES,
        originalSize.width, originalSize.height, viewport.width, viewport.height);
    return originalSize;
}

%end

// 由原生模型回指可见播放器；已换绑或没有相应 getter 的 cell 保持原生。
static void axs_hg999_refreshVisiblePlayerRenderCells(UIViewController *listController) {
    UICollectionView *collectionView = axs_hg999_videoCollectionForList(listController);
    Class outerClass = objc_lookUpClass("FQVShortVideoCell");
    Class modelClass = objc_lookUpClass("FQVShortVideoDataModel");
    Class playerCellClass = objc_getClass("FQVShortVideoPlayerCellView");
    if (!collectionView || !outerClass || !modelClass || !playerCellClass) {
        return;
    }
    for (FQVShortVideoCell *outer in collectionView.visibleCells) {
        if (![outer isKindOfClass:outerClass] || ![outer respondsToSelector:@selector(model)]) continue;
        FQVShortVideoDataModel *model = outer.model;
        if (![model isKindOfClass:modelClass] || ![model respondsToSelector:@selector(cellView)]) continue;
        FQVShortVideoPlayerCellView *cell = model.cellView;
        if ([cell isKindOfClass:playerCellClass] && [cell isDescendantOfView:outer] &&
            [cell respondsToSelector:@selector(model)] && cell.model == model) {
            axs_hg999_reconcilePlayerCellLayout(cell);
        }
    }
}

static BOOL axs_hg999_reloadShortVideoAdSectionsInList(UIViewController *listController) {
    if (!listController.isViewLoaded) {
        return NO;
    }
    UICollectionView *collection = axs_hg999_videoCollectionForList(listController);
    FQVShortVideoListPlayer *player = axs_hg999_listPlayerForController(listController);
    FQVShortVideoListVCScrollComponent *scroll =
        [player respondsToSelector:@selector(scrollComponent)] ? player.scrollComponent : nil;
    if (![scroll isKindOfClass:objc_lookUpClass("FQVShortVideoListVCScrollComponent")] ||
        ![scroll respondsToSelector:@selector(collectionView)] || !collection ||
        scroll.collectionView != collection || ![scroll respondsToSelector:@selector(listAdapter)]) {
        return NO;
    }
    IGListAdapter *adapter = scroll.listAdapter;
    if (![adapter isKindOfClass:objc_lookUpClass("IGListAdapter")] ||
        ![adapter respondsToSelector:@selector(viewController)] || adapter.viewController != listController ||
        ![adapter respondsToSelector:@selector(collectionView)] || [adapter collectionView] != collection ||
        ![adapter respondsToSelector:@selector(reloadDataWithCompletion:)]) {
        return NO;
    }
    [adapter reloadDataWithCompletion:nil];
    return YES;
}

// 每个列表记住最近一次 adapter 展示状态；未显示时留待其唯一的出现回调再同步。
static void axs_hg999_refreshShortVideoAdSectionsIfNeeded(
    UIViewController *listController) {
    if (!listController.isViewLoaded || !listController.view.window) {
        return;
    }
    BOOL enabled = axs_hg999_isShortVideoAdFilterEnabled();
    NSNumber *previous = objc_getAssociatedObject(
        listController, &axs_hg999_shortVideoAdAppliedStateKey);
    if (previous && previous.boolValue == enabled) {
        return;
    }
    // 未记录且关闭代表未应用过滤，原生列表已是该状态，不必无谓 reload。
    if (!previous && !enabled) {
        objc_setAssociatedObject(listController, &axs_hg999_shortVideoAdAppliedStateKey,
                                 @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!axs_hg999_reloadShortVideoAdSectionsInList(listController)) {
        return;
    }
    objc_setAssociatedObject(listController, &axs_hg999_shortVideoAdAppliedStateKey,
                             @(enabled), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static UIWindow *axs_hg999_expectedVideoWindow(SSTabBarController *root) {
    // 宿主尚未入窗时跳过刷新，不能借用另一个场景的窗口。
    return root.navigationController.viewIfLoaded.window ?: root.viewIfLoaded.window;
}

static BOOL axs_hg999_isVisibleShortVideoList(UIViewController *list,
                                                SSTabBarController *root) {
    UIView *view = list.viewIfLoaded;
    UIWindow *window = axs_hg999_expectedVideoWindow(root);
    if (!list || !view || !view.window || !window || view.window != window) {
        return NO;
    }
    CGRect visible = [view convertRect:view.bounds toView:window];
    for (UIView *ancestor = view; ancestor && ancestor != window;
         ancestor = ancestor.superview) {
        if (ancestor.hidden || ancestor.alpha <= 0.01) {
            return NO;
        }
        if (ancestor.clipsToBounds) {
            CGRect clip = [ancestor convertRect:ancestor.bounds toView:window];
            visible = CGRectIntersection(visible, clip);
        }
    }
    return !CGRectIsEmpty(CGRectIntersection(visible, window.bounds));
}

static void axs_hg999_collectVisibleShortVideoLists(
    UIViewController *controller, SSTabBarController *root, NSUInteger depth,
    NSMutableArray<UIViewController *> *matches) {
    UIWindow *window = axs_hg999_expectedVideoWindow(root);
    if (!controller || depth > 10 || !controller.isViewLoaded || !window ||
        controller.view.window != window) {
        return;
    }
    Class listClass = objc_getClass("FQVShortVideoListViewController");
    if (listClass && [controller isKindOfClass:listClass]) {
        if (axs_hg999_isVisibleShortVideoList(controller, root) &&
            ![matches containsObject:controller]) {
            [matches addObject:controller];
        }
        return;
    }
    for (UIViewController *child in controller.childViewControllers) {
        axs_hg999_collectVisibleShortVideoLists(child, root, depth + 1, matches);
    }
}

static UIViewController *axs_hg999_uniqueVisibleShortVideoList(
    UIViewController *controller, SSTabBarController *root) {
    NSMutableArray<UIViewController *> *matches = [NSMutableArray array];
    axs_hg999_collectVisibleShortVideoLists(controller, root, 0, matches);
    return matches.count == 1 ? matches.firstObject : nil;
}

static UIViewController *axs_hg999_visibleShortVideoListForAdRefresh(
    SSTabBarController *root) {
    Class listClass = objc_getClass("FQVShortVideoListViewController");
    Class feedClass = objc_getClass("SSVideoSeriesFeedViewController");
    UIViewController *rootTop = axs_hg999_rootNavigationHost(root);
    if (rootTop != root) {
        if (listClass && [rootTop isKindOfClass:listClass]) {
            return axs_hg999_isVisibleShortVideoList(rootTop, root) ? rootTop : nil;
        }
        if ([rootTop isKindOfClass:[AxsHG999SettingsViewController class]]) {
            return nil;
        }
        // 仅在当前导航顶层容器内找唯一可见子列表，不扫旧栈或缓存页面。
        return axs_hg999_uniqueVisibleShortVideoList(rootTop, root);
    }

    UIViewController *selected = axs_hg999_selectedTabTopController(root);
    if (listClass && [selected isKindOfClass:listClass]) {
        return axs_hg999_isVisibleShortVideoList(selected, root) ? selected : nil;
    }
    if (feedClass && [selected isKindOfClass:feedClass]) {
        UIViewController *activeList = axs_hg999_findActiveHomeFeedListController(selected);
        return axs_hg999_isVisibleShortVideoList(activeList, root) ? activeList : nil;
    }
    // 商城等真实选中容器可能嵌有短视频子列表；仅接受唯一确实可见的一项。
    return axs_hg999_uniqueVisibleShortVideoList(selected, root);
}

void axs_hg999_refreshShortVideoAdFilter(void) {
    void (^refresh)(void) = ^{
        SSTabBarController *root = axs_hg999_rootTabBarController();
        UIViewController *list = root
            ? axs_hg999_visibleShortVideoListForAdRefresh(root) : nil;
        if (list) {
            axs_hg999_refreshShortVideoAdSectionsIfNeeded(list);
        }
    };
    if ([NSThread isMainThread]) refresh();
    else dispatch_async(dispatch_get_main_queue(), refresh);
}

// 设置开关或返回首页后请求当前短视频列表和可见竖屏 renderer 重新布局。
void axs_hg999_refreshVideoFeedLayout(void) {
    void (^refresh)(void) = ^{
        SSTabBarController *root = axs_hg999_rootTabBarController();
        UIViewController *episode = axs_hg999_activeEpisodeListController();
        if (episode) {
            axs_hg999_refreshVisiblePlayerRenderCells(episode);
        }
        UIViewController *activeFeedController = axs_hg999_homePortraitFeedController();
        UIViewController *feedController = activeFeedController ?:
            axs_hg999_retainedHomeFeedController(root);
        if (!feedController) {
            return;
        }
        UIViewController *listController =
            axs_hg999_findActiveHomeFeedListController(feedController);
        if (!listController.isViewLoaded) {
            return;
        }
        if (activeFeedController) {
            [listController.view setNeedsLayout];
            [listController.view layoutIfNeeded];
        }
        axs_hg999_updateVideoListViewport(listController);

        BOOL fullscreenPortraitFeed = activeFeedController &&
            [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] &&
            axs_hg999_isVideoFullscreenEnabled();
        if (fullscreenPortraitFeed) {
            UICollectionView *collectionView =
                axs_hg999_videoCollectionForList(listController);
            [collectionView.collectionViewLayout invalidateLayout];
            [collectionView setNeedsLayout];
            [collectionView layoutIfNeeded];
        }
        if (activeFeedController) {
            axs_hg999_refreshVisiblePlayerRenderCells(listController);
        }
    };
    if ([NSThread isMainThread]) {
        refresh();
    } else {
        dispatch_async(dispatch_get_main_queue(), refresh);
    }
}
