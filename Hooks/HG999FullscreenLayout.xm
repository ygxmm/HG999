#import <objc/runtime.h>
#import <QuartzCore/QuartzCore.h>

#import "HG999Private.h"
#import "HG999FeedPagePolicy.h"

static char hg999_nativeViewportHeightsKey;
static char hg999_nativeViewportAppliedHeightsKey;
static char hg999_nativeViewportGapKey;
static char hg999_playerControlGeometryKey;
static char hg999_reconcilingPlayerControlsKey;
static char hg999_recyclingPlayerCellKey;
static char hg999_playerRenderBindingKey;
static char hg999_playerRenderGuardKey;
static char hg999_shortVideoAdAppliedStateKey;
static char hg999_placeholderCanvasRecordKey;
static void hg999_refreshPlaceholderCanvasRecords(UIViewController *leavingList);

static BOOL hg999_reloadShortVideoAdSectionsInList(UIViewController *listController);
static void hg999_refreshShortVideoAdSectionsIfNeeded(UIViewController *listController);
static UIViewController *hg999_visibleShortVideoListForAdRefresh(
    SSTabBarController *root);
static void hg999_refreshVisiblePlayerRenderCells(UIViewController *listController);
static void hg999_refreshDetachedHomeBindings(UIViewController *leavingList);

// 压入分集播放页后，根标签仍指向首页；外层导航栈才决定当前页面归属。
static UIViewController *hg999_rootNavigationHost(SSTabBarController *root) {
    UINavigationController *navigation = root.navigationController;
    return [navigation.viewControllers containsObject:root] ? navigation.topViewController : root;
}

static UIViewController *hg999_selectedTabTopController(SSTabBarController *root) {
    UIViewController *selected = root.selectedViewController;
    if ([selected isKindOfClass:[UINavigationController class]]) {
        return ((UINavigationController *)selected).topViewController;
    }
    UINavigationController *navigation = selected.navigationController;
    return navigation && [navigation.viewControllers containsObject:selected]
        ? navigation.topViewController : selected;
}

static UIViewController *hg999_activeEpisodeListController(void) {
    SSTabBarController *root = hg999_rootTabBarController();
    UIViewController *top = hg999_rootNavigationHost(root);
    Class listClass = objc_getClass("FQVShortVideoListViewController");
    if (!listClass || ![top isKindOfClass:listClass] || !top.viewIfLoaded.window) {
        return nil;
    }
    CGSize size = top.view.bounds.size;
    return size.width > 0.0 && size.height > size.width ? top : nil;
}

// 只认底栏实际选中的页面；isBottomFeedTab 在其他底栏页也可能为真。
static UIViewController *hg999_homePortraitFeedController(void) {
    SSTabBarController *tabController = hg999_rootTabBarController();
    UIViewController *host = hg999_rootNavigationHost(tabController);
    if (host != tabController && ![host isKindOfClass:[HG999SettingsViewController class]]) {
        return nil;
    }
    UIViewController *selected = hg999_selectedTabTopController(tabController);
    Class feedClass = objc_getClass("SSVideoSeriesFeedViewController");
    UINavigationController *navigation = selected.navigationController;
    // 只有 HG999 设置覆盖的原首页导航栈允许从栈底刷新，其他详情页不回找缓存首页。
    if ([selected isKindOfClass:[HG999SettingsViewController class]]) {
        selected = navigation.viewControllers.firstObject;
    }
    if (!feedClass || ![selected isKindOfClass:feedClass] || !selected.isViewLoaded) {
        return nil;
    }
    CGSize size = selected.view.bounds.size;
    return size.height > size.width ? selected : nil;
}
// 关态恢复只找根标签直接持有的首页，避免从其他页面的容器树猜测。
static UIViewController *hg999_retainedHomeFeedController(SSTabBarController *root) {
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

static UIViewController *hg999_findActiveHomeFeedListController(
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

static BOOL hg999_isHomeFeedListController(UIViewController *listController,
                                                UIViewController *feedController) {
    UIViewController *parent = listController;
    while (parent && parent != feedController) {
        parent = parent.parentViewController;
    }
    return parent == feedController;
}

static FQVShortVideoListPlayer *hg999_listPlayerForController(UIViewController *controller) {
    if (![controller isKindOfClass:objc_lookUpClass("FQVShortVideoListViewController")] ||
        ![controller respondsToSelector:@selector(listPlayer)]) {
        return nil;
    }
    FQVShortVideoListPlayer *player = ((FQVShortVideoListViewController *)controller).listPlayer;
    return [player isKindOfClass:objc_lookUpClass("FQVShortVideoListPlayer")] &&
        [player respondsToSelector:@selector(viewController)] && player.viewController == controller ? player : nil;
}

// 首页显隐复用同一归属判定，不把该功能绑定到全屏或底栏设置。
BOOL hg999_homeElementContextIsSelected(id context) {
    if (![NSThread isMainThread] || !context) return NO;
    UIViewController *list = hg999_findActiveHomeFeedListController(
        hg999_homePortraitFeedController());
    return list && context == hg999_listPlayerForController(list);
}

// 只认该列表实际持有且仍作为 uiContext 的原生组件，不改其竖屏/横屏缓存。
static FQVShortVideoListVCUIComponent *hg999_uiComponentForList(UIViewController *controller) {
    FQVShortVideoListPlayer *player = hg999_listPlayerForController(controller);
    if (![player respondsToSelector:@selector(uiComponent)] ||
        ![player respondsToSelector:@selector(uiContext)]) return nil;
    FQVShortVideoListVCUIComponent *component = player.uiComponent;
    return [component isKindOfClass:objc_lookUpClass("FQVShortVideoListVCUIComponent")] &&
        [component respondsToSelector:@selector(listVCContext)] && component.listVCContext == player &&
        player.uiContext == component && [component respondsToSelector:@selector(viewController)] &&
        component.viewController == controller ? component : nil;
}

// 使用该 listPlayer 原生持有的集合，不从视图树挑一个名字相似的 IGList 数据源。
static UICollectionView *hg999_videoCollectionForList(UIViewController *controller) {
    UIView *listView = controller.viewIfLoaded;
    if (!listView) return nil;
    FQVShortVideoListPlayer *player = hg999_listPlayerForController(controller);
    UICollectionView *collection =
        [player respondsToSelector:@selector(collectionView)] ? player.collectionView : nil;
    return [collection isKindOfClass:objc_lookUpClass("FQVCollectionView")] &&
        [collection isDescendantOfView:listView] &&
        [(id)collection.dataSource isKindOfClass:objc_lookUpClass("IGListAdapter")] ? collection : nil;
}

static BOOL hg999_videoSizeIsPortrait(double width, double height) {
    return isfinite(width) && isfinite(height) && width > 0.0 && height > width;
}

static BOOL hg999_videoModelSize(id dataModel, double *width, double *height) {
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
static BOOL hg999_videoModelIsPortrait(id dataModel) {
    double width = 0.0;
    double height = 0.0;
    return hg999_videoModelSize(dataModel, &width, &height) &&
           hg999_videoSizeIsPortrait(width, height);
}

// 从播放器 cell 的外层数据模型读取方向；模型尺寸缺失时再读播放器引擎。
static BOOL hg999_videoPlayerCellIsPortrait(UIView *cellView) {
    Class outerCellClass = objc_getClass("FQVShortVideoCell");
    UIView *view = cellView;
    for (NSUInteger depth = 0; view && depth < 10; depth++, view = view.superview) {
        if (outerCellClass && [view isKindOfClass:outerCellClass] &&
            [view respondsToSelector:@selector(model)]) {
            FQVShortVideoDataModel *model = ((FQVShortVideoCell *)view).model;
            double width = 0.0;
            double height = 0.0;
            if (hg999_videoModelSize(model, &width, &height)) {
                return hg999_videoSizeIsPortrait(width, height);
            }
            break;
        }
    }

    FQVShortVideoPlayerCellView *cell = (FQVShortVideoPlayerCellView *)cellView;
    // 首卡尚未挂到外层 collection cell 时，已安装的双向模型也可提供素材尺寸。
    FQVShortVideoDataModel *boundModel = [cell respondsToSelector:@selector(model)] ? cell.model : nil;
    double boundWidth = 0.0, boundHeight = 0.0;
    if ([boundModel respondsToSelector:@selector(cellView)] && boundModel.cellView == cell &&
        hg999_videoModelSize(boundModel, &boundWidth, &boundHeight)) {
        return hg999_videoSizeIsPortrait(boundWidth, boundHeight);
    }
    FQVPlayer *player = [cell respondsToSelector:@selector(vPlayer)] ? cell.vPlayer : nil;
    TTVideoEngine *engine = [player respondsToSelector:@selector(videoEngine)] ? [player videoEngine] : nil;
    if ([engine isKindOfClass:objc_lookUpClass("TTVideoEngine")] &&
        [engine respondsToSelector:@selector(getVideoWidth)] && [engine respondsToSelector:@selector(getVideoHeight)]) {
        return hg999_videoSizeIsPortrait([engine getVideoWidth], [engine getVideoHeight]);
    }
    return NO;
}

static NSString *hg999_viewportHeightKey(CGSize size) {
    return [NSString stringWithFormat:@"%.1f-%.1f", size.width, size.height];
}

// 按方向保存原生列表高度，用于关闭开关时精确恢复。
static NSMutableDictionary *hg999_viewportHeightMap(UIViewController *listController) {
    NSMutableDictionary *map = objc_getAssociatedObject(
        listController, &hg999_nativeViewportHeightsKey);
    if (!map) {
        map = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(listController, &hg999_nativeViewportHeightsKey,
                                 map, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return map;
}

static NSMutableDictionary *hg999_viewportAppliedHeightMap(
    UIViewController *listController) {
    NSMutableDictionary *map = objc_getAssociatedObject(
        listController, &hg999_nativeViewportAppliedHeightsKey);
    if (!map) {
        map = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(listController, &hg999_nativeViewportAppliedHeightsKey,
                                 map, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return map;
}

static CGFloat hg999_savedNativeViewportHeight(UIViewController *listController) {
    if (!listController.isViewLoaded) {
        return 0.0;
    }
    NSDictionary *map = objc_getAssociatedObject(listController, &hg999_nativeViewportHeightsKey);
    return [map[hg999_viewportHeightKey(listController.view.bounds.size)] doubleValue];
}

// 取得原生视频内容与底栏之间的保留间距，并跨尺寸方向复用。
static CGFloat hg999_nativeViewportGap(UIViewController *listController,
                                           UICollectionView *collectionView,
                                           SSTabBarController *tabController,
                                           CGFloat originalHeight) {
    NSNumber *savedGap = objc_getAssociatedObject(listController,
                                                  &hg999_nativeViewportGapKey);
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

    objc_setAssociatedObject(listController, &hg999_nativeViewportGapKey,
                             @(gap), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return gap;
}

// 尺寸变更只同步保住同一播放模型；adapter 更新、手势和身份变化交还原生刷新决定落点。
static void hg999_reanchorViewportModel(UIViewController *controller,
                                             UICollectionView *collection,
                                             IGListAdapter *adapter,
                                             FQVShortVideoDataModel *model) {
    FQVShortVideoListPlayer *player = hg999_listPlayerForController(controller);
    UIViewController *feedController = hg999_homePortraitFeedController();
    if (!model || player.currentVideoDataModel != model ||
        hg999_findActiveHomeFeedListController(feedController) != controller ||
        hg999_videoCollectionForList(controller) != collection ||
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
static void hg999_updateVideoListViewport(UIViewController *listController) {
    SSTabBarController *tabController = hg999_rootTabBarController();
    if (!tabController || !listController.isViewLoaded ||
        ![listController.view respondsToSelector:@selector(bounds)]) {
        return;
    }

    UIViewController *activeFeedController = hg999_homePortraitFeedController();
    UIViewController *feedController = activeFeedController ?:
        hg999_retainedHomeFeedController(tabController);
    if (!feedController ||
        !hg999_isHomeFeedListController(listController, feedController)) {
        return;
    }

    UICollectionView *collectionView =
        hg999_videoCollectionForList(listController);
    if (!collectionView || !collectionView.superview) {
        return;
    }

    CGRect frame = collectionView.frame;
    CGSize boundsSize = listController.view.bounds.size;
    if (!hg999_videoSizeIsPortrait(boundsSize.width, boundsSize.height)) {
        return;
    }
    BOOL isActiveList = activeFeedController == feedController &&
        hg999_findActiveHomeFeedListController(feedController) == listController;
    FQVShortVideoListVCUIComponent *ui = hg999_uiComponentForList(listController);
    CGSize nativeSize = [ui respondsToSelector:@selector(portraitVideoSize)]
        ? ui.portraitVideoSize : CGSizeZero;
    BOOL fullscreenRequested =
        [[HG999Config hg999_shared] hg999_isEnabled] &&
        hg999_isVideoFullscreenEnabled();
    NSString *key = hg999_viewportHeightKey(boundsSize);
    NSMutableDictionary *heightMap = nil;
    NSMutableDictionary *appliedHeightMap = nil;
    if (isActiveList) {
        heightMap = hg999_viewportHeightMap(listController);
        appliedHeightMap = hg999_viewportAppliedHeightMap(listController);
    } else {
        // 关开关时跨标签仅处理有快照且仍由插件写入的已加载列表；不创建缓存或新尺寸。
        heightMap = objc_getAssociatedObject(listController,
                                             &hg999_nativeViewportHeightsKey);
        appliedHeightMap = objc_getAssociatedObject(
            listController, &hg999_nativeViewportAppliedHeightsKey);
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
            // 原生 section 取 collectionContext.containerSize；uiContext 仍保有原生页高。
            originalHeight = nativeSize.height;
        } else if (frame.size.height < boundsSize.height - 1.0) {
            originalHeight = frame.size.height;
            hg999_nativeViewportGap(listController, collectionView,
                                         tabController, originalHeight);
        } else {
            CGFloat gap = hg999_nativeViewportGap(listController, collectionView,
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
    CGFloat targetHeight = hg999_feedPageHeight(enabled, isActiveList,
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
        ? hg999_listPlayerForController(listController).currentVideoDataModel : nil;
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

    hg999_reanchorViewportModel(listController, collectionView, adapterAtResize, modelAtResize);
}

// 在原生布局完成后更新首页视频集合的可视高度。
%hook FQVShortVideoListViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    // 从设置返回或切换首页分类后，按实际选中列表刷新；不依赖全屏功能。
    hg999_refreshHomeElementVisibility();
    UIViewController *listController = (UIViewController *)self;
    SSTabBarController *root = hg999_rootTabBarController();
    if (root && hg999_visibleShortVideoListForAdRefresh(root) == listController) {
        hg999_refreshShortVideoAdSectionsIfNeeded(listController);
    }
    UIViewController *activeListController = hg999_findActiveHomeFeedListController(
        hg999_homePortraitFeedController());
    if (activeListController == listController) {
        hg999_refreshVideoFeedLayout();
    } else if (hg999_activeEpisodeListController() == listController) {
        // 功能关闭时也协调：撤销旧的仅对 surface 生效的 frame，但不触碰选集控件。
        hg999_refreshVisiblePlayerRenderCells(listController);
    }
}

- (void)viewDidDisappear:(BOOL)animated {
    %orig;
    hg999_refreshHomeElementVisibility();
    // 导航栈已离开此列表后，收回其可见 cell 的插件几何；旧 owner 不再保留快照。
    hg999_refreshVisiblePlayerRenderCells((UIViewController *)self);
    hg999_refreshDetachedHomeBindings((UIViewController *)self);
    hg999_refreshPlaceholderCanvasRecords((UIViewController *)self);
}

- (void)viewDidLayoutSubviews {
    %orig;
    hg999_updateVideoListViewport((UIViewController *)self);
}

%end

typedef struct {
    CGRect playerCache;
    CGRect containerCache;
    CGRect containerFrame;
    CGRect renderFrame;
    CGRect mediaContainerFrame;
    CGRect playerViewFrame;
} HG999PlayerRects;

typedef enum HG999PlayerRenderAction {
    HG999PlayerRenderActionIgnore = 0,
    HG999PlayerRenderActionRestore = 1,
    HG999PlayerRenderActionApply = 2,
    HG999PlayerRenderActionPreserve = 3,
} HG999PlayerRenderAction;

static HG999PlayerRenderAction hg999_playerRenderAction(BOOL active, BOOL bound,
                            BOOL applying, BOOL recycling, BOOL transientHomeDetach) {
    if (applying || recycling) {
        return HG999PlayerRenderActionIgnore;
    }
    if (active && bound) return HG999PlayerRenderActionApply;
    if (bound && transientHomeDetach) return HG999PlayerRenderActionPreserve;
    return HG999PlayerRenderActionRestore;
}

@interface HG999EpisodeCorner : NSObject
@property (nonatomic, weak) UIImageView *view;
@property (nonatomic, weak) UIView *parent;
@property (nonatomic, assign) CGFloat nativeAlpha;
@end

@implementation HG999EpisodeCorner
@end

@interface HG999BottomGradientFade : NSObject
@property (nonatomic, weak) CAGradientLayer *layer;
@property (nonatomic, weak) CAGradientLayer *fadeMask;
@end

@implementation HG999BottomGradientFade
@end

// 弱归属与可选几何快照分开：未挂载 surface 或尺寸已齐时也要接收播放器回调。
@interface HG999PlayerRenderGeometry : NSObject
@property (nonatomic, weak) UIView *containerView;
@property (nonatomic, weak) UIView *containerSuperview;
@property (nonatomic, weak) UIView *renderView;
@property (nonatomic, weak) UIView *renderSuperview;
@property (nonatomic, assign) BOOL surfaceOnly;
@property (nonatomic, assign) HG999PlayerRects baseline;
@property (nonatomic, assign) HG999PlayerRects applied;
@property (nonatomic, strong) HG999EpisodeCorner *leftCorner;
@property (nonatomic, strong) HG999EpisodeCorner *rightCorner;
@end

@implementation HG999PlayerRenderGeometry
@end

@interface HG999PlayerRenderBinding : NSObject
@property (nonatomic, weak) UIView *owner;
@property (nonatomic, weak) FQVShortVideoDataModel *model;
@property (nonatomic, weak) UIViewController *homeList;
@property (nonatomic, weak) FQVShortVideoListPlayer *homeContext;
@property (nonatomic, weak) UICollectionView *homeCollection;
@property (nonatomic, weak) UIWindow *homeWindow;
@property (nonatomic, assign) BOOL homeBinding;
@property (nonatomic, weak) UIView *player;
@property (nonatomic, weak) UIView *mediaContainer;
@property (nonatomic, weak) UIView *mediaSuperview;
@property (nonatomic, strong) HG999PlayerRenderGeometry *geometry;
@property (nonatomic, strong) HG999BottomGradientFade *bottomGradientFade;
@property (nonatomic, assign) BOOL applying;
@property (nonatomic, assign) BOOL recycling;
@end

@implementation HG999PlayerRenderBinding
@end

// 只弱登记已保留的离窗绑定，关态或真退出不依赖其是否仍在可见数组里。
static NSHashTable<HG999PlayerRenderBinding *> *hg999_detachedHomeBindings;

// 仅在真实 bindPlayer: 同步事务中借用离窗归属，不跨队列保留任务。
@interface HG999HomeBindingScope : NSObject
@property (nonatomic, weak) FQVShortVideoPlayerCellView *cell;
@property (nonatomic, weak) FQVShortVideoDataModel *model;
@property (nonatomic, weak) UIViewController *list;
@property (nonatomic, weak) FQVPlayer *player;
@property (nonatomic, weak) UIView *media;
@end

@implementation HG999HomeBindingScope
@end

// 仅主线程同步作用域可访问；嵌套调用在 finally 中归还上一个作用域。
static HG999HomeBindingScope *hg999_activeHomeBindingScope;

static CGRect hg999_originalPlayerRect(CGRect native,
                                           CGRect applied,
                                           CGRect current) {
    return CGRectEqualToRect(current, applied) ? native : current;
}

static BOOL hg999_playerCacheSelectorsAvailable(id player) {
    return player && [player respondsToSelector:@selector(playerViewFrame)] &&
        [player respondsToSelector:@selector(setPlayerViewFrame:)] &&
        [player respondsToSelector:@selector(containerViewFrame)] &&
        [player respondsToSelector:@selector(setContainerViewFrame:)];
}

static BOOL hg999_playerRenderSelectorsAvailable(id player) {
    return hg999_playerCacheSelectorsAvailable(player) &&
        [player respondsToSelector:@selector(playerViewContainerView)] &&
        [player respondsToSelector:@selector(playerView)] &&
        [player respondsToSelector:@selector(updatePlayerLayout)];
}

static BOOL hg999_readPlayerRects(FQVPlayer *player,
                                      UIView *mediaContainer,
                                      UIView *containerView,
                                      UIView *renderView,
                                      HG999PlayerRects *rects) {
    if (!rects || !hg999_playerCacheSelectorsAvailable(player) ||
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

static void hg999_writePlayerCaches(FQVPlayer *player, HG999PlayerRects rects) {
    if (!hg999_playerCacheSelectorsAvailable(player)) {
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

static CGRect hg999_fullscreenRenderRect(CGRect cellBounds) {
    return CGRectMake(0.0, 0.0, cellBounds.size.width, cellBounds.size.height);
}

static FQVPlayer *hg999_cellPlayer(UIView *view) {
    FQVShortVideoPlayerCellView *cell = (FQVShortVideoPlayerCellView *)view;
    FQVPlayer *player = [cell respondsToSelector:@selector(vPlayer)] ? cell.vPlayer : nil;
    return [player isKindOfClass:objc_lookUpClass("FQVPlayer")] ? player : nil;
}

static UIView *hg999_cellMediaContainer(UIView *view) {
    FQVShortVideoPlayerCellView *cell = (FQVShortVideoPlayerCellView *)view;
    return [cell respondsToSelector:@selector(playerSuperView)] ? cell.playerSuperView : nil;
}

static FQVShortVideoVPlayerControlView *hg999_cellControls(UIView *view) {
    FQVShortVideoPlayerCellView *cell = (FQVShortVideoPlayerCellView *)view;
    return [cell respondsToSelector:@selector(vPlayerControlView)] ? cell.vPlayerControlView : nil;
}

static UIView *hg999_playerSurface(UIView *view) {
    FQVPlayer *player = (FQVPlayer *)view;
    return [player respondsToSelector:@selector(playerView)] ? player.playerView : nil;
}

static UIView *hg999_playerContainer(UIView *view) {
    FQVPlayer *player = (FQVPlayer *)view;
    return [player respondsToSelector:@selector(playerViewContainerView)] ? player.playerViewContainerView : nil;
}

static BOOL hg999_playerBelongsToCell(UIView *cellView, UIView *mediaContainer,
                                         UIView *playerView) {
    return cellView && mediaContainer.superview && playerView &&
        playerView.superview == mediaContainer && [mediaContainer isDescendantOfView:cellView];
}

static HG999PlayerRenderBinding *hg999_playerRenderBinding(UIView *view) {
    return view ? objc_getAssociatedObject(view, &hg999_playerRenderBindingKey) : nil;
}

static HG999PlayerRenderBinding *hg999_playerRenderGuard(UIView *view) {
    return view ? objc_getAssociatedObject(view, &hg999_playerRenderGuardKey) : nil;
}

static BOOL hg999_playerRenderBindingMatches(HG999PlayerRenderBinding *binding) {
    UIView *owner = binding.owner;
    UIView *playerView = binding.player;
    UIView *mediaContainer = binding.mediaContainer;
    return hg999_playerBelongsToCell(owner, mediaContainer, playerView) &&
        mediaContainer.superview == binding.mediaSuperview &&
        hg999_cellPlayer(owner) == playerView &&
        hg999_cellMediaContainer(owner) == mediaContainer &&
        (!binding.homeBinding ||
            (((FQVShortVideoPlayerCellView *)owner).model == binding.model &&
             binding.model.cellView == owner));
}

static HG999PlayerRenderBinding *hg999_bindPlayerRender(
    UIView *cellView, UIView *mediaContainer, UIView *playerView) {
    HG999PlayerRenderBinding *binding = [HG999PlayerRenderBinding new];
    binding.owner = cellView;
    binding.model = ((FQVShortVideoPlayerCellView *)cellView).model;
    binding.player = playerView;
    binding.mediaContainer = mediaContainer;
    binding.mediaSuperview = mediaContainer.superview;
    objc_setAssociatedObject(cellView, &hg999_playerRenderBindingKey, binding,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(playerView, &hg999_playerRenderBindingKey, binding,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return binding;
}

static void hg999_restoreBottomGradientFade(HG999BottomGradientFade *state) {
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

static void hg999_clearBindingBottomGradient(HG999PlayerRenderBinding *binding) {
    hg999_restoreBottomGradientFade(binding.bottomGradientFade);
    binding.bottomGradientFade = nil;
}

static void hg999_clearPlayerRenderBinding(HG999PlayerRenderBinding *binding) {
    if (binding) [hg999_detachedHomeBindings removeObject:binding];
    // 旧 cell 换绑或回收时也只拆自己的遮罩，不依赖旧几何快照。
    hg999_clearBindingBottomGradient(binding);
    UIView *owner = binding.owner;
    UIView *playerView = binding.player;
    if (owner && hg999_playerRenderBinding(owner) == binding) {
        objc_setAssociatedObject(owner, &hg999_playerRenderBindingKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (playerView && hg999_playerRenderBinding(playerView) == binding) {
        objc_setAssociatedObject(playerView, &hg999_playerRenderBindingKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static BOOL hg999_playerRenderSurfaceMatches(HG999PlayerRenderGeometry *state,
                                                UIView *containerView, UIView *renderView) {
    return containerView && renderView &&
        containerView == state.containerView && renderView == state.renderView &&
        containerView.superview == state.containerSuperview &&
        renderView.superview == state.renderSuperview;
}

static void hg999_restorePlayerRenderFrame(UIView *view, CGRect baseline, CGRect applied) {
    CGRect current = view.frame;
    CGRect restored = hg999_originalPlayerRect(baseline, applied, current);
    if (!CGRectEqualToRect(restored, current)) {
        view.frame = restored;
        [view setNeedsLayout];
    }
}

// 记录尺寸生产者的原生输出；不强持有播放对象，交接时不假设两个 model 相同。
@interface HG999PlaceholderCanvasRecord : NSObject
@property (nonatomic, weak) FQVShortVideoPlayerPlaceholderContext *placeholderContext;
@property (nonatomic, weak) FQVShortVideoDataModel *placeholderModel;
@property (nonatomic, weak) UIView *playerParent;
@property (nonatomic, assign) BOOL hadPlayerParent;
@property (nonatomic, weak) FQVShortVideoPlayerCellView *handoffCell;
@property (nonatomic, weak) FQVShortVideoDataModel *handoffModel;
@property (nonatomic, weak) FQVPlayer *player;
@property (nonatomic, weak) FQVShortVideoListPlayer *context;
@property (nonatomic, weak) UIViewController *list;
@property (nonatomic, weak) UIWindow *window;
@property (nonatomic, weak) UIView *renderer;
@property (nonatomic, weak) UIView *container;
@property (nonatomic, weak) UIView *renderParent;
@property (nonatomic, weak) UIView *containerParent;
@property (nonatomic, assign) CGRect nativeRect;
@property (nonatomic, assign) CGRect appliedRect;
@end
@implementation HG999PlaceholderCanvasRecord
@end
static NSHashTable<HG999PlaceholderCanvasRecord *> *hg999_placeholderCanvasRecords;

static CGRect hg999_homePlaceholderCanvasRect(CGRect native, CGRect viewport, BOOL eligible) {
    if (!eligible || !isfinite(native.origin.x) || !isfinite(native.origin.y) ||
        !isfinite(native.size.width) || !isfinite(native.size.height) ||
        !isfinite(viewport.size.width) || !isfinite(viewport.size.height) ||
        native.size.width <= 0.0 || native.size.height <= 0.0 ||
        viewport.size.width <= 0.0 || viewport.size.height <= viewport.size.width ||
        fabs(native.origin.x) > 0.5 || fabs(native.origin.y) > 0.5 ||
        fabs(native.size.width - viewport.size.width) > 0.5 ||
        native.size.height >= viewport.size.height - 0.5) return native;
    return hg999_fullscreenRenderRect(viewport);
}

static HG999PlayerRects hg999_baselineFromPlaceholderCanvas(HG999PlayerRects current,
                  CGRect native, CGRect applied, BOOL sameContainer, BOOL sameRenderer) {
    current.playerCache = hg999_originalPlayerRect(native, applied, current.playerCache);
    current.containerCache = hg999_originalPlayerRect(native, applied, current.containerCache);
    if (sameContainer) current.containerFrame = hg999_originalPlayerRect(native, applied, current.containerFrame);
    if (sameRenderer) current.renderFrame = hg999_originalPlayerRect(native, applied, current.renderFrame);
    return current;
}

static void hg999_clearPlaceholderCanvasRecord(HG999PlaceholderCanvasRecord *record) {
    if (!record) return;
    [hg999_placeholderCanvasRecords removeObject:record];
    if (record.player && objc_getAssociatedObject(record.player, &hg999_placeholderCanvasRecordKey) == record) {
        objc_setAssociatedObject(record.player, &hg999_placeholderCanvasRecordKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

// 只从根标签的实际窗口根宿主取尺寸；未挂窗时也不猜 keyWindow 或主屏。
static BOOL hg999_canvasWindowBelongsToRoot(UIWindow *window, UIViewController *owner) {
    if (!window || window.rootViewController != owner || window.windowLevel != UIWindowLevelNormal ||
        !CGAffineTransformIsIdentity(window.transform)) return NO;
    UIWindowScene *scene = window.windowScene;
    return scene && (scene.activationState == UISceneActivationStateForegroundActive ||
                     scene.activationState == UISceneActivationStateForegroundInactive);
}

static UIWindow *hg999_homeCanvasWindow(SSTabBarController *root) {
    if (!root) return nil;
    UIViewController *owner = root;
    if (root.parentViewController) {
        while (owner.parentViewController) {
            if (owner.presentedViewController) return nil;
            owner = owner.parentViewController;
        }
    }
    if (owner.presentedViewController) return nil;
    UIWindow *rootWindow = root.viewIfLoaded.window;
    UIWindow *ownerWindow = owner.viewIfLoaded.window;
    if (rootWindow && ownerWindow && rootWindow != ownerWindow) return nil;
    UIWindow *attached = rootWindow ?: ownerWindow;
    if (attached) return hg999_canvasWindowBelongsToRoot(attached, owner) ? attached : nil;
    // 首次显示前视图可未入窗，窗口的 rootViewController 归属仍可确定；多候选不认领。
    UIWindow *match = nil;
    for (UIScene *candidateScene in UIApplication.sharedApplication.connectedScenes) {
        if (![candidateScene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *scene = (UIWindowScene *)candidateScene;
        for (UIWindow *candidate in scene.windows) {
            if (!hg999_canvasWindowBelongsToRoot(candidate, owner)) continue;
            if (match && match != candidate) return nil;
            match = candidate;
        }
    }
    return match;
}

static BOOL hg999_homeCanvasViewportMatches(CGRect feedRect, CGRect viewport,
                       BOOL feedMounted, BOOL sameFeedWindow, BOOL listMounted, BOOL sameListWindow) {
    if (!isfinite(viewport.origin.x) || !isfinite(viewport.origin.y) ||
        !isfinite(viewport.size.width) || !isfinite(viewport.size.height) ||
        fabs(viewport.origin.x) > 0.5 || fabs(viewport.origin.y) > 0.5 ||
        viewport.size.width <= 0.0 || viewport.size.height <= viewport.size.width ||
        (listMounted && !sameListWindow)) return NO;
    if (!feedMounted) return YES;
    return sameFeedWindow && isfinite(feedRect.origin.x) && isfinite(feedRect.origin.y) &&
        isfinite(feedRect.size.width) && isfinite(feedRect.size.height) &&
        fabs(feedRect.origin.x) <= 0.5 && fabs(feedRect.origin.y) <= 0.5 &&
        fabs(feedRect.size.width - viewport.size.width) <= 0.5 &&
        fabs(feedRect.size.height - viewport.size.height) <= 0.5;
}

// 原生分类 getter 确认所属列表；窗口归属与视图是否已挂载分开判断。
static UIViewController *hg999_homeCanvasList(FQVShortVideoListPlayer *context, UIWindow **canvasWindow) {
    if (canvasWindow) *canvasWindow = nil;
    if (![NSThread isMainThread] || ![[HG999Config hg999_shared] hg999_isEnabled] ||
        !hg999_isVideoFullscreenEnabled() ||
        ![context isKindOfClass:objc_lookUpClass("FQVShortVideoListPlayer")] || context.isFullScreen) return nil;
    SSTabBarController *root = hg999_rootTabBarController();
    UIViewController *feed = hg999_selectedTabTopController(root);
    if (!root || hg999_rootNavigationHost(root) != root ||
        ![feed isKindOfClass:objc_lookUpClass("SSVideoSeriesFeedViewController")] ||
        root.presentedViewController || feed.presentedViewController) return nil;
    FQVShortVideoListViewController *list = context.viewController;
    if (![list isKindOfClass:objc_lookUpClass("FQVShortVideoListViewController")] ||
        list.listPlayer != context || list.presentedViewController) return nil;
    FQRJXCategoryListContainerView *container = ((SSVideoSeriesFeedViewController *)feed).containerView;
    UIViewController *selected = [container respondsToSelector:@selector(currentSelectedListViewController)]
        ? [container currentSelectedListViewController] : nil;
    UIViewController *selectedList = selected;
    if ([selected isKindOfClass:objc_lookUpClass("SSVideoFeedContainerViewController")]) {
        selectedList = ((SSVideoFeedContainerViewController *)selected).listViewController;
        if (list.parentViewController != selected) return nil;
    }
    if (selectedList != list) return nil;
    UIWindow *window = hg999_homeCanvasWindow(root);
    UIView *feedView = feed.viewIfLoaded;
    if (!window || !feedView || !CGAffineTransformIsIdentity(feedView.transform)) return nil;
    UIWindow *feedWindow = feedView.window;
    UIWindow *listWindow = list.viewIfLoaded.window;
    CGRect feedRect = CGRectZero;
    if (feedWindow) {
        if (feedWindow != window) return nil;
        feedRect = [feedView convertRect:feedView.bounds toView:window];
    }
    if (!hg999_homeCanvasViewportMatches(feedRect, window.bounds, feedWindow != nil,
                     feedWindow == window, listWindow != nil, listWindow == window)) return nil;
    if (canvasWindow) *canvasWindow = window;
    return list;
}

static void hg999_refreshPendingPlaceholderBinding(HG999PlayerRenderBinding *binding, BOOL leaving);

// 首次应用与首次恢复共用归属门；缺失的弱对象不能通过 nil==nil 降级认领。
static BOOL hg999_placeholderRecordMatchesBinding(HG999PlaceholderCanvasRecord *record,
                                                 HG999PlayerRenderBinding *binding) {
    if (!record || !binding || !record.list || !record.context || !record.window ||
        !record.renderer || !record.container || !record.handoffCell || !record.handoffModel ||
        !binding.homeBinding || record.player != binding.player ||
        record.context != binding.homeContext || record.list != binding.homeList ||
        record.window != binding.homeWindow || record.handoffCell != binding.owner ||
        record.handoffModel != binding.model || !hg999_playerRenderBindingMatches(binding) ||
        hg999_playerRenderBinding(binding.player) != binding ||
        hg999_playerRenderBinding(binding.owner) != binding) return NO;
    UIView *renderer = hg999_playerSurface(binding.player);
    UIView *container = hg999_playerContainer(binding.player);
    // getter 暂时为空不等于已换新对象：仍可按确切 binding 归还自己写的 cache，
    // frame 恢复另外核查非空对象和父链；一旦读到不同新对象则拒绝旧来源。
    return (!renderer || renderer == record.renderer) &&
        (!container || container == record.container);
}

// 未交接时必须仍是同一个原生占位 Context/模型和外层挂载，不能按旧缓存值猜所有权。
static BOOL hg999_placeholderRecordStillOwned(HG999PlaceholderCanvasRecord *record, BOOL handoff) {
    FQVPlayer *player = record.player;
    FQVShortVideoListPlayer *context = record.context;
    FQVShortVideoPlayerPlaceholderContext *placeholderContext = record.placeholderContext;
    if (!record || !player || !context || !record.list || !record.window || !record.placeholderModel ||
        !placeholderContext || context.viewController != record.list ||
        ((FQVShortVideoListViewController *)record.list).listPlayer != context ||
        context.playerPlaceholderComponent.listVCContext != (id)context ||
        context.playerPlaceholderComponent.placeholderContext != placeholderContext ||
        placeholderContext.placeholderPlayer != player ||
        placeholderContext.placeholderVideoDataModel != record.placeholderModel ||
        placeholderContext.invalidated || placeholderContext.didFinish ||
        hg999_playerRenderBinding(player) ||
        (!handoff && (player.superview != record.playerParent ||
            (record.hadPlayerParent && !record.playerParent))) ||
        (player.window && player.window != record.window) ||
        hg999_playerSurface(player) != record.renderer || !record.renderer ||
        hg999_playerContainer(player) != record.container || !record.container) return NO;
    return YES;
}

static UIViewController *hg999_placeholderCanvasList(FQVShortVideoListVCPlayerComponent *component,
                                      FQVShortVideoDataModel *model, FQVPlayer *player,
                                      UIWindow **canvasWindow) {
    if (canvasWindow) *canvasWindow = nil;
    FQVShortVideoListPlayer *context = (id)component.listVCContext;
    UIWindow *window = nil;
    UIViewController *list = hg999_homeCanvasList(context, &window);
    if (!list || context.playerComponent != component ||
        ![model isKindOfClass:objc_lookUpClass("FQVShortVideoDataModel")] ||
        model.isEpisodeModel || !hg999_videoModelIsPortrait(model) ||
        ![player isKindOfClass:objc_lookUpClass("FQVPlayer")] ||
        hg999_playerRenderBinding(player)) return nil;
    FQVShortVideoListPlayerPlaceholderComponent *placeholder = context.playerPlaceholderComponent;
    if (![placeholder isKindOfClass:objc_lookUpClass("FQVShortVideoListPlayerPlaceholderComponent")] ||
        placeholder.listVCContext != (id)context) return nil;
    FQVShortVideoPlayerPlaceholderContext *placeholderContext = placeholder.placeholderContext;
    if (![placeholderContext isKindOfClass:objc_lookUpClass("FQVShortVideoPlayerPlaceholderContext")] ||
        placeholderContext.placeholderPlayer != player ||
        placeholderContext.placeholderVideoDataModel != model ||
        placeholderContext.invalidated || placeholderContext.didFinish ||
        !hg999_playerRenderSelectorsAvailable(player)) return nil;
    if ((player.window && player.window != window) || player.layer.mask ||
        !CGAffineTransformIsIdentity(player.transform)) return nil;
    if (canvasWindow) *canvasWindow = window;
    return list;
}

// 原生消费者仍负责写缓存及布局；只在同一占位 player 的尺寸生产出口使用最终视口。
%hook FQVShortVideoListVCPlayerComponent
- (CGRect)videoPlayerViewFrameWithModel:(FQVShortVideoDataModel *)model
                          sourcePlayer:(FQVPlayer *)sourcePlayer inheritedOriginY:(id)originY {
    BOOL onMain = [NSThread isMainThread];
    id context = onMain ? self.listVCContext : nil;
    UIWindow *window = nil;
    UIViewController *list = onMain ? hg999_placeholderCanvasList(self, model, sourcePlayer, &window) : nil;
    CGRect viewport = window.bounds;
    CGRect original = %orig(model, sourcePlayer, originY);
    UIWindow *afterWindow = nil;
    if (!list || self.listVCContext != context || originY ||
        hg999_placeholderCanvasList(self, model, sourcePlayer, &afterWindow) != list ||
        afterWindow != window || !CGRectEqualToRect(window.bounds, viewport)) return original;
    CGRect target = hg999_homePlaceholderCanvasRect(original, viewport, window != nil);
    HG999PlaceholderCanvasRecord *record = objc_getAssociatedObject(sourcePlayer, &hg999_placeholderCanvasRecordKey);
    if (CGRectEqualToRect(target, original)) {
        // 原生已自行提供不同尺寸时放弃旧来源，不回放过时的原生基线。
        hg999_clearPlaceholderCanvasRecord(record);
        return original;
    }
    UIView *renderer = sourcePlayer.playerView;
    UIView *container = sourcePlayer.playerViewContainerView;
    if (!renderer || !container) return original;
    if (record && (record.context != context || record.list != list || record.renderer != renderer ||
                   record.container != container)) hg999_clearPlaceholderCanvasRecord(record);
    record = [HG999PlaceholderCanvasRecord new];
    record.player = sourcePlayer;
    record.placeholderContext = ((FQVShortVideoListPlayer *)context).playerPlaceholderComponent.placeholderContext;
    record.placeholderModel = model;
    record.playerParent = sourcePlayer.superview;
    record.hadPlayerParent = sourcePlayer.superview != nil;
    record.context = context;
    record.list = list;
    record.window = window;
    record.renderer = renderer;
    record.container = container;
    record.renderParent = renderer.superview;
    record.containerParent = container.superview;
    record.nativeRect = original;
    record.appliedRect = target;
    if (!hg999_placeholderCanvasRecords) {
        hg999_placeholderCanvasRecords = [NSHashTable weakObjectsHashTable];
        [[NSNotificationCenter defaultCenter] addObserverForName:HG999PreferencesChanged
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                hg999_refreshPlaceholderCanvasRecords(nil);
            }];
    }
    HG999PlaceholderCanvasRecord *old = objc_getAssociatedObject(sourcePlayer, &hg999_placeholderCanvasRecordKey);
    hg999_clearPlaceholderCanvasRecord(old);
    objc_setAssociatedObject(sourcePlayer, &hg999_placeholderCanvasRecordKey, record,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [hg999_placeholderCanvasRecords addObject:record];
    return target;
}
%end

// 正式 cell 接管前，关闭/真离页也撤销自己生产的矩形；外来写入和新 owner 一律不覆盖。
static void hg999_refreshPlaceholderCanvasRecords(UIViewController *leavingList) {
    if (![NSThread isMainThread]) return;
    for (HG999PlaceholderCanvasRecord *record in hg999_placeholderCanvasRecords.allObjects) {
        if (leavingList && record.list != leavingList) continue;
        FQVPlayer *player = record.player;
        if (!player || objc_getAssociatedObject(player, &hg999_placeholderCanvasRecordKey) != record) {
            hg999_clearPlaceholderCanvasRecord(record);
            continue;
        }
        UIWindow *window = nil;
        UIViewController *list = hg999_homeCanvasList(record.context, &window);
        HG999PlayerRenderBinding *binding = hg999_playerRenderBinding(player);
        if (binding) {
            if (!hg999_placeholderRecordMatchesBinding(record, binding)) {
                hg999_clearPlaceholderCanvasRecord(record);
            } else if (leavingList || list != record.list || window != record.window) {
                // 已进入正式绑定却尚无 surface 快照，关态通知也经唯一协调器退役。
                hg999_refreshPendingPlaceholderBinding(binding, leavingList != nil);
            }
            continue;
        }
        if (!hg999_placeholderRecordStillOwned(record, NO)) {
            hg999_clearPlaceholderCanvasRecord(record);
            continue;
        }
        if (!leavingList && record.list && record.context && record.window &&
            list == record.list && window == record.window) continue;
        hg999_clearPlaceholderCanvasRecord(record);
        [UIView performWithoutAnimation:^{
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            @try {
                HG999PlayerRects restored = {};
                restored.playerCache = hg999_originalPlayerRect(record.nativeRect, record.appliedRect, player.playerViewFrame);
                restored.containerCache = hg999_originalPlayerRect(record.nativeRect, record.appliedRect, player.containerViewFrame);
                hg999_writePlayerCaches(player, restored);
                if (player.playerViewContainerView == record.container && record.containerParent &&
                    record.container.superview == record.containerParent) {
                    hg999_restorePlayerRenderFrame(record.container, record.nativeRect, record.appliedRect);
                }
                if (player.playerView == record.renderer && record.renderParent &&
                    record.renderer.superview == record.renderParent) {
                    hg999_restorePlayerRenderFrame(record.renderer, record.nativeRect, record.appliedRect);
                }
                [player setNeedsLayout];
            } @finally {
                [CATransaction commit];
            }
        }];
    }
}

static UIImageView *hg999_episodeCorner(FQVShortVideoPlayerCellView *cell, BOOL right) {
    if (right) {
        return [cell respondsToSelector:@selector(rightBottomCorRadiusImageView)]
            ? cell.rightBottomCorRadiusImageView : nil;
    }
    return [cell respondsToSelector:@selector(leftBottomCorRadiusImageView)]
        ? cell.leftBottomCorRadiusImageView : nil;
}

static FQVShortVideoGradientLayerView *hg999_cellBottomGradient(
    FQVShortVideoPlayerCellView *cell) {
    FQVShortVideoVPlayerControlView *control = hg999_cellControls(cell);
    if (![control isKindOfClass:objc_lookUpClass("FQVShortVideoVPlayerControlView")] ||
        control.superview != cell || ![control respondsToSelector:@selector(bottomGradientView)]) {
        return nil;
    }
    FQVShortVideoGradientLayerView *view = control.bottomGradientView;
    return [view isKindOfClass:objc_lookUpClass("FQVShortVideoGradientLayerView")] &&
        view.superview == control && [view respondsToSelector:@selector(gradientLayer)] ? view : nil;
}

static void hg999_restoreEpisodeCorner(HG999EpisodeCorner *state, UIImageView *view) {
    if (state && view && view == state.view && view.superview == state.parent && view.alpha == 0.0) {
        view.alpha = state.nativeAlpha;
    }
}

static BOOL hg999_canRestoreEpisodeSurface(BOOL ownsBinding,
                                                   BOOL surfaceOnly,
                                                   BOOL sameRenderer,
                                                   BOOL sameSuperview) {
    return ownsBinding && surfaceOnly && sameRenderer && sameSuperview;
}

static void hg999_restoreEpisodeRenderGeometry(HG999PlayerRenderBinding *binding,
                                                     HG999PlayerRenderGeometry *state) {
    UIView *playerView = binding.player;
    UIView *renderView = hg999_playerSurface(playerView);
    BOOL ownsBinding = playerView &&
        hg999_playerRenderBinding(playerView) == binding;
    FQVShortVideoPlayerCellView *cell = (FQVShortVideoPlayerCellView *)binding.owner;
    if (cell && hg999_playerRenderBinding(cell) == binding) {
        [UIView performWithoutAnimation:^{
            // 只恢复 getter 仍指向、且还挂在这个 cell 下的装饰。
            UIImageView *left = hg999_episodeCorner(cell, NO);
            UIImageView *right = hg999_episodeCorner(cell, YES);
            if ([left isDescendantOfView:cell]) {
                hg999_restoreEpisodeCorner(state.leftCorner, left);
            }
            if ([right isDescendantOfView:cell]) {
                hg999_restoreEpisodeCorner(state.rightCorner, right);
            }
        }];
    }
    BOOL sameRenderer = renderView && renderView == state.renderView;
    BOOL sameSuperview = state.renderSuperview == playerView &&
        renderView.superview == state.renderSuperview;
    if (hg999_canRestoreEpisodeSurface(ownsBinding, state.surfaceOnly,
                                            sameRenderer, sameSuperview)) {
        hg999_restorePlayerRenderFrame(renderView, state.baseline.renderFrame,
                                         state.applied.renderFrame);
    }
}

static void hg999_restorePlayerRenderGeometry(HG999PlayerRenderBinding *binding) {
    hg999_clearBindingBottomGradient(binding);
    HG999PlayerRenderGeometry *state = binding.geometry;
    UIView *sourcePlayer = binding.player;
    HG999PlaceholderCanvasRecord *pending = sourcePlayer ? objc_getAssociatedObject(sourcePlayer, &hg999_placeholderCanvasRecordKey) : nil;
    if (!state && hg999_placeholderRecordMatchesBinding(pending, binding)) {
        // 若关闭恰好发生在正式绑定之后、首次 apply 之前，也必须接回尺寸来源。
        HG999PlayerRects current = {};
        FQVPlayer *player = (FQVPlayer *)sourcePlayer;
        current.playerCache = player.playerViewFrame;
        current.containerCache = player.containerViewFrame;
        current.containerFrame = hg999_playerContainer(player).frame;
        current.renderFrame = hg999_playerSurface(player).frame;
        current.playerViewFrame = player.frame;
        current.mediaContainerFrame = binding.mediaContainer.frame;
        state = [HG999PlayerRenderGeometry new];
        state.baseline = hg999_baselineFromPlaceholderCanvas(current, pending.nativeRect, pending.appliedRect,
            hg999_playerContainer(player) == pending.container && pending.container.superview == pending.containerParent,
            hg999_playerSurface(player) == pending.renderer && pending.renderer.superview == pending.renderParent);
        state.applied = current;
        state.containerView = hg999_playerContainer(player);
        state.containerSuperview = state.containerView.superview;
        state.renderView = hg999_playerSurface(player);
        state.renderSuperview = state.renderView.superview;
    }
    hg999_clearPlaceholderCanvasRecord(pending);
    binding.geometry = nil;
    UIView *owner = binding.owner;
    UIView *playerView = binding.player;
    if (!state) {
        return;
    }
    if (state.surfaceOnly) {
        hg999_restoreEpisodeRenderGeometry(binding, state);
        return;
    }
    if (!playerView || hg999_playerRenderBinding(playerView) != binding) {
        return;
    }

    // player 仍持有本 binding 时，先独立恢复仍等于插件写入值的缓存；
    // owner 已释放或媒体父视图变化时，跳过不再归属旧单元格的 UIView frame。
    if (hg999_playerCacheSelectorsAvailable(playerView)) {
        HG999PlayerRects restored = state.baseline;
        FQVPlayer *player = (FQVPlayer *)playerView;
        CGRect playerCache = player.playerViewFrame;
        CGRect containerCache = player.containerViewFrame;
        restored.playerCache = hg999_originalPlayerRect(
            state.baseline.playerCache, state.applied.playerCache, playerCache);
        restored.containerCache = hg999_originalPlayerRect(
            state.baseline.containerCache, state.applied.containerCache, containerCache);
        hg999_writePlayerCaches(player, restored);
    }
    if (!owner || hg999_playerRenderBinding(owner) != binding ||
        !hg999_playerRenderBindingMatches(binding)) {
        return;
    }
    hg999_restorePlayerRenderFrame(binding.mediaContainer, state.baseline.mediaContainerFrame,
                                     state.applied.mediaContainerFrame);
    if (!hg999_playerRenderBindingMatches(binding)) {
        return;
    }
    hg999_restorePlayerRenderFrame(playerView, state.baseline.playerViewFrame,
                                     state.applied.playerViewFrame);

    // 原生负责下一轮布局，不在恢复时强制布局一个可能已换绑的子树。
    if (!hg999_playerRenderBindingMatches(binding)) {
        return;
    }
    UIView *containerView = hg999_playerContainer(playerView);
    UIView *renderView = hg999_playerSurface(playerView);
    if (hg999_playerRenderSurfaceMatches(state, containerView, renderView)) {
        hg999_restorePlayerRenderFrame(containerView, state.baseline.containerFrame,
                                         state.applied.containerFrame);
        if (hg999_playerRenderBindingMatches(binding) &&
            hg999_playerRenderSurfaceMatches(state, containerView, renderView) &&
            hg999_playerSurface(playerView) == renderView) {
            hg999_restorePlayerRenderFrame(renderView, state.baseline.renderFrame,
                                             state.applied.renderFrame);
        }
    }
}

// 先解除双向归属，再尝试恢复；临时闸挡住恢复过程中旧 cell 或播放器引发的布局。
static void hg999_retirePlayerRenderBinding(HG999PlayerRenderBinding *binding,
                                                 BOOL keepRecyclingBinding) {
    if (!binding) {
        return;
    }
    UIView *owner = binding.owner;
    UIView *playerView = binding.player;
    BOOL ownsCell = owner && hg999_playerRenderBinding(owner) == binding;
    BOOL ownsPlayer = playerView && hg999_playerRenderBinding(playerView) == binding;
    binding.applying = YES;
    if (ownsCell) {
        objc_setAssociatedObject(owner, &hg999_playerRenderGuardKey, binding,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (ownsPlayer) {
        objc_setAssociatedObject(playerView, &hg999_playerRenderGuardKey, binding,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    @try {
        // 在撤销双向关联前恢复，恢复函数据此确认快照仍由原cell/player持有；
        // 若parent已改变，它仍能恢复自己写入的cache，但不会回放旧子树frame。
        if (ownsPlayer || (ownsCell && binding.geometry.surfaceOnly)) {
            hg999_restorePlayerRenderGeometry(binding);
        }
        if (!keepRecyclingBinding) {
            hg999_clearPlayerRenderBinding(binding);
        }
        if (keepRecyclingBinding) {
            binding.recycling = YES;
        }
    } @finally {
        binding.geometry = nil;
        if (!keepRecyclingBinding) {
            hg999_clearPlayerRenderBinding(binding);
        }
        if (ownsCell) {
            objc_setAssociatedObject(owner, &hg999_playerRenderGuardKey, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (ownsPlayer) {
            objc_setAssociatedObject(playerView, &hg999_playerRenderGuardKey, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        binding.applying = NO;
    }
}

static void hg999_applyBoundPlayerRenderGeometry(
    HG999PlayerRenderBinding *binding, BOOL playerLayoutCompleted) {
    UIView *cellView = binding.owner;
    UIView *mediaContainer = binding.mediaContainer;
    UIView *playerView = binding.player;
    if (!hg999_playerRenderBindingMatches(binding) ||
        !hg999_playerRenderSelectorsAvailable(playerView)) {
        return;
    }

    // owner/player 弱绑定已安装；surface 可能尚未出现，不能在这里丢掉晚布局通知。
    UIView *containerView = hg999_playerContainer(playerView);
    UIView *renderView = hg999_playerSurface(playerView);
    if (!containerView || !renderView) {
        return;
    }
    HG999PlayerRects current = {};
    if (!hg999_readPlayerRects((FQVPlayer *)playerView, mediaContainer, containerView,
                                   renderView, &current)) {
        return;
    }

    CGRect targetFrame = hg999_fullscreenRenderRect(cellView.bounds);
    HG999PlayerRects target = {};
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
    HG999PlayerRenderGeometry *state = binding.geometry;
    HG999PlaceholderCanvasRecord *sourceRecord = objc_getAssociatedObject(playerView, &hg999_placeholderCanvasRecordKey);
    if (sourceRecord && !hg999_placeholderRecordMatchesBinding(sourceRecord, binding)) {
        // 不将前一占位 player 的来源带给另一个页面或新的渲染对象。
        hg999_clearPlaceholderCanvasRecord(sourceRecord);
        sourceRecord = nil;
    }
    if (!needsChange && !state && !sourceRecord) {
        return;
    }

    if (!state) {
        state = [HG999PlayerRenderGeometry new];
        state.baseline = sourceRecord ? hg999_baselineFromPlaceholderCanvas(current,
            sourceRecord.nativeRect, sourceRecord.appliedRect,
            containerView.superview == sourceRecord.containerParent,
            renderView.superview == sourceRecord.renderParent) : current;
        state.applied = current;
    } else {
        // 每轮先吸收原生晚写；之后只恢复插件确实改写且仍由插件拥有的矩形。
        state.baseline.playerCache = hg999_originalPlayerRect(
            state.baseline.playerCache, state.applied.playerCache, current.playerCache);
        state.baseline.containerCache = hg999_originalPlayerRect(
            state.baseline.containerCache, state.applied.containerCache, current.containerCache);
        state.baseline.mediaContainerFrame = hg999_originalPlayerRect(
            state.baseline.mediaContainerFrame, state.applied.mediaContainerFrame,
            current.mediaContainerFrame);
        state.baseline.playerViewFrame = hg999_originalPlayerRect(
            state.baseline.playerViewFrame, state.applied.playerViewFrame, current.playerViewFrame);
        if (containerView != state.containerView ||
            containerView.superview != state.containerSuperview) {
            state.baseline.containerFrame = current.containerFrame;
        } else {
            state.baseline.containerFrame = hg999_originalPlayerRect(
                state.baseline.containerFrame, state.applied.containerFrame, current.containerFrame);
        }
        if (renderView != state.renderView || renderView.superview != state.renderSuperview) {
            state.baseline.renderFrame = current.renderFrame;
        } else {
            state.baseline.renderFrame = hg999_originalPlayerRect(
                state.baseline.renderFrame, state.applied.renderFrame, current.renderFrame);
        }
    }
    state.containerView = containerView;
    state.containerSuperview = containerView.superview;
    state.renderView = renderView;
    state.renderSuperview = renderView.superview;
    binding.geometry = state;
    hg999_clearPlaceholderCanvasRecord(sourceRecord);

    if (!needsChange) {
        return;
    }

    // 先发布弱闸，避免 setter、updatePlayerLayout 或 UIKit 回调重入时创建第二份快照。
    mediaContainer.frame = cellView.bounds;
    playerView.frame = mediaContainer.bounds;
    hg999_writePlayerCaches((FQVPlayer *)playerView, target);
    // cell事件需要先通知原生FQVPlayer；post-layout事件已执行过%orig，
    // 此时再调用会重复进入同一原生布局链，且其后帧写入更难形成闭合顺序。
    if (!playerLayoutCompleted) {
        [(FQVPlayer *)playerView updatePlayerLayout];
    }
    if (!hg999_playerRenderBindingMatches(binding) ||
        hg999_playerContainer(playerView) != containerView ||
        hg999_playerSurface(playerView) != renderView) {
        return;
    }
    containerView.frame = targetFrame;
    [containerView setNeedsLayout];
    [containerView layoutIfNeeded];
    if (hg999_playerRenderBindingMatches(binding) &&
        hg999_playerSurface(playerView) == renderView) {
        [renderView setNeedsLayout];
        [renderView layoutIfNeeded];
    }

    // 原生 updatePlayerLayout/layoutSubviews 可能重设私有 renderer frame；
    // 仅当 frame 仍是本轮原生基线或插件上次值时，才将实际视频面同步到竖屏 cell 的 bounds。
    CGRect currentRenderFrame = renderView.frame;
    BOOL rendererFrameOwned =
        CGRectEqualToRect(currentRenderFrame, state.baseline.renderFrame) ||
        CGRectEqualToRect(currentRenderFrame, state.applied.renderFrame);
    if (rendererFrameOwned &&
        !CGRectEqualToRect(currentRenderFrame, targetFrame) &&
        hg999_playerRenderBindingMatches(binding) &&
        hg999_playerSurface(playerView) == renderView) {
        renderView.frame = targetFrame;
        [renderView setNeedsLayout];
        [renderView layoutIfNeeded];
    }

    HG999PlayerRects applied = {};
    if (hg999_playerRenderBindingMatches(binding) &&
        hg999_playerContainer(playerView) == containerView &&
        hg999_playerSurface(playerView) == renderView &&
        hg999_readPlayerRects((FQVPlayer *)playerView, mediaContainer, containerView, renderView, &applied)) {
        state.applied = applied;
    }
}

// 分集只允许当前导航页中的原生竖屏 episode；预加载或已退出的 cell 不写画面。
static BOOL hg999_isActiveEpisodeCell(UIView *cellView) {
    if (!cellView.window || ![[HG999Config hg999_shared] hg999_isEnabled] ||
        !hg999_isVideoFullscreenEnabled()) {
        return NO;
    }
    // 原生导航和当前分集模型决定归属，控件可能尚未装好或使用不同样式。
    SSTabBarController *root = hg999_rootTabBarController();
    UIViewController *list = hg999_rootNavigationHost(root);
    Class listClass = objc_getClass("FQVShortVideoListViewController");
    if (!listClass || ![list isKindOfClass:listClass] ||
        cellView.window != list.viewIfLoaded.window ||
        ![cellView isDescendantOfView:list.view]) {
        return NO;
    }
    FQVShortVideoPlayerCellView *cell = (FQVShortVideoPlayerCellView *)cellView;
    id context = [cell respondsToSelector:@selector(listVCContext)] ? cell.listVCContext : nil;
    FQVShortVideoListPlayer *listPlayer = hg999_listPlayerForController(list);
    FQVShortVideoDataModel *model = [cell respondsToSelector:@selector(model)] ? cell.model : nil;
    return context && context == listPlayer &&
        [model isKindOfClass:objc_lookUpClass("FQVShortVideoDataModel")] &&
        [model respondsToSelector:@selector(isEpisodeModel)] && [model isEpisodeModel] &&
        [listPlayer respondsToSelector:@selector(currentVideoDataModel)] &&
        model == listPlayer.currentVideoDataModel &&
        [listPlayer respondsToSelector:@selector(isFullScreen)] && ![listPlayer isFullScreen] &&
        hg999_videoModelIsPortrait(model);
}

// 分集原生外层已铺到页底；只填补视频面末端的留空，不改变原点或宽度。
static CGRect hg999_episodeSurfaceRect(CGRect native, CGRect viewport) {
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

static BOOL hg999_episodeCornerAtOldEdge(CGRect box, CGRect native, BOOL right) {
    return box.size.width > 0.0 && box.size.height > 0.0 &&
        box.size.width < native.size.width && box.size.height < native.size.height &&
        fabs(CGRectGetMaxY(box) - CGRectGetMaxY(native)) <= 0.5 &&
        fabs((box.origin.x - native.origin.x) +
             (right ? box.size.width - native.size.width : 0.0)) <= 0.5;
}

static BOOL hg999_bottomGradientAtOldEdge(CGRect box, CGRect native, CGRect target) {
    return box.size.height > 0.0 && CGRectGetMaxY(target) > CGRectGetMaxY(native) + 0.5 &&
        fabs(box.origin.x - native.origin.x) <= 0.5 && fabs(box.size.width - native.size.width) <= 0.5 &&
        fabs(CGRectGetMaxY(box) - CGRectGetMaxY(native)) <= 0.5;
}

static HG999EpisodeCorner *hg999_reconcileEpisodeCorner(
    HG999EpisodeCorner *state, UIImageView *view, UIView *player, CGRect native, BOOL right) {
    if (![view isKindOfClass:[UIImageView class]] || view.userInteractionEnabled ||
        ![view isDescendantOfView:player] || !hg999_episodeCornerAtOldEdge(
            [view convertRect:view.bounds toView:player], native, right)) {
        hg999_restoreEpisodeCorner(state, view);
        return nil;
    }
    if (state.view != view || state.parent != view.superview) {
        state = nil;
    }
    if (view.alpha > 0.0) {
        state = state ?: [HG999EpisodeCorner new];
        state.view = view;
        state.parent = view.superview;
        state.nativeAlpha = view.alpha;
        view.alpha = 0.0;
    }
    return state;
}

static HG999BottomGradientFade *hg999_reconcileBottomGradientFade(
    HG999BottomGradientFade *state, FQVShortVideoGradientLayerView *view,
    UIView *coordinateView, CGRect native, CGRect target) {
    CAGradientLayer *layer = view.gradientLayer;
    if (![layer isKindOfClass:[CAGradientLayer class]] || layer != view.layer ||
        !hg999_bottomGradientAtOldEdge([view convertRect:view.bounds toView:coordinateView], native, target)) {
        hg999_restoreBottomGradientFade(state);
        return nil;
    }
    CAGradientLayer *mask = state.fadeMask;
    if (state.layer != layer || !mask || layer.mask != mask) {
        hg999_restoreBottomGradientFade(state);
        if (layer.mask) return nil;
        mask = [CAGradientLayer layer];
        id opaque = (__bridge id)[UIColor blackColor].CGColor;
        id clear = (__bridge id)[UIColor clearColor].CGColor;
        mask.colors = @[opaque, opaque, clear];
        mask.locations = @[@0.0, @0.82, @1.0];
        mask.startPoint = (CGPoint){0.5, 0.0};
        mask.endPoint = (CGPoint){0.5, 1.0};
        state = [HG999BottomGradientFade new];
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

static void hg999_applyEpisodeRenderGeometry(HG999PlayerRenderBinding *binding) {
    UIView *cellView = binding.owner;
    UIView *playerView = binding.player;
    UIView *renderView = hg999_playerSurface(playerView);
    Class renderClass = objc_getClass("TTPlayerView");
    if (!hg999_playerRenderBindingMatches(binding) || !renderClass ||
        ![renderView isKindOfClass:renderClass] || renderView.superview != playerView ||
        renderView.layer.mask || playerView.layer.mask ||
        !CGAffineTransformIsIdentity(renderView.transform) ||
        !CGAffineTransformIsIdentity(playerView.transform) ||
        !CGRectEqualToRect([cellView convertRect:cellView.bounds toView:playerView], playerView.bounds)) {
        hg999_restorePlayerRenderGeometry(binding);
        return;
    }
    HG999PlayerRenderGeometry *state = binding.geometry;
    if (state && (state.renderView != renderView || state.renderSuperview != playerView)) {
        hg999_restorePlayerRenderGeometry(binding);
        state = nil;
    }
    CGRect current = renderView.frame;
    CGRect baseline = state ? hg999_originalPlayerRect(state.baseline.renderFrame,
                                    state.applied.renderFrame, current) : current;
    CGRect target = hg999_episodeSurfaceRect(baseline, playerView.bounds);
    if (CGRectEqualToRect(baseline, target)) {
        hg999_restorePlayerRenderGeometry(binding);
        return;
    }
    if (!state) {
        state = [HG999PlayerRenderGeometry new];
        state.surfaceOnly = YES;
        state.renderView = renderView;
        state.renderSuperview = playerView;
        binding.geometry = state;
    }
    HG999PlayerRects saved = state.baseline;
    HG999PlayerRects written = state.applied;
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
        state.leftCorner = hg999_reconcileEpisodeCorner(state.leftCorner,
            hg999_episodeCorner(cell, NO), playerView, baseline, NO);
        state.rightCorner = hg999_reconcileEpisodeCorner(state.rightCorner,
            hg999_episodeCorner(cell, YES), playerView, baseline, YES);
        binding.bottomGradientFade = hg999_reconcileBottomGradientFade(binding.bottomGradientFade,
            hg999_cellBottomGradient(cell), playerView, baseline, target);
    }];
}

// 可见数组可以已包含正在绑定的首卡外层；“没有其它卡”不是“数组为空”。
static BOOL hg999_homeVisibleOwnerAllowed(NSUInteger count, BOOL sameModel,
                                         BOOL sameCollection, BOOL samePath, BOOL coversCenter) {
    return count == 0 || (count == 1 && sameModel && sameCollection && samePath && coversCenter);
}

static BOOL hg999_homeOuterVisibilityMatches(UICollectionView *collection,
                                              FQVShortVideoDataModel *model) {
    NSArray<UICollectionViewCell *> *visible = collection.visibleCells;
    if (visible.count != 1) {
        return hg999_homeVisibleOwnerAllowed(visible.count, NO, NO, NO, NO);
    }
    UICollectionViewCell *candidate = visible.firstObject;
    if (![candidate isKindOfClass:objc_lookUpClass("FQVShortVideoCell")]) return NO;
    FQVShortVideoCell *outer = (FQVShortVideoCell *)candidate;
    NSIndexPath *path = [collection indexPathForCell:outer];
    IGListAdapter *adapter = (IGListAdapter *)collection.dataSource;
    CGPoint center = CGPointMake(CGRectGetMidX(collection.bounds), CGRectGetMidY(collection.bounds));
    return hg999_homeVisibleOwnerAllowed(visible.count, outer.model == model,
        outer.superview == collection && outer.window == collection.window &&
            !outer.hidden && outer.alpha > 0.01,
        path && path.section == [adapter sectionForObject:model] && path.item == 0,
        CGRectContainsPoint(outer.frame, center));
}

// 新绑定要求稳定可见归属；保留既有绑定时，不把 UIKit 更新中的临时可见列表当退出。
static UIViewController *hg999_homeBindingListForCell(FQVShortVideoPlayerCellView *cell,
                                                      FQVShortVideoDataModel *model,
                                                      BOOL newBinding) {
    if (![NSThread isMainThread] || ![[HG999Config hg999_shared] hg999_isEnabled] ||
        !hg999_isVideoFullscreenEnabled() || !cell ||
        objc_getAssociatedObject(cell, &hg999_recyclingPlayerCellKey) ||
        ![model isKindOfClass:objc_lookUpClass("FQVShortVideoDataModel")] ||
        cell.model != model || model.cellView != cell || model.isEpisodeModel ||
        !hg999_videoModelIsPortrait(model) || cell.hidden || cell.alpha <= 0.01 ||
        !CGAffineTransformIsIdentity(cell.transform) || cell.layer.mask) return nil;
    SSTabBarController *root = hg999_rootTabBarController();
    UIViewController *feed = hg999_homePortraitFeedController();
    if (!root || !feed || hg999_rootNavigationHost(root) != root ||
        hg999_selectedTabTopController(root) != feed ||
        root.presentedViewController || feed.presentedViewController) return nil;
    UIViewController *list = hg999_findActiveHomeFeedListController(feed);
    FQVShortVideoListPlayer *context = hg999_listPlayerForController(list);
    UICollectionView *collection = hg999_videoCollectionForList(list);
    UIWindow *window = list.viewIfLoaded.window;
    if (!window || feed.viewIfLoaded.window != window || !context ||
        cell.listVCContext != (id)context || context.isFullScreen || !collection ||
        collection.window != window || collection.hidden || collection.alpha <= 0.01 ||
        (cell.window && cell.window != window) || list.presentedViewController ||
        !hg999_videoSizeIsPortrait(cell.bounds.size.width, cell.bounds.size.height) ||
        !CGRectEqualToRect(cell.bounds, hg999_fullscreenRenderRect(collection.bounds)) ||
        !CGSizeEqualToSize(collection.bounds.size, list.viewIfLoaded.bounds.size)) return nil;
    IGListAdapter *adapter = (IGListAdapter *)collection.dataSource;
    if (![adapter isKindOfClass:objc_lookUpClass("IGListAdapter")] ||
        adapter.collectionView != collection || adapter.viewController != list ||
        ![adapter respondsToSelector:@selector(sectionForObject:)] ||
        ![adapter respondsToSelector:@selector(objectAtSection:)]) return nil;
    long long section = [adapter sectionForObject:model];
    if (section < 0 || section >= [collection numberOfSections] ||
        [adapter objectAtSection:section] != model ||
        [collection numberOfItemsInSection:section] != 1) return nil;
    FQVShortVideoDataModel *current = context.currentVideoDataModel;
    if (current && current != model) return nil;
    if (!current && (section != 0 || fabs(collection.contentOffset.x) > 0.5 ||
                    fabs(collection.contentOffset.y) > 0.5)) return nil;
    if (newBinding && (![adapter respondsToSelector:@selector(isInUpdateBlock)] ||
        adapter.isInUpdateBlock || collection.isDragging || collection.isDecelerating ||
        collection.isTracking || !hg999_homeOuterVisibilityMatches(collection, model))) return nil;
    return list;
}

static UIViewController *hg999_scopedHomeListForCell(UIView *cellView) {
    if (![NSThread isMainThread]) return nil;
    HG999HomeBindingScope *scope = hg999_activeHomeBindingScope;
    if (!scope || scope.cell != cellView) return nil;
    FQVShortVideoPlayerCellView *cell = scope.cell;
    if (!scope.model || !scope.player || !scope.media || !scope.list ||
        cell.model != scope.model || cell.vPlayer != scope.player ||
        cell.playerSuperView != scope.media ||
        !hg999_playerBelongsToCell(cell, scope.media, scope.player) ||
        hg999_homeBindingListForCell(cell, scope.model, YES) != scope.list) return nil;
    return scope.list;
}

static UIViewController *hg999_fullscreenHomeListForCell(UIView *cellView) {
    if (![[HG999Config hg999_shared] hg999_isEnabled] ||
        !hg999_isVideoFullscreenEnabled()) {
        return nil;
    }
    UIViewController *listController = hg999_findActiveHomeFeedListController(
        hg999_homePortraitFeedController());
    if (listController.isViewLoaded && [cellView isDescendantOfView:listController.view]) {
        return listController;
    }
    return hg999_scopedHomeListForCell(cellView);
}

static BOOL hg999_preserveDetachedHomeBinding(HG999PlayerRenderBinding *binding) {
    FQVShortVideoPlayerCellView *owner = (FQVShortVideoPlayerCellView *)binding.owner;
    UICollectionView *collection = binding.homeCollection;
    return owner && !owner.window &&
        (!owner.superview || [owner isDescendantOfView:collection]) &&
        binding.geometry && !binding.geometry.surfaceOnly &&
        binding.homeList && binding.homeContext && collection && binding.homeWindow &&
        binding.model && hg999_playerRenderBindingMatches(binding) &&
        hg999_playerRenderSurfaceMatches(binding.geometry,
            hg999_playerContainer(binding.player), hg999_playerSurface(binding.player)) &&
        hg999_homeBindingListForCell(owner, binding.model, NO) == binding.homeList &&
        owner.listVCContext == (id)binding.homeContext &&
        binding.homeContext.collectionView == collection &&
        binding.homeContext.viewController == binding.homeList &&
        collection.window == binding.homeWindow;
}

// currentModel 尚未发布时，仅允许静止列表的唯一中心卡片；已有当前模型必须匹配。
static BOOL hg999_homeFirstFrameModelAllowed(BOOL hasCurrent, BOOL matchesCurrent,
                                            BOOL scrollIdle, BOOL uniquelyVisible) {
    return scrollIdle && uniquelyVisible && (!hasCurrent || matchesCurrent);
}

static BOOL hg999_isMountedHomeFirstFrameCell(UIView *cellView) {
    if (![NSThread isMainThread] || !cellView.window || cellView.hidden ||
        cellView.alpha <= 0.01 ||
        objc_getAssociatedObject(cellView, &hg999_recyclingPlayerCellKey)) return NO;
    UIViewController *list = hg999_fullscreenHomeListForCell(cellView);
    FQVShortVideoListPlayer *listPlayer = hg999_listPlayerForController(list);
    UICollectionView *collection = hg999_videoCollectionForList(list);
    FQVShortVideoPlayerCellView *cell = (FQVShortVideoPlayerCellView *)cellView;
    FQVShortVideoDataModel *model = cell.model;
    Class modelClass = objc_lookUpClass("FQVShortVideoDataModel");
    if (!modelClass || ![model isKindOfClass:modelClass] || model.isEpisodeModel ||
        model.cellView != cell || cell.listVCContext != listPlayer ||
        !listPlayer || listPlayer.isFullScreen || !collection ||
        collection.hidden || collection.alpha <= 0.01 ||
        list.viewIfLoaded.window != cellView.window || collection.window != cellView.window ||
        ![cellView isDescendantOfView:collection] ||
        !hg999_videoPlayerCellIsPortrait(cellView)) return NO;

    Class outerClass = objc_lookUpClass("FQVShortVideoCell");
    FQVShortVideoCell *outer = nil;
    for (UIView *ancestor = cellView.superview; ancestor && ancestor != collection;
         ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:outerClass]) {
            outer = (FQVShortVideoCell *)ancestor;
            break;
        }
    }
    if (!outer || outer.superview != collection || outer.model != model ||
        outer.hidden || outer.alpha <= 0.01) return NO;
    CGPoint center = CGPointMake(CGRectGetMidX(collection.bounds), CGRectGetMidY(collection.bounds));
    if (!CGRectContainsPoint(outer.frame, center)) return NO;
    NSUInteger centeredCount = 0;
    BOOL containsOwner = NO;
    for (UICollectionViewCell *visible in collection.visibleCells) {
        if (!visible.hidden && visible.alpha > 0.01 && CGRectContainsPoint(visible.frame, center)) {
            centeredCount++;
            if (visible == outer) containsOwner = YES;
        }
    }
    FQVShortVideoDataModel *current = listPlayer.currentVideoDataModel;
    BOOL scrollIdle = !collection.isDragging && !collection.isDecelerating && !collection.isTracking;
    return hg999_homeFirstFrameModelAllowed(current != nil, current == model, scrollIdle,
                                            containsOwner && centeredCount == 1);
}

// 播放器先布局时沿真实挂载树补齐 owner；分集沿用原条件，首页使用严格首卡身份。
static UIView *hg999_mountedRenderCellForPlayer(UIView *playerView) {
    UIWindow *window = playerView.window;
    Class cellClass = objc_getClass("FQVShortVideoPlayerCellView");
    if (!window || !cellClass) return nil;
    UIView *mediaContainer = playerView.superview;
    for (UIView *ancestor = mediaContainer.superview; ancestor && ancestor != window;
         ancestor = ancestor.superview) {
        if ([ancestor isKindOfClass:cellClass]) {
            return hg999_cellPlayer(ancestor) == playerView &&
                hg999_cellMediaContainer(ancestor) == mediaContainer &&
                (hg999_isActiveEpisodeCell(ancestor) ||
                 hg999_isMountedHomeFirstFrameCell(ancestor)) ? ancestor : nil;
        }
    }
    return nil;
}

static void hg999_reconcileHomeBottomGradient(HG999PlayerRenderBinding *binding) {
    if (!binding || binding.recycling || binding.geometry.surfaceOnly) return;
    UIView *cellView = binding.owner;
    UIView *player = binding.player;
    UIWindow *window = cellView.window;
    if (!window || hg999_playerRenderBinding(cellView) != binding ||
        hg999_playerRenderBinding(binding.player) != binding ||
        !hg999_playerRenderBindingMatches(binding)) {
        hg999_clearBindingBottomGradient(binding);
        return;
    }

    UIViewController *list = hg999_fullscreenHomeListForCell(cellView);
    CGFloat nativeHeight = hg999_savedNativeViewportHeight(list);
    CGRect viewport = cellView.bounds;
    if (!list || !isfinite(nativeHeight) || nativeHeight <= 0.0 ||
        viewport.size.height <= nativeHeight + 0.5 ||
        !hg999_videoPlayerCellIsPortrait(cellView)) {
        hg999_clearBindingBottomGradient(binding);
        return;
    }

    UIView *renderer = hg999_playerSurface(player);
    Class rendererClass = objc_lookUpClass("TTPlayerView");
    if (!rendererClass || ![renderer isKindOfClass:rendererClass] ||
        renderer.superview != player || renderer.window != window ||
        renderer.hidden || player.hidden || renderer.alpha <= 0.01 || player.alpha <= 0.01 ||
        renderer.layer.mask || player.layer.mask ||
        !CGAffineTransformIsIdentity(renderer.transform) ||
        !CGAffineTransformIsIdentity(player.transform)) {
        hg999_clearBindingBottomGradient(binding);
        return;
    }

    // 覆盖视口的是实际 TTPlayerView，而不是底部仍停在原生高度的控件根。
    CGRect video = [renderer convertRect:renderer.bounds toView:cellView];
    FQVShortVideoGradientLayerView *shade = hg999_cellBottomGradient(
        (FQVShortVideoPlayerCellView *)cellView);
    if (!CGRectEqualToRect(video, viewport) || shade.window != window || shade.hidden) {
        hg999_clearBindingBottomGradient(binding);
        return;
    }

    CGRect native = viewport;
    native.size.height = nativeHeight;
    binding.bottomGradientFade = hg999_reconcileBottomGradientFade(
        binding.bottomGradientFade, shade, cellView, native, video);
}

// cell布局与原生播放器晚布局均从此处决策；仅几何确实改变时才创建快照。
static HG999PlayerRenderAction hg999_coordinateCellPlayerRender(UIView *cellView, BOOL forceRestore,
                                                 BOOL playerLayoutCompleted) {
    if (!cellView || (!forceRestore && objc_getAssociatedObject(cellView, &hg999_recyclingPlayerCellKey))) {
        return HG999PlayerRenderActionIgnore;
    }
    UIView *playerView = hg999_cellPlayer(cellView);
    UIView *mediaContainer = hg999_cellMediaContainer(cellView);
    HG999PlayerRenderBinding *binding = hg999_playerRenderBinding(cellView);
    HG999PlayerRenderBinding *playerBinding = hg999_playerRenderBinding(playerView);
    HG999PlayerRenderBinding *guard = hg999_playerRenderGuard(cellView);
    if (!guard) {
        guard = hg999_playerRenderGuard(playerView);
    }
    BOOL episode = !forceRestore && hg999_isActiveEpisodeCell(cellView);
    UIViewController *homeList = forceRestore ? nil : hg999_fullscreenHomeListForCell(cellView);
    BOOL active = !forceRestore && (episode || (homeList &&
        hg999_videoPlayerCellIsPortrait(cellView)));
    BOOL bindingIsCurrent = binding && binding.owner == cellView &&
        binding.player == playerView && binding.mediaContainer == mediaContainer &&
        hg999_playerRenderBindingMatches(binding);
    if (hg999_playerRenderAction(active, bindingIsCurrent,
            binding.applying || guard.applying, binding.recycling || guard.recycling, NO) ==
        HG999PlayerRenderActionIgnore) {
        return HG999PlayerRenderActionIgnore;
    }

    BOOL validPair = hg999_playerBelongsToCell(cellView, mediaContainer, playerView);
    if (binding && !bindingIsCurrent) {
        hg999_retirePlayerRenderBinding(binding, NO);
        binding = nil;
    }
    if (playerBinding && playerBinding != binding) {
        // 只有当前活动且真实挂接此 player 的 cell 才能接管它。
        // 已回收的旧 cell 即使仍保留同一 vPlayer 指针，也不能清除新 owner 的关联或快照。
        if (active && validPair) {
            hg999_retirePlayerRenderBinding(playerBinding, NO);
            binding = nil;
        }
    }
    if (active && validPair && !binding) {
        // 必须早于 surface getter：playerView 首次布局时渲染子树可能仍为 nil。
        binding = hg999_bindPlayerRender(cellView, mediaContainer, playerView);
        if (!episode && homeList) {
            binding.homeBinding = YES;
            binding.homeList = homeList;
            binding.homeContext = hg999_listPlayerForController(homeList);
            binding.homeCollection = hg999_videoCollectionForList(homeList);
            binding.homeWindow = homeList.viewIfLoaded.window;
        }
    }

    bindingIsCurrent = binding && binding.owner == cellView &&
        binding.player == playerView && binding.mediaContainer == mediaContainer &&
        hg999_playerRenderBindingMatches(binding);
    BOOL recycling = binding.recycling;
    BOOL transientHomeDetach = !forceRestore && bindingIsCurrent &&
        hg999_preserveDetachedHomeBinding(binding);
    HG999PlayerRenderAction action = hg999_playerRenderAction(
        active, bindingIsCurrent, binding.applying, recycling, transientHomeDetach);
    if (action == HG999PlayerRenderActionPreserve) {
        if (!hg999_detachedHomeBindings) {
            hg999_detachedHomeBindings = [NSHashTable weakObjectsHashTable];
            // 外部偏好变化和主开关关闭也回收离窗绑定；观察者不捕获旧视图。
            [[NSNotificationCenter defaultCenter] addObserverForName:HG999PreferencesChanged
                object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                    hg999_refreshDetachedHomeBindings(nil);
                }];
        }
        [hg999_detachedHomeBindings addObject:binding];
    } else if (binding) {
        [hg999_detachedHomeBindings removeObject:binding];
    }
    if (action == HG999PlayerRenderActionIgnore || action == HG999PlayerRenderActionPreserve) {
        return action;
    }
    if (action == HG999PlayerRenderActionRestore) {
        if (binding) {
            hg999_retirePlayerRenderBinding(binding, forceRestore);
        }
        return action;
    }

    HG999PlayerRenderBinding *currentGuard = hg999_playerRenderGuard(cellView);
    if (currentGuard && currentGuard != binding) {
        return HG999PlayerRenderActionIgnore;
    }
    binding.applying = YES;
    objc_setAssociatedObject(cellView, &hg999_playerRenderGuardKey, binding,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(playerView, &hg999_playerRenderGuardKey, binding,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        if (binding.geometry && binding.geometry.surfaceOnly != episode) {
            hg999_restorePlayerRenderGeometry(binding);
        }
        if (episode) {
            hg999_applyEpisodeRenderGeometry(binding);
        } else {
            hg999_applyBoundPlayerRenderGeometry(binding, playerLayoutCompleted);
            if (playerLayoutCompleted) hg999_reconcileHomeBottomGradient(binding);
        }
    } @finally {
        if (hg999_playerRenderGuard(cellView) == binding) {
            objc_setAssociatedObject(cellView, &hg999_playerRenderGuardKey, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (hg999_playerRenderGuard(playerView) == binding) {
            objc_setAssociatedObject(playerView, &hg999_playerRenderGuardKey, nil,
                                     OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        binding.applying = NO;
    }
    return HG999PlayerRenderActionApply;
}

static void hg999_refreshPendingPlaceholderBinding(HG999PlayerRenderBinding *binding, BOOL leaving) {
    if (binding.applying || binding.recycling) return;
    UIView *owner = binding.owner;
    if (!owner || !hg999_playerRenderBindingMatches(binding) ||
        hg999_playerRenderBinding(owner) != binding) return;
    // 开关关闭自然判 Restore；真离页使用原有 forceRestore，均不新增尺寸写者。
    [UIView performWithoutAnimation:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        @try {
            hg999_coordinateCellPlayerRender(owner, leaving, NO);
        } @finally {
            [CATransaction commit];
        }
    }];
}

// 原生绑定完成后沿真实 cell/player 归属协调，不接管封面或播放时机。
static void hg999_prepareHomeBoundPlayer(FQVShortVideoPlayerCellView *cell,
                                            FQVShortVideoDataModel *model, FQVPlayer *player,
                                            UIViewController *expectedList) {
    if (!expectedList || !player || cell.model != model || model.cellView != cell ||
        hg999_cellPlayer(cell) != player ||
        hg999_homeBindingListForCell(cell, model, YES) != expectedList) return;
    UIView *media = hg999_cellMediaContainer(cell);
    if (!media || !hg999_playerBelongsToCell(cell, media, player) ||
        hg999_playerRenderGuard(cell).applying || hg999_playerRenderGuard(player).applying) return;
    HG999HomeBindingScope *scope = [HG999HomeBindingScope new];
    scope.cell = cell;
    scope.model = model;
    scope.list = expectedList;
    scope.player = player;
    scope.media = media;
    [UIView performWithoutAnimation:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        HG999HomeBindingScope *previous = hg999_activeHomeBindingScope;
        hg999_activeHomeBindingScope = scope;
        @try {
            // 复用原生缓存、容器和 renderer 的唯一写者及原生尺寸快照。
            hg999_coordinateCellPlayerRender(cell, NO, NO);
        } @finally {
            hg999_activeHomeBindingScope = previous;
            [CATransaction commit];
        }
    }];
}

// 首帧可显示前后只补齐同一当前卡片的画面；沿用已有快照和恢复，不触碰播放状态。
static void hg999_prepareHomeFirstFrame(FQVShortVideoPlayerCellView *cell,
                                        FQVShortVideoDataModel *model,
                                        FQVPlayer *player, TTVideoEngine *engine) {
    if (![NSThread isMainThread] || !cell || !model || !player || !engine ||
        cell.model != model || model.cellView != cell ||
        hg999_cellPlayer(cell) != player || player.videoEngine != engine ||
        hg999_mountedRenderCellForPlayer(player) != cell ||
        !hg999_isMountedHomeFirstFrameCell(cell)) return;
    [UIView performWithoutAnimation:^{
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        @try {
            hg999_coordinateCellPlayerRender(cell, NO, YES);
        } @finally {
            [CATransaction commit];
        }
    }];
}

// 原生 FQVPlayer 最后一次 frame 写入完成后，让同一 cell renderer 重新协调。
%hook FQVPlayer

- (void)layoutSubviews {
    %orig;
    UIView *playerView = (UIView *)self;
    HG999PlayerRenderBinding *guard = hg999_playerRenderGuard(playerView);
    HG999PlayerRenderBinding *binding = hg999_playerRenderBinding(playerView);
    if (guard.applying || guard.recycling || binding.applying || binding.recycling ||
        (binding && binding.player != playerView)) {
        return;
    }
    UIView *owner = hg999_playerRenderBindingMatches(binding) ? binding.owner : nil;
    if (!owner) {
        // 换绑时不能用旧 owner 驱动其已经换掉的播放器。
        owner = hg999_mountedRenderCellForPlayer(playerView);
    }
    if (owner) {
        hg999_coordinateCellPlayerRender(owner, NO, YES);
    }
}

- (void)videoEngineReadyToDisPlay:(TTVideoEngine *)engine {
    FQVShortVideoPlayerCellView *cell = nil;
    FQVShortVideoDataModel *model = nil;
    if ([NSThread isMainThread] && engine && self.videoEngine == engine) {
        cell = (FQVShortVideoPlayerCellView *)hg999_mountedRenderCellForPlayer((UIView *)self);
        if (cell && hg999_isMountedHomeFirstFrameCell(cell)) {
            model = cell.model;
            hg999_prepareHomeFirstFrame(cell, model, self, engine);
        }
    }
    %orig;
    // 原生回调可能换绑作品或引擎；旧回调不能按保存的指针改写新卡片。
    hg999_prepareHomeFirstFrame(cell, model, self, engine);
}

%end



// 两个矩形都在控件父视图坐标中；只收回真正越过底栏上缘的原生控件。
static CGFloat hg999_landscapeControlHeightLimit(CGRect nativeControl, CGRect barFrame,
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

// currentVideoDataModel 在原生回屏重载期间可能暂空；非空时仍必须精确匹配。
static BOOL hg999_homeControlModelAllowed(BOOL hasCurrent, BOOL matchesCurrent,
                                            BOOL stableVisibleBinding) {
    return hasCurrent ? matchesCurrent : stableVisibleBinding;
}

static BOOL hg999_homeControlCellMatchesList(UIViewController *list,
    FQVShortVideoPlayerCellView *cell, UIView *controlView, FQVShortVideoDataModel *model) {
    FQVShortVideoListPlayer *player = hg999_listPlayerForController(list);
    FQVShortVideoVPlayerControlView *control = (FQVShortVideoVPlayerControlView *)controlView;
    if (![NSThread isMainThread] || !player || !cell || !model || !control ||
        ![player respondsToSelector:@selector(currentVideoDataModel)] ||
        ![cell respondsToSelector:@selector(listVCContext)] || cell.listVCContext != player ||
        cell.model != model || model.cellView != cell || cell.vPlayerControlView != control ||
        control.videoDataModel != model || control.listVCContext != (id)player || player.isFullScreen) return NO;
    FQVShortVideoDataModel *current = player.currentVideoDataModel;
    BOOL stableVisibleBinding = NO;
    if (!current && !model.isEpisodeModel && hg999_fullscreenHomeListForCell(cell) == list) {
        UICollectionView *collection = hg999_videoCollectionForList(list);
        IGListAdapter *adapter = (IGListAdapter *)collection.dataSource;
        UIWindow *window = cell.window;
        if (window && control.window == window && collection.window == window &&
            !collection.hidden && collection.alpha > 0.01 && !collection.isTracking &&
            !collection.isDragging && !collection.isDecelerating &&
            [adapter isKindOfClass:objc_lookUpClass("IGListAdapter")] &&
            adapter.collectionView == collection && adapter.viewController == list &&
            [adapter respondsToSelector:@selector(isInUpdateBlock)] && !adapter.isInUpdateBlock &&
            [adapter respondsToSelector:@selector(sectionForObject:)] &&
            [adapter respondsToSelector:@selector(objectAtSection:)]) {
            long long section = [adapter sectionForObject:model];
            stableVisibleBinding = section >= 0 && section < [collection numberOfSections] &&
                [adapter objectAtSection:section] == model &&
                [collection numberOfItemsInSection:section] == 1 && collection.visibleCells.count == 1 &&
                [cell isDescendantOfView:collection] && hg999_homeOuterVisibilityMatches(collection, model);
        }
    }
    return hg999_homeControlModelAllowed(current != nil, current == model, stableVisibleBinding);
}

static CGFloat hg999_homeNonPortraitControlHeight(
    UIViewController *listController, FQVShortVideoPlayerCellView *cell, UIView *controlView,
    FQVShortVideoDataModel *model, CGRect nativeControl, CGFloat originalHeight) {
    FQVShortVideoListPlayer *listPlayer = hg999_listPlayerForController(listController);
    if (!listPlayer || ![cell respondsToSelector:@selector(listVCContext)] ||
        cell.listVCContext != listPlayer ||
        ![listPlayer respondsToSelector:@selector(currentVideoDataModel)] ||
        !hg999_homeControlCellMatchesList(listController, cell, controlView, model) ||
        ![listPlayer respondsToSelector:@selector(isFullScreen)] || [listPlayer isFullScreen]) {
        return 0.0;
    }
    double width = 0.0, height = 0.0;
    // 方形与横版都不扩画面，但控件仍须保留原生底部边界，不能让等宽高漏过两条分支。
    if (!hg999_videoModelSize(model, &width, &height) || !(width >= height)) {
        return 0.0;
    }

    SSTabBarController *root = hg999_rootTabBarController();
    SSTabBar *bar = root.customTabBar;
    UIWindow *window = cell.window;
    UIView *parent = controlView.superview;
    if (!window || !parent || parent != cell || controlView.window != window ||
        root.viewIfLoaded.window != window || bar.window != window || bar.hidden || bar.alpha <= 0.01 ||
        hg999_rootNavigationHost(root) != root || root.presentedViewController ||
        !CGAffineTransformIsIdentity(controlView.transform) ||
        !CGAffineTransformIsIdentity(parent.transform) ||
        !CGAffineTransformIsIdentity(bar.transform) ||
        CGRectIsEmpty(CGRectIntersection([bar convertRect:bar.bounds toView:window], window.bounds))) {
        return 0.0;
    }
    UICollectionView *collection = hg999_videoCollectionForList(listController);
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
    return hg999_landscapeControlHeightLimit(nativeControl, barFrame, nativeBottom);
}

static CGRect hg999_playerControlRect(CGRect native,
                                           CGFloat originalHeight) {
    if (originalHeight <= 0.0) {
        return native;
    }
    CGRect target = native;
    target.size.height = MIN(native.size.height, originalHeight);
    return target;
}

static BOOL hg999_shouldRestorePlayerControlRect(CGRect cellBoundsAtApply,
                                                      CGRect currentCellBounds,
                                                      CGRect currentControl,
                                                      CGRect appliedControl) {
    return CGRectEqualToRect(cellBoundsAtApply, currentCellBounds) &&
           CGRectEqualToRect(currentControl, appliedControl);
}

@interface HG999PlayerControlGeometry : NSObject
@property (nonatomic, weak) UIView *owner;
@property (nonatomic, weak) UIView *controlView;
@property (nonatomic, weak) UIView *superview;
@property (nonatomic, weak) UIWindow *window;
@property (nonatomic, assign) BOOL viewerTransitionPreserved;
@property (nonatomic, weak) FQVShortVideoDataModel *model;
@property (nonatomic, assign) CGRect cellBounds;
@property (nonatomic, assign) CGRect baseline;
@property (nonatomic, assign) CGRect applied;
@end

@implementation HG999PlayerControlGeometry
@end

static HG999PlayerControlGeometry *hg999_cellControlGeometry(UIView *cellView) {
    id value = objc_getAssociatedObject(cellView, &hg999_playerControlGeometryKey);
    return [value isKindOfClass:[HG999PlayerControlGeometry class]]
        ? (HG999PlayerControlGeometry *)value : nil;
}

static void hg999_clearPlayerControlGeometry(UIView *cellView,
                                                  HG999PlayerControlGeometry *state) {
    if (cellView && state &&
        objc_getAssociatedObject(cellView, &hg999_playerControlGeometryKey) == state) {
        objc_setAssociatedObject(cellView, &hg999_playerControlGeometryKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static FQVShortVideoDataModel *hg999_controlModelForCell(UIView *cellView) {
    FQVShortVideoPlayerCellView *cell = (FQVShortVideoPlayerCellView *)cellView;
    FQVShortVideoDataModel *model = [cell respondsToSelector:@selector(model)] ? cell.model : nil;
    return [model isKindOfClass:objc_lookUpClass("FQVShortVideoDataModel")] ? model : nil;
}

static BOOL hg999_controlFrameMatchesSnapshot(CGRect baseline, CGRect applied,
                                                 CGRect current, CGRect cellBounds) {
    if (CGRectEqualToRect(current, applied) || CGRectEqualToRect(current, baseline)) return YES;
    return isfinite(current.origin.x) && isfinite(current.origin.y) &&
        isfinite(current.size.width) && isfinite(current.size.height) &&
        isfinite(cellBounds.size.height) && fabs(current.origin.x - baseline.origin.x) <= 0.5 &&
        fabs(current.origin.y - baseline.origin.y) <= 0.5 &&
        fabs(current.size.width - baseline.size.width) <= 0.5 &&
        current.size.height > 0.0 && current.size.height <= cellBounds.size.height + 0.5;
}

static BOOL hg999_ownsPlayerControlFrame(HG999PlayerControlGeometry *state,
                                             UIView *cellView, UIView *controlView,
                                             FQVShortVideoDataModel *model) {
    BOOL sameOwner = state && model && state.model == model && state.owner == cellView &&
        controlView && state.controlView == controlView && state.superview &&
        controlView.superview == state.superview && [controlView isDescendantOfView:cellView] &&
        CGRectEqualToRect(state.cellBounds, cellView.bounds);
    BOOL applied = sameOwner &&
        hg999_shouldRestorePlayerControlRect(state.cellBounds, cellView.bounds,
                                             controlView.frame, state.applied);
    BOOL transition = sameOwner && state.viewerTransitionPreserved && state.window &&
        (!cellView.window || cellView.window == state.window) &&
        hg999_controlFrameMatchesSnapshot(state.baseline, state.applied,
                                           controlView.frame, cellView.bounds);
    return applied || transition;
}

static void hg999_restoreCellControlGeometry(UIView *cellView) {
    HG999PlayerControlGeometry *state = hg999_cellControlGeometry(cellView);
    if (!state) return;
    UIView *controlView = hg999_cellControls(cellView);
    BOOL ownsFrame = hg999_ownsPlayerControlFrame(state, cellView, controlView,
                                                     hg999_controlModelForCell(cellView));
    hg999_clearPlayerControlGeometry(cellView, state);
    if (!ownsFrame) return;
    CGRect restored = hg999_originalPlayerRect(state.baseline, state.applied,
                                                   controlView.frame);
    if (!CGRectEqualToRect(restored, controlView.frame)) {
        controlView.frame = restored;
        [controlView setNeedsLayout];
        [controlView layoutIfNeeded];
    }
}

// 首页被同一根导航栈的观看页暂时压住时，保留已拥有的控件框；真正退出首页仍走原恢复门。
static BOOL hg999_shouldPreserveHomeControlTransition(BOOL enabled, BOOL pushed,
                      BOOL viewingEpisodes, BOOL homeSelected, BOOL sameList,
                      BOOL sameIdentity, BOOL sameWindow, BOOL barVisible, BOOL ownsGeometry) {
    return enabled && pushed && viewingEpisodes && homeSelected && sameList &&
        sameIdentity && sameWindow && barVisible && ownsGeometry;
}

static UIViewController *hg999_pushedHomeControlListForCell(
    FQVShortVideoPlayerCellView *cell, UIView *controlView, FQVShortVideoDataModel *model,
    HG999PlayerControlGeometry *state, BOOL *nativeReset) {
    if (nativeReset) *nativeReset = NO;
    if (![NSThread isMainThread] || !cell || !controlView || !model || !state ||
        state.owner != cell || state.controlView != controlView || state.model != model ||
        !state.superview || controlView.superview != state.superview ||
        cell.model != model || model.cellView != cell || controlView != hg999_cellControls(cell) ||
        !CGRectEqualToRect(state.cellBounds, cell.bounds) ||
        state.baseline.size.height <= state.applied.size.height + 0.5 ||
        !CGRectEqualToRect(hg999_playerControlRect(state.baseline, state.applied.size.height), state.applied)) return nil;
    BOOL appliedFrame = CGRectEqualToRect(controlView.frame, state.applied);
    if (!hg999_controlFrameMatchesSnapshot(state.baseline, state.applied,
                                            controlView.frame, cell.bounds)) return nil;
    SSTabBarController *root = hg999_rootTabBarController();
    if (!root || ![[HG999Config hg999_shared] hg999_isEnabled] ||
        !hg999_isVideoFullscreenEnabled()) return nil;
    UINavigationController *navigation = root.navigationController;
    NSArray<UIViewController *> *stack = navigation.viewControllers;
    UIViewController *feed = hg999_retainedHomeFeedController(root);
    if (!navigation || ![stack containsObject:root] || !feed ||
        hg999_selectedTabTopController(root) != feed || root.presentedViewController) return nil;
    UIViewController *list = hg999_findActiveHomeFeedListController(feed);
    FQVShortVideoListPlayer *listPlayer = hg999_listPlayerForController(list);
    UICollectionView *collection = hg999_videoCollectionForList(list);
    UIViewController *episodeController = hg999_activeEpisodeListController();
    FQVShortVideoListViewController *episode = [episodeController isKindOfClass:objc_lookUpClass("FQVShortVideoListViewController")]
        ? (FQVShortVideoListViewController *)episodeController : nil;
    FQVShortVideoListPlayer *episodePlayer = hg999_listPlayerForController(episode);
    FQVShortVideoVPlayerControlView *typedControl = (FQVShortVideoVPlayerControlView *)controlView;
    if (!list || !listPlayer || listPlayer.viewController != list || !collection ||
        !episode || episode == list || navigation.topViewController != episode ||
        hg999_rootNavigationHost(root) != episode || !episodePlayer || episodePlayer == listPlayer ||
        collection != listPlayer.collectionView || cell.listVCContext != listPlayer ||
        typedControl.videoDataModel != model || typedControl.listVCContext != listPlayer ||
        listPlayer.currentVideoDataModel != model) return nil;
    UIWindow *window = state.window;
    UIView *rootView = root.viewIfLoaded;
    UIWindow *rootWindow = rootView.window;
    SSTabBar *bar = root.customTabBar;
    CGFloat nativeHeight = hg999_savedNativeViewportHeight(list);
    if (!window || !window.isKeyWindow || !rootView || !bar ||
        ![bar isDescendantOfView:rootView] || !isfinite(nativeHeight) || nativeHeight <= 0.0 ||
        state.applied.size.height > nativeHeight + 0.5 ||
        !hg999_videoSizeIsPortrait(window.bounds.size.width, window.bounds.size.height) ||
        episode.viewIfLoaded.window != window ||
        (feed.viewIfLoaded.window && feed.viewIfLoaded.window != window) ||
        (list.viewIfLoaded.window && list.viewIfLoaded.window != window) ||
        (collection.window && collection.window != window) ||
        (cell.window && cell.window != window) ||
        (controlView.window && controlView.window != window)) return nil;
    // 根标签视图在分集压栈完成后可以整棵离窗，窗口此时仍由同一个原生导航控制器持有。
    BOOL detachedHome = !rootWindow && navigation.viewIfLoaded.window == window &&
        hg999_canvasWindowBelongsToRoot(window, navigation);
    BOOL sameWindow = rootWindow == window || detachedHome;
    BOOL barVisible = !bar.hidden && bar.alpha > 0.01 &&
        ((bar.window == window &&
          !CGRectIsEmpty(CGRectIntersection([bar convertRect:bar.bounds toView:window], window.bounds))) ||
         (detachedHome && !bar.window));
    if (!hg999_shouldPreserveHomeControlTransition(
            YES, navigation.topViewController != root, episode != nil, YES,
            listPlayer.viewController == list && collection == listPlayer.collectionView,
            cell.model == model && model.cellView == cell && state.controlView == hg999_cellControls(cell) &&
                state.superview == controlView.superview,
            sameWindow, barVisible,
            hg999_controlFrameMatchesSnapshot(state.baseline, state.applied,
                                               controlView.frame, cell.bounds))) return nil;
    state.viewerTransitionPreserved = YES;
    if (nativeReset) *nativeReset = !appliedFrame;
    return list;
}

static void hg999_applyPlayerControlGeometry(UIView *cellView, UIView *controlView,
                                                 FQVShortVideoDataModel *model, CGRect baseline,
                                                 CGFloat heightLimit) {
    HG999PlayerControlGeometry *state = hg999_cellControlGeometry(cellView);
    BOOL ownsFrame = hg999_ownsPlayerControlFrame(state, cellView, controlView, model);
    CGRect target = hg999_playerControlRect(baseline, heightLimit);
    if (CGRectEqualToRect(controlView.frame, target)) {
        if (!ownsFrame) hg999_clearPlayerControlGeometry(cellView, state);
        return;
    }

    BOOL samePriorSnapshot = state && state.owner == cellView && state.controlView == controlView &&
        state.model == model && state.superview == controlView.superview &&
        CGRectEqualToRect(state.cellBounds, cellView.bounds) &&
        hg999_controlFrameMatchesSnapshot(state.baseline, state.applied,
                                           controlView.frame, cellView.bounds);
    UIWindow *priorWindow = samePriorSnapshot ? state.window : nil;
    if (!ownsFrame) state = [HG999PlayerControlGeometry new];
    state.owner = cellView;
    state.controlView = controlView;
    state.superview = controlView.superview;
    state.window = cellView.window ?: priorWindow;
    state.model = model;
    state.cellBounds = cellView.bounds;
    state.baseline = baseline;
    state.applied = target;
    objc_setAssociatedObject(cellView, &hg999_playerControlGeometryKey, state,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    // 同一个控件根按原生约束重排，不直接改内部按钮、合集或进度条。
    controlView.frame = target;
    [controlView setNeedsLayout];
    [controlView layoutIfNeeded];
}

// cell、控件晚布局及退出全屏只共用这一处控件写入；不能依赖横版不存在的 renderer binding。
static void hg999_reconcilePlayerCellControls(UIView *cellView) {
    HG999PlayerRenderBinding *guard = hg999_playerRenderGuard(cellView);
    if (!cellView || guard.applying || hg999_playerRenderBinding(cellView).recycling ||
        objc_getAssociatedObject(cellView, &hg999_recyclingPlayerCellKey) ||
        objc_getAssociatedObject(cellView, &hg999_reconcilingPlayerControlsKey)) {
        return;
    }
    objc_setAssociatedObject(cellView, &hg999_reconcilingPlayerControlsKey, @YES,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        UIViewController *listController = hg999_fullscreenHomeListForCell(cellView);
        UIView *controlView = hg999_cellControls(cellView);
        FQVShortVideoDataModel *model = hg999_controlModelForCell(cellView);
        HG999PlayerControlGeometry *state = hg999_cellControlGeometry(cellView);
        // 首页push到观看页时根栈暂不认首页；只保留严格匹配、仍在底栏后方的旧快照。
        if (!listController && model && controlView && state) {
            BOOL nativeReset = NO;
            if (hg999_pushedHomeControlListForCell((FQVShortVideoPlayerCellView *)cellView,
                    controlView, model, state, &nativeReset)) {
                if (nativeReset) {
                    hg999_applyPlayerControlGeometry(cellView, controlView, model,
                        state.baseline, state.applied.size.height);
                }
                return;
            }
        }
        CGFloat originalHeight = hg999_savedNativeViewportHeight(listController);
        CGRect baseline = CGRectZero;
        CGFloat heightLimit = 0.0;
        if (model && isfinite(originalHeight) && originalHeight > 0.0 &&
            cellView.bounds.size.height > originalHeight + 0.5 &&
            [controlView isDescendantOfView:cellView]) {
            BOOL returningViewer = state && state.viewerTransitionPreserved && listController &&
                state.owner == cellView && state.controlView == controlView && state.model == model &&
                state.window && cellView.window == state.window &&
                state.superview == controlView.superview && CGRectEqualToRect(state.cellBounds, cellView.bounds) &&
                hg999_controlFrameMatchesSnapshot(state.baseline, state.applied,
                                                    controlView.frame, cellView.bounds);
            BOOL ownsFrame = hg999_ownsPlayerControlFrame(state, cellView, controlView, model);
            baseline = (returningViewer || ownsFrame) ? state.baseline : controlView.frame;
            if (returningViewer) state.viewerTransitionPreserved = NO;
            heightLimit = hg999_videoPlayerCellIsPortrait(cellView) ? originalHeight :
                hg999_homeNonPortraitControlHeight(listController, (FQVShortVideoPlayerCellView *)cellView,
                                                    controlView, model, baseline, originalHeight);
        }
        if (heightLimit > 0.0) {
            hg999_applyPlayerControlGeometry(cellView, controlView, model, baseline, heightLimit);
        } else {
            hg999_restoreCellControlGeometry(cellView);
        }
    } @finally {
        objc_setAssociatedObject(cellView, &hg999_reconcilingPlayerControlsKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

// 回首页可能只有列表出现回调；原有画面、渐变协调次序保持不变。
static void hg999_reconcilePlayerCellLayout(UIView *cellView) {
    HG999PlayerRenderBinding *guard = hg999_playerRenderGuard(cellView);
    if (guard.applying || hg999_playerRenderBinding(cellView).recycling ||
        objc_getAssociatedObject(cellView, &hg999_recyclingPlayerCellKey)) return;
    HG999PlayerRenderAction action = hg999_coordinateCellPlayerRender(cellView, NO, NO);
    if (action != HG999PlayerRenderActionPreserve) {
        hg999_reconcilePlayerCellControls(cellView);
        hg999_reconcileHomeBottomGradient(hg999_playerRenderBinding(cellView));
    }
}

static void hg999_refreshDetachedHomeBindings(UIViewController *leavingList) {
    if (![NSThread isMainThread]) return;
    for (HG999PlayerRenderBinding *binding in hg999_detachedHomeBindings.allObjects) {
        if (leavingList && binding.homeList != leavingList) continue;
        if (binding.applying || binding.recycling) continue;
        UIView *owner = binding.owner;
        if (!owner || hg999_playerRenderBinding(owner) != binding ||
            hg999_playerRenderBinding(binding.player) != binding) {
            // 旧 owner 失效时仍沿原恢复器核验 player 所有权，不触碰新 owner 的控件。
            hg999_retirePlayerRenderBinding(binding, NO);
            continue;
        }
        if (!leavingList && hg999_preserveDetachedHomeBinding(binding)) continue;
        HG999PlayerRenderAction action = hg999_coordinateCellPlayerRender(owner, leavingList != nil, NO);
        if (action == HG999PlayerRenderActionRestore) hg999_restoreCellControlGeometry(owner);
    }
}

static void hg999_reconcilePlayerCellPresentation(UIView *cellView, BOOL modelDisplayed) {
    // 横屏没有 renderer 绑定；首次挂窗和原有展示/离窗事件统一从这里协调。
    if (hg999_playerRenderBinding(cellView) || hg999_cellControlGeometry(cellView) ||
        (modelDisplayed && hg999_fullscreenHomeListForCell(cellView)) ||
        hg999_isMountedHomeFirstFrameCell(cellView) || hg999_isActiveEpisodeCell(cellView)) {
        [UIView performWithoutAnimation:^{
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            @try {
                hg999_reconcilePlayerCellLayout(cellView);
            } @finally {
                [CATransaction commit];
            }
        }];
    }
}

// 只从当前挂载树找归属，不缓存横版控件或跨作品复用旧 owner。
static FQVShortVideoPlayerCellView *hg999_mountedCellForPlayerControl(UIView *controlView) {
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
            control.videoDataModel == cell.model && control.listVCContext == context &&
            hg999_homeControlCellMatchesList(listPlayer.viewController, cell, control, cell.model) ? cell : nil;
    }
    return nil;
}

%hook FQVShortVideoVPlayerControlView

- (void)layoutSubviews {
    %orig;
    FQVShortVideoPlayerCellView *cell = hg999_mountedCellForPlayerControl((UIView *)self);
    if (cell) hg999_reconcilePlayerCellControls(cell);
}

%end

// 根标签回屏可能没有内层列表的独立出现回调。以回屏时当前绑定重新协调控件。
void hg999_reconcileHomeControlsOnRootAppearance(SSTabBarController *root) {
    if (![NSThread isMainThread] || !root || root != hg999_rootTabBarController() ||
        hg999_rootNavigationHost(root) != root || root.presentedViewController ||
        ![[HG999Config hg999_shared] hg999_isEnabled] || !hg999_isVideoFullscreenEnabled()) return;
    UIViewController *feed = hg999_homePortraitFeedController();
    UIViewController *list = hg999_findActiveHomeFeedListController(feed);
    UIWindow *window = root.viewIfLoaded.window;
    if (!window.isKeyWindow || hg999_selectedTabTopController(root) != feed ||
        feed.viewIfLoaded.window != window || list.viewIfLoaded.window != window ||
        feed.presentedViewController || list.presentedViewController) return;
    FQVShortVideoListPlayer *player = hg999_listPlayerForController(list);
    UICollectionView *collection = hg999_videoCollectionForList(list);
    if (!player || player.isFullScreen ||
        collection.window != window || collection.isTracking || collection.isDragging ||
        collection.isDecelerating) return;
    NSArray<UICollectionViewCell *> *visible = collection.visibleCells;
    FQVShortVideoCell *outer = (FQVShortVideoCell *)visible.firstObject;
    if (visible.count != 1 || ![outer isKindOfClass:objc_lookUpClass("FQVShortVideoCell")] ||
        outer.superview != collection || outer.window != window ||
        outer.hidden || outer.alpha <= 0.01) return;
    FQVShortVideoDataModel *model = outer.model;
    if (![model isKindOfClass:objc_lookUpClass("FQVShortVideoDataModel")] || model.isEpisodeModel) return;
    FQVShortVideoPlayerCellView *cell = model.cellView;
    if (![cell isKindOfClass:objc_lookUpClass("FQVShortVideoPlayerCellView")] ||
        ![cell isDescendantOfView:outer] || cell.hidden || cell.alpha <= 0.01 ||
        hg999_mountedCellForPlayerControl(cell.vPlayerControlView) != cell) return;
    [UIView performWithoutAnimation:^{
        hg999_reconcilePlayerCellControls(cell);
    }];
}

%hook FQVShortVideoListVCLandscapeComponent

- (void)didExitFullscreen {
    id context = self.listVCContext;
    %orig;
    if (context != self.listVCContext ||
        ![context isKindOfClass:objc_lookUpClass("FQVShortVideoListPlayer")]) return;
    FQVShortVideoListPlayer *listPlayer = context;
    FQVShortVideoListViewController *list = listPlayer.viewController;
    UICollectionView *collection = hg999_videoCollectionForList(list);
    if (list.listPlayer != listPlayer || listPlayer.isFullScreen ||
        ![[HG999Config hg999_shared] hg999_isEnabled] ||
        !hg999_isVideoFullscreenEnabled() ||
        hg999_findActiveHomeFeedListController(hg999_homePortraitFeedController()) != list ||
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
        if (hg999_mountedCellForPlayerControl(controlView) != cell) continue;
        hg999_reconcilePlayerCellControls(cell);
        // 根 frame 已等于目标也须让原生内部约束收尾；递归布局由同一控件闸防重入。
        [controlView setNeedsLayout];
        [controlView layoutIfNeeded];
    }
}

%end

%hook FQVShortVideoPlayerCellView

- (void)bindPlayer:(FQVPlayer *)player {
    BOOL onMain = [NSThread isMainThread];
    FQVShortVideoDataModel *model = onMain ? self.model : nil;
    id context = onMain ? self.listVCContext : nil;
    UIViewController *list = onMain && [player isKindOfClass:objc_lookUpClass("FQVPlayer")]
        ? hg999_homeBindingListForCell(self, model, YES) : nil;
    HG999PlaceholderCanvasRecord *sourceRecord = onMain && player ?
        objc_getAssociatedObject(player, &hg999_placeholderCanvasRecordKey) : nil;
    if (sourceRecord && list && sourceRecord.context == context && sourceRecord.list == list &&
        hg999_placeholderRecordStillOwned(sourceRecord, YES)) {
        // 只将本次原生交接锁到当前 receiver/model；后续复用同 player 不能继承该资格。
        sourceRecord.handoffCell = self;
        sourceRecord.handoffModel = model;
    }
    void (^bindAndCoordinate)(void) = ^{
        %orig(player);
        if (list && self.model == model && model.cellView == self &&
            self.listVCContext == context && hg999_cellPlayer((UIView *)self) == player &&
            hg999_homeBindingListForCell(self, model, YES) == list) {
            hg999_prepareHomeBoundPlayer(self, model, player, list);
        }
    };
    if (list) {
        [UIView performWithoutAnimation:^{
            [CATransaction begin];
            [CATransaction setDisableActions:YES];
            @try {
                bindAndCoordinate();
            } @finally {
                [CATransaction commit];
            }
        }];
    } else {
        bindAndCoordinate();
    }
}

- (void)layoutSubviews {
    %orig;
    hg999_reconcilePlayerCellLayout((UIView *)self);
}

- (void)modelDidDisplay {
    %orig;
    hg999_reconcilePlayerCellPresentation((UIView *)self, YES);
}

- (void)didMoveToWindow {
    %orig;
    hg999_reconcilePlayerCellPresentation((UIView *)self, NO);
}

- (void)resetToRecycle {
    UIView *cellView = (UIView *)self;
    HG999PlayerRenderBinding *recyclingBinding =
        hg999_playerRenderBinding(cellView);
    objc_setAssociatedObject(cellView, &hg999_recyclingPlayerCellKey, @YES,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        hg999_coordinateCellPlayerRender(cellView, YES, NO);
        hg999_restoreCellControlGeometry(cellView);
        %orig;
    } @finally {
        // 保持 recycling 闸贯穿原生拆卸；结束后仅清旧弱链接，不恢复或新建快照。
        if (recyclingBinding) {
            hg999_clearPlayerRenderBinding(recyclingBinding);
            recyclingBinding.geometry = nil;
            recyclingBinding.recycling = NO;
        }
        objc_setAssociatedObject(cellView, &hg999_recyclingPlayerCellKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

%end

static UIViewController *hg999_listOwningSection(IGListSectionController *section) {
    id context = [section respondsToSelector:@selector(collectionContext)] ? section.collectionContext : nil;
    IGListAdapter *adapter = [context isKindOfClass:objc_lookUpClass("IGListAdapter")] ? context : nil;
    UIViewController *list = [adapter respondsToSelector:@selector(viewController)] ? adapter.viewController : nil;
    return [list isKindOfClass:objc_lookUpClass("FQVShortVideoListViewController")] ? list : nil;
}

static BOOL hg999_isShortVideoAdInsertPage(FQVShortVideoListPageSectionController *section) {
    if (!hg999_isShortVideoAdFilterEnabled() || !hg999_listOwningSection(section) ||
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
    return hg999_isShortVideoAdInsertPage(self) ? 0 : originalCount;
}

%end

// 原生 section 以 collectionContext.containerSize 建卡片；跳页以 uiContext.videoSize 算落点。
// 两者共享视口策略；素材 portrait/landscape 尺寸、renderer 和控件缓存保持原生。
%hook FQVShortVideoListVCUIComponent

- (CGSize)videoSize {
    CGSize originalSize = %orig;
    UIViewController *listController = [self respondsToSelector:@selector(viewController)]
        ? self.viewController : nil;
    UIViewController *feedController = hg999_homePortraitFeedController();
    if (!listController.isViewLoaded || !feedController ||
        hg999_uiComponentForList(listController) != self ||
        hg999_findActiveHomeFeedListController(feedController) != listController) {
        return originalSize;
    }
    CGSize viewport = listController.view.bounds.size;
    BOOL enabled = [[HG999Config hg999_shared] hg999_isEnabled] &&
        hg999_isVideoFullscreenEnabled();
    originalSize.height = hg999_feedPageHeight(enabled, YES,
        originalSize.width, originalSize.height, viewport.width, viewport.height);
    return originalSize;
}

%end

// 由原生模型回指可见播放器；已换绑或没有相应 getter 的 cell 保持原生。
static void hg999_refreshVisiblePlayerRenderCells(UIViewController *listController) {
    UICollectionView *collectionView = hg999_videoCollectionForList(listController);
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
            hg999_reconcilePlayerCellLayout(cell);
        }
    }
}

static BOOL hg999_reloadShortVideoAdSectionsInList(UIViewController *listController) {
    if (!listController.isViewLoaded) {
        return NO;
    }
    UICollectionView *collection = hg999_videoCollectionForList(listController);
    FQVShortVideoListPlayer *player = hg999_listPlayerForController(listController);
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
static void hg999_refreshShortVideoAdSectionsIfNeeded(
    UIViewController *listController) {
    if (!listController.isViewLoaded || !listController.view.window) {
        return;
    }
    BOOL enabled = hg999_isShortVideoAdFilterEnabled();
    NSNumber *previous = objc_getAssociatedObject(
        listController, &hg999_shortVideoAdAppliedStateKey);
    if (previous && previous.boolValue == enabled) {
        return;
    }
    // 未记录且关闭代表未应用过滤，原生列表已是该状态，不必无谓 reload。
    if (!previous && !enabled) {
        objc_setAssociatedObject(listController, &hg999_shortVideoAdAppliedStateKey,
                                 @NO, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!hg999_reloadShortVideoAdSectionsInList(listController)) {
        return;
    }
    objc_setAssociatedObject(listController, &hg999_shortVideoAdAppliedStateKey,
                             @(enabled), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static UIWindow *hg999_expectedVideoWindow(SSTabBarController *root) {
    // 宿主尚未入窗时跳过刷新，不能借用另一个场景的窗口。
    return root.navigationController.viewIfLoaded.window ?: root.viewIfLoaded.window;
}

static BOOL hg999_isVisibleShortVideoList(UIViewController *list,
                                                SSTabBarController *root) {
    UIView *view = list.viewIfLoaded;
    UIWindow *window = hg999_expectedVideoWindow(root);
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

static void hg999_collectVisibleShortVideoLists(
    UIViewController *controller, SSTabBarController *root, NSUInteger depth,
    NSMutableArray<UIViewController *> *matches) {
    UIWindow *window = hg999_expectedVideoWindow(root);
    if (!controller || depth > 10 || !controller.isViewLoaded || !window ||
        controller.view.window != window) {
        return;
    }
    Class listClass = objc_getClass("FQVShortVideoListViewController");
    if (listClass && [controller isKindOfClass:listClass]) {
        if (hg999_isVisibleShortVideoList(controller, root) &&
            ![matches containsObject:controller]) {
            [matches addObject:controller];
        }
        return;
    }
    for (UIViewController *child in controller.childViewControllers) {
        hg999_collectVisibleShortVideoLists(child, root, depth + 1, matches);
    }
}

static UIViewController *hg999_uniqueVisibleShortVideoList(
    UIViewController *controller, SSTabBarController *root) {
    NSMutableArray<UIViewController *> *matches = [NSMutableArray array];
    hg999_collectVisibleShortVideoLists(controller, root, 0, matches);
    return matches.count == 1 ? matches.firstObject : nil;
}

static UIViewController *hg999_visibleShortVideoListForAdRefresh(
    SSTabBarController *root) {
    Class listClass = objc_getClass("FQVShortVideoListViewController");
    Class feedClass = objc_getClass("SSVideoSeriesFeedViewController");
    UIViewController *rootTop = hg999_rootNavigationHost(root);
    if (rootTop != root) {
        if (listClass && [rootTop isKindOfClass:listClass]) {
            return hg999_isVisibleShortVideoList(rootTop, root) ? rootTop : nil;
        }
        if ([rootTop isKindOfClass:[HG999SettingsViewController class]]) {
            return nil;
        }
        // 仅在当前导航顶层容器内找唯一可见子列表，不扫旧栈或缓存页面。
        return hg999_uniqueVisibleShortVideoList(rootTop, root);
    }

    UIViewController *selected = hg999_selectedTabTopController(root);
    if (listClass && [selected isKindOfClass:listClass]) {
        return hg999_isVisibleShortVideoList(selected, root) ? selected : nil;
    }
    if (feedClass && [selected isKindOfClass:feedClass]) {
        UIViewController *activeList = hg999_findActiveHomeFeedListController(selected);
        return hg999_isVisibleShortVideoList(activeList, root) ? activeList : nil;
    }
    // 商城等真实选中容器可能嵌有短视频子列表；仅接受唯一确实可见的一项。
    return hg999_uniqueVisibleShortVideoList(selected, root);
}

void hg999_refreshShortVideoAdFilter(void) {
    void (^refresh)(void) = ^{
        SSTabBarController *root = hg999_rootTabBarController();
        UIViewController *list = root
            ? hg999_visibleShortVideoListForAdRefresh(root) : nil;
        if (list) {
            hg999_refreshShortVideoAdSectionsIfNeeded(list);
        }
    };
    if ([NSThread isMainThread]) refresh();
    else dispatch_async(dispatch_get_main_queue(), refresh);
}

// 设置开关或返回首页后请求当前短视频列表和可见竖屏 renderer 重新布局。
void hg999_refreshVideoFeedLayout(void) {
    void (^refresh)(void) = ^{
        hg999_refreshDetachedHomeBindings(nil);
        hg999_refreshPlaceholderCanvasRecords(nil);
        SSTabBarController *root = hg999_rootTabBarController();
        UIViewController *episode = hg999_activeEpisodeListController();
        if (episode) {
            hg999_refreshVisiblePlayerRenderCells(episode);
        }
        UIViewController *activeFeedController = hg999_homePortraitFeedController();
        UIViewController *feedController = activeFeedController ?:
            hg999_retainedHomeFeedController(root);
        if (!feedController) {
            return;
        }
        UIViewController *listController =
            hg999_findActiveHomeFeedListController(feedController);
        if (!listController.isViewLoaded) {
            return;
        }
        if (activeFeedController) {
            [listController.view setNeedsLayout];
            [listController.view layoutIfNeeded];
        }
        hg999_updateVideoListViewport(listController);

        BOOL fullscreenPortraitFeed = activeFeedController &&
            [[HG999Config hg999_shared] hg999_isEnabled] &&
            hg999_isVideoFullscreenEnabled();
        if (fullscreenPortraitFeed) {
            UICollectionView *collectionView =
                hg999_videoCollectionForList(listController);
            [collectionView.collectionViewLayout invalidateLayout];
            [collectionView setNeedsLayout];
            [collectionView layoutIfNeeded];
        }
        if (activeFeedController) {
            hg999_refreshVisiblePlayerRenderCells(listController);
        }
    };
    if ([NSThread isMainThread]) {
        refresh();
    } else {
        dispatch_async(dispatch_get_main_queue(), refresh);
    }
}
