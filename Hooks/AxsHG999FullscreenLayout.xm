#import <objc/message.h>
#import <objc/runtime.h>

#import "AxsHG999Private.h"

static char axs_hg999_nativeViewportHeightsKey;
static char axs_hg999_nativeViewportGapKey;
static char axs_hg999_lastControlInsetKey;
static char axs_hg999_playerControlGeometryKey;
static char axs_hg999_playerRenderBindingKey;
static char axs_hg999_playerRenderGuardKey;

// 获取红果当前根标签栏控制器。
static SSTabBarController *axs_hg999_layoutRootTabBarController(void) {
    Class managerClass = objc_getClass("SSNavigationManager");
    if (!managerClass) {
        return nil;
    }
    return ((id (*)(id, SEL))objc_msgSend)(managerClass,
                                           @selector(getRootTabBarController));
}

// 查找根 TabBar Controller 中已加载的视频 Feed。
static UIViewController *axs_hg999_findVideoFeedController(UIViewController *controller,
                                                            NSUInteger depth);

// 查找红果当前选中“首页”标签下已加载的竖屏视频 Feed。
// 若 HG999 子设置页压在首页导航栈上，root.selectedViewController 可能是设置页，
// 但 isBottomFeedTab 仍指向首页；必须从根控制器子树取回 Feed，才能在切换开关后立即刷新。
static UIViewController *axs_hg999_homePortraitFeedController(void) {
    SSTabBarController *tabController = axs_hg999_layoutRootTabBarController();
    if (!tabController || !tabController.isBottomFeedTab) {
        return nil;
    }

    UIViewController *feedController = axs_hg999_findVideoFeedController(tabController, 0);
    if (!feedController || !feedController.isViewLoaded) {
        return nil;
    }
    CGSize size = feedController.view.bounds.size;
    return size.height > size.width ? feedController : nil;
}
// 搜索已加载的首页视频流，用于在非首页页面关闭开关时恢复原布局。
static UIViewController *axs_hg999_findVideoFeedController(UIViewController *controller,
                                                            NSUInteger depth) {
    if (!controller || depth > 10) {
        return nil;
    }
    Class feedClass = objc_getClass("SSVideoSeriesFeedViewController");
    if (feedClass && [controller isKindOfClass:feedClass]) {
        return controller;
    }
    for (UIViewController *child in controller.childViewControllers) {
        UIViewController *found = axs_hg999_findVideoFeedController(child, depth + 1);
        if (found) {
            return found;
        }
    }
    return nil;
}

// 找到首页视频列表控制器，避免修改剧场和其他列表。
static UIViewController *axs_hg999_findHomeFeedListController(
    UIViewController *controller, UIViewController *feedController, NSUInteger depth) {
    if (!controller || !feedController || depth > 10) {
        return nil;
    }

    Class listClass = objc_getClass("FQVShortVideoListViewController");
    if (listClass && [controller isKindOfClass:listClass]) {
        UIViewController *parent = controller;
        while (parent && parent != feedController) {
            parent = parent.parentViewController;
        }
        return parent == feedController ? controller : nil;
    }

    for (UIViewController *child in controller.childViewControllers) {
        UIViewController *found =
            axs_hg999_findHomeFeedListController(child, feedController, depth + 1);
        if (found) {
            return found;
        }
    }
    return nil;
}

// 在首页 Feed 视图树中定位 CategoryListContainer，并读取其真正选中的视频子控制器。
static UIView *axs_hg999_findCategoryListContainerView(UIView *view, Class containerClass,
                                                        NSUInteger depth) {
    if (!view || !containerClass || depth > 12) {
        return nil;
    }
    if ([view isKindOfClass:containerClass]) {
        return view;
    }
    for (UIView *child in view.subviews) {
        UIView *found = axs_hg999_findCategoryListContainerView(child, containerClass, depth + 1);
        if (found) {
            return found;
        }
    }
    return nil;
}

// 找到首页当前选中的内层短视频列表，避免把离屏缓存的分类当成活动 Feed。
static UIViewController *axs_hg999_findActiveHomeFeedListController(
    UIViewController *feedController, NSUInteger depth) {
    if (!feedController || depth > 10 || !feedController.isViewLoaded) {
        return nil;
    }

    Class categoryContainerClass = objc_getClass("FQRJXCategoryListContainerView");
    UIView *categoryContainerView = axs_hg999_findCategoryListContainerView(
        feedController.view, categoryContainerClass, 0);
    SEL selectedListSelector = NSSelectorFromString(@"currentSelectedListViewController");
    if (categoryContainerView && [categoryContainerView respondsToSelector:selectedListSelector]) {
        UIViewController *selectedList =
            ((id (*)(id, SEL))objc_msgSend)(categoryContainerView, selectedListSelector);
        UIViewController *activeList = selectedList
            ? axs_hg999_findHomeFeedListController(selectedList, selectedList, 0) : nil;
        if (activeList) {
            return activeList;
        }
    }
    return nil;
}

static BOOL axs_hg999_isHomeFeedListController(UIViewController *listController,
                                                UIViewController *feedController) {
    UIViewController *parent = listController;
    while (parent && parent != feedController) {
        parent = parent.parentViewController;
    }
    return parent == feedController;
}

// 递归找到数据源确实为 IGListAdapter 的短视频分页集合视图。
static UICollectionView *axs_hg999_findVideoCollectionView(UIView *view,
                                                             NSUInteger depth) {
    if (!view || depth > 10) {
        return nil;
    }

    Class collectionClass = objc_getClass("FQVCollectionView");
    if (collectionClass && [view isKindOfClass:collectionClass] &&
        [view respondsToSelector:@selector(dataSource)]) {
        id dataSource = ((id (*)(id, SEL))objc_msgSend)(view, @selector(dataSource));
        if ([NSStringFromClass([dataSource class]) containsString:@"IGListAdapter"]) {
            return (UICollectionView *)view;
        }
    }

    for (UIView *child in view.subviews) {
        UICollectionView *found =
            axs_hg999_findVideoCollectionView(child, depth + 1);
        if (found) {
            return found;
        }
    }
    return nil;
}

static BOOL axs_hg999_videoSizeIsPortrait(double width, double height) {
    return isfinite(width) && isfinite(height) && width > 0.0 && height > width;
}

static BOOL axs_hg999_videoModelSize(id dataModel, double *width, double *height) {
    if (!dataModel || !width || !height) {
        return NO;
    }

    SEL videoInfoSelector = NSSelectorFromString(@"videoInfo");
    SEL videoWidthSelector = NSSelectorFromString(@"videoWidth");
    SEL videoHeightSelector = NSSelectorFromString(@"videoHeight");
    if ([dataModel respondsToSelector:videoInfoSelector]) {
        id videoInfo = ((id (*)(id, SEL))objc_msgSend)(dataModel, videoInfoSelector);
        if ([videoInfo respondsToSelector:videoWidthSelector] &&
            [videoInfo respondsToSelector:videoHeightSelector]) {
            double candidateWidth = ((double (*)(id, SEL))objc_msgSend)(videoInfo, videoWidthSelector);
            double candidateHeight = ((double (*)(id, SEL))objc_msgSend)(videoInfo, videoHeightSelector);
            if (isfinite(candidateWidth) && isfinite(candidateHeight) &&
                candidateWidth > 0.0 && candidateHeight > 0.0) {
                *width = candidateWidth;
                *height = candidateHeight;
                return YES;
            }
        }
    }

    SEL shortVideoModelSelector = NSSelectorFromString(@"shortVideoModel");
    if ([dataModel respondsToSelector:shortVideoModelSelector]) {
        id shortVideoModel = ((id (*)(id, SEL))objc_msgSend)(dataModel,
                                                             shortVideoModelSelector);
        if ([shortVideoModel respondsToSelector:videoWidthSelector] &&
            [shortVideoModel respondsToSelector:videoHeightSelector]) {
            double candidateWidth = ((double (*)(id, SEL))objc_msgSend)(shortVideoModel,
                                                                         videoWidthSelector);
            double candidateHeight = ((double (*)(id, SEL))objc_msgSend)(shortVideoModel,
                                                                          videoHeightSelector);
            if (isfinite(candidateWidth) && isfinite(candidateHeight) &&
                candidateWidth > 0.0 && candidateHeight > 0.0) {
                *width = candidateWidth;
                *height = candidateHeight;
                return YES;
            }
        }
    }
    return NO;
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
            id model = ((id (*)(id, SEL))objc_msgSend)(view, @selector(model));
            double width = 0.0;
            double height = 0.0;
            if (axs_hg999_videoModelSize(model, &width, &height)) {
                return axs_hg999_videoSizeIsPortrait(width, height);
            }
            break;
        }
    }

    UIView *player = ((id (*)(id, SEL))objc_msgSend)(cellView, @selector(vPlayer));
    SEL engineSelector = NSSelectorFromString(@"videoEngine");
    id engine = [player respondsToSelector:engineSelector]
        ? ((id (*)(id, SEL))objc_msgSend)(player, engineSelector) : nil;
    SEL widthSelector = NSSelectorFromString(@"getVideoWidth");
    SEL heightSelector = NSSelectorFromString(@"getVideoHeight");
    if ([engine respondsToSelector:widthSelector] && [engine respondsToSelector:heightSelector]) {
        long long width = ((long long (*)(id, SEL))objc_msgSend)(engine, widthSelector);
        long long height = ((long long (*)(id, SEL))objc_msgSend)(engine, heightSelector);
        return axs_hg999_videoSizeIsPortrait(width, height);
    }
    return NO;
}

// 按方向保存原生列表高度，用于关闭开关时精确恢复。
static NSMutableDictionary *axs_hg999_viewportHeightMap(
    UIViewController *listController, CGSize boundsSize) {
    NSMutableDictionary *map = objc_getAssociatedObject(
        listController, &axs_hg999_nativeViewportHeightsKey);
    if (!map) {
        map = [NSMutableDictionary dictionary];
        objc_setAssociatedObject(listController, &axs_hg999_nativeViewportHeightsKey,
                                 map, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    NSString *key = [NSString stringWithFormat:@"%.1f-%.1f",
                     boundsSize.width, boundsSize.height];
    if (!map[key]) {
        map[key] = @(0.0);
    }
    return map;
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

// 取得被选中的可见视频页，布局变化后仍停留在同一条作品。
static NSIndexPath *axs_hg999_currentVideoIndexPath(UICollectionView *collectionView) {
    NSArray<NSIndexPath *> *paths = collectionView.indexPathsForVisibleItems;
    if (paths.count == 0) {
        return nil;
    }

    CGFloat viewportCenter = collectionView.contentOffset.y +
                             collectionView.bounds.size.height * 0.5;
    NSIndexPath *best = paths.firstObject;
    CGFloat bestDistance = CGFLOAT_MAX;
    for (NSIndexPath *path in paths) {
        UICollectionViewLayoutAttributes *attributes =
            [collectionView.collectionViewLayout layoutAttributesForItemAtIndexPath:path];
        if (!attributes) {
            continue;
        }
        CGFloat center = CGRectGetMidY(attributes.frame);
        CGFloat distance = fabs(center - viewportCenter);
        if (distance < bestDistance) {
            bestDistance = distance;
            best = path;
        }
    }
    return best;
}

// 把视频分页视口扩到整屏，同时记录原生高度供关闭时还原。
static void axs_hg999_updateVideoListViewport(UIViewController *listController) {
    SSTabBarController *tabController = axs_hg999_layoutRootTabBarController();
    if (!tabController || !listController.isViewLoaded ||
        ![listController.view respondsToSelector:@selector(bounds)]) {
        return;
    }

    UIViewController *activeFeedController = axs_hg999_homePortraitFeedController();
    UIViewController *feedController = activeFeedController ?:
        axs_hg999_findVideoFeedController(tabController, 0);
    if (!feedController ||
        !axs_hg999_isHomeFeedListController(listController, feedController)) {
        return;
    }

    UICollectionView *collectionView =
        axs_hg999_findVideoCollectionView(listController.view, 0);
    if (!collectionView || !collectionView.superview) {
        return;
    }

    CGRect frame = collectionView.frame;
    CGSize boundsSize = listController.view.bounds.size;
    if (boundsSize.height <= boundsSize.width) {
        return;
    }
    NSMutableDictionary *heightMap =
        axs_hg999_viewportHeightMap(listController, boundsSize);
    NSString *key = [NSString stringWithFormat:@"%.1f-%.1f",
                     boundsSize.width, boundsSize.height];
    CGFloat originalHeight = [heightMap[key] doubleValue];
    if (originalHeight <= 0.0) {
        if (frame.size.height <= 0.0) {
            return;
        }
        if (frame.size.height < boundsSize.height - 1.0) {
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
    BOOL isActiveList = activeFeedController == feedController &&
        axs_hg999_findActiveHomeFeedListController(feedController, 0) == listController;
    BOOL enabled = isActiveList &&
                   [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] &&
                   axs_hg999_isVideoFullscreenEnabled();
    CGFloat targetHeight = enabled ? boundsSize.height : originalHeight;
    if (targetHeight <= 0.0) {
        targetHeight = frame.size.height;
    }
    if (fabs(frame.size.height - targetHeight) <= 0.5) {
        return;
    }

    NSIndexPath *currentIndexPath =
        axs_hg999_currentVideoIndexPath(collectionView);
    frame.size.height = targetHeight;
    collectionView.frame = frame;
    [collectionView.collectionViewLayout invalidateLayout];
    [collectionView setNeedsLayout];
    [collectionView layoutIfNeeded];

    if (currentIndexPath) {
        __weak UICollectionView *weakCollectionView = collectionView;
        __weak UIViewController *weakListController = listController;
        dispatch_async(dispatch_get_main_queue(), ^{
            UICollectionView *currentCollection = weakCollectionView;
            UIViewController *currentList = weakListController;
            SSTabBarController *rootController =
                axs_hg999_layoutRootTabBarController();
            UIViewController *activeFeedController = axs_hg999_homePortraitFeedController();
            UIViewController *feedController = rootController
                ? axs_hg999_findVideoFeedController(rootController, 0) : nil;
            if (!currentCollection || !currentList || !feedController ||
                activeFeedController != feedController ||
                axs_hg999_findActiveHomeFeedListController(feedController, 0) != currentList) {
                return;
            }
            if (currentIndexPath.section < [currentCollection numberOfSections] &&
                currentIndexPath.item <
                    [currentCollection numberOfItemsInSection:currentIndexPath.section]) {
                [currentCollection scrollToItemAtIndexPath:currentIndexPath
                                          atScrollPosition:UICollectionViewScrollPositionTop
                                                  animated:NO];
            }
        });
    }
}

// 在原生布局完成后更新首页视频集合的可视高度。
%hook FQVShortVideoListViewController

- (void)viewDidAppear:(BOOL)animated {
    %orig;
    UIViewController *listController = (UIViewController *)self;
    SSTabBarController *rootController = axs_hg999_layoutRootTabBarController();
    UIViewController *feedController = rootController
        ? axs_hg999_findVideoFeedController(rootController, 0) : nil;
    UIViewController *activeFeedController = axs_hg999_homePortraitFeedController();
    UIViewController *activeListController = activeFeedController
        ? axs_hg999_findActiveHomeFeedListController(feedController, 0) : nil;
    if (feedController && activeFeedController == feedController &&
        activeListController == listController &&
        [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] &&
        axs_hg999_isVideoFullscreenEnabled()) {
        axs_hg999_refreshVideoFeedLayout();
    }
}

- (void)viewDidLayoutSubviews {
    %orig;
    UIViewController *listController = (UIViewController *)self;
    SSTabBarController *tabController = axs_hg999_layoutRootTabBarController();
    UIViewController *feedController = tabController
        ? axs_hg999_findVideoFeedController(tabController, 0) : nil;
    if (feedController &&
        axs_hg999_isHomeFeedListController(listController, feedController)) {
        axs_hg999_updateVideoListViewport(listController);
    }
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

// 弱归属与可选几何快照分开：未挂载 surface 或尺寸已齐时也要接收播放器回调。
@interface AxsHG999PlayerRenderGeometry : NSObject
@property (nonatomic, weak) UIView *containerView;
@property (nonatomic, weak) UIView *containerSuperview;
@property (nonatomic, weak) UIView *renderView;
@property (nonatomic, weak) UIView *renderSuperview;
@property (nonatomic, assign) AxsHG999PlayerRects baseline;
@property (nonatomic, assign) AxsHG999PlayerRects applied;
@end

@implementation AxsHG999PlayerRenderGeometry
@end

@interface AxsHG999PlayerRenderBinding : NSObject
@property (nonatomic, weak) UIView *owner;
@property (nonatomic, weak) UIView *player;
@property (nonatomic, weak) UIView *mediaContainer;
@property (nonatomic, weak) UIView *mediaSuperview;
@property (nonatomic, strong) AxsHG999PlayerRenderGeometry *geometry;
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

static BOOL axs_hg999_readPlayerRects(id player,
                                      UIView *mediaContainer,
                                      UIView *containerView,
                                      UIView *renderView,
                                      AxsHG999PlayerRects *rects) {
    if (!rects || !axs_hg999_playerCacheSelectorsAvailable(player) ||
        !mediaContainer || !containerView || !renderView) {
        return NO;
    }
    rects->playerCache =
        ((CGRect (*)(id, SEL))objc_msgSend)(player, @selector(playerViewFrame));
    rects->containerCache =
        ((CGRect (*)(id, SEL))objc_msgSend)(player, @selector(containerViewFrame));
    rects->containerFrame = containerView.frame;
    rects->renderFrame = renderView.frame;
    rects->mediaContainerFrame = mediaContainer.frame;
    rects->playerViewFrame = ((UIView *)player).frame;
    return YES;
}

static void axs_hg999_writePlayerCaches(id player, AxsHG999PlayerRects rects) {
    if (!axs_hg999_playerCacheSelectorsAvailable(player)) {
        return;
    }
    CGRect currentPlayerCache =
        ((CGRect (*)(id, SEL))objc_msgSend)(player, @selector(playerViewFrame));
    CGRect currentContainerCache =
        ((CGRect (*)(id, SEL))objc_msgSend)(player, @selector(containerViewFrame));
    if (!CGRectEqualToRect(currentPlayerCache, rects.playerCache)) {
        ((void (*)(id, SEL, CGRect))objc_msgSend)(
            player, @selector(setPlayerViewFrame:), rects.playerCache);
    }
    if (!CGRectEqualToRect(currentContainerCache, rects.containerCache)) {
        ((void (*)(id, SEL, CGRect))objc_msgSend)(
            player, @selector(setContainerViewFrame:), rects.containerCache);
    }
}

static CGRect axs_hg999_fullscreenRenderRect(CGRect cellBounds) {
    return CGRectMake(0.0, 0.0, cellBounds.size.width, cellBounds.size.height);
}

static UIView *axs_hg999_renderViewForSelector(UIView *view, SEL selector) {
    return [view respondsToSelector:selector]
        ? ((id (*)(id, SEL))objc_msgSend)(view, selector) : nil;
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
        axs_hg999_renderViewForSelector(owner, @selector(vPlayer)) == playerView &&
        axs_hg999_renderViewForSelector(owner, @selector(playerSuperView)) == mediaContainer;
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

static void axs_hg999_clearPlayerRenderBinding(AxsHG999PlayerRenderBinding *binding) {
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

static void axs_hg999_restorePlayerRenderGeometry(AxsHG999PlayerRenderBinding *binding) {
    AxsHG999PlayerRenderGeometry *state = binding.geometry;
    binding.geometry = nil;
    UIView *owner = binding.owner;
    UIView *playerView = binding.player;
    if (!state || !playerView || axs_hg999_playerRenderBinding(playerView) != binding) {
        return;
    }

    // player仍持有本binding时，先独立恢复仍等于插件写值的缓存；
    // owner已释放或media parent变化时，跳过不再归属旧cell的UIView frame。
    if (axs_hg999_playerCacheSelectorsAvailable(playerView)) {
        AxsHG999PlayerRects restored = state.baseline;
        CGRect playerCache =
            ((CGRect (*)(id, SEL))objc_msgSend)(playerView, @selector(playerViewFrame));
        CGRect containerCache =
            ((CGRect (*)(id, SEL))objc_msgSend)(playerView, @selector(containerViewFrame));
        restored.playerCache = axs_hg999_originalPlayerRect(
            state.baseline.playerCache, state.applied.playerCache, playerCache);
        restored.containerCache = axs_hg999_originalPlayerRect(
            state.baseline.containerCache, state.applied.containerCache, containerCache);
        axs_hg999_writePlayerCaches(playerView, restored);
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
    UIView *containerView = axs_hg999_renderViewForSelector(playerView, @selector(playerViewContainerView));
    UIView *renderView = axs_hg999_renderViewForSelector(playerView, @selector(playerView));
    if (axs_hg999_playerRenderSurfaceMatches(state, containerView, renderView)) {
        axs_hg999_restorePlayerRenderFrame(containerView, state.baseline.containerFrame,
                                         state.applied.containerFrame);
        if (axs_hg999_playerRenderBindingMatches(binding) &&
            axs_hg999_playerRenderSurfaceMatches(state, containerView, renderView) &&
            axs_hg999_renderViewForSelector(playerView, @selector(playerView)) == renderView) {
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
        if (ownsPlayer) {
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
    UIView *containerView = axs_hg999_renderViewForSelector(
        playerView, @selector(playerViewContainerView));
    UIView *renderView = axs_hg999_renderViewForSelector(playerView, @selector(playerView));
    if (!containerView || !renderView) {
        return;
    }
    AxsHG999PlayerRects current = {};
    if (!axs_hg999_readPlayerRects(playerView, mediaContainer, containerView,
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
    axs_hg999_writePlayerCaches(playerView, target);
    // cell事件需要先通知原生FQVPlayer；post-layout事件已执行过%orig，
    // 此时再调用会重复进入同一原生布局链，且其后帧写入更难形成闭合顺序。
    if (!playerLayoutCompleted) {
        ((void (*)(id, SEL))objc_msgSend)(playerView, @selector(updatePlayerLayout));
    }
    if (!axs_hg999_playerRenderBindingMatches(binding) ||
        axs_hg999_renderViewForSelector(playerView, @selector(playerViewContainerView)) != containerView ||
        axs_hg999_renderViewForSelector(playerView, @selector(playerView)) != renderView) {
        return;
    }
    containerView.frame = targetFrame;
    [containerView setNeedsLayout];
    [containerView layoutIfNeeded];
    if (axs_hg999_playerRenderBindingMatches(binding) &&
        axs_hg999_renderViewForSelector(playerView, @selector(playerView)) == renderView) {
        [renderView setNeedsLayout];
        [renderView layoutIfNeeded];
    }

    // 原生 updatePlayerLayout/layoutSubviews 可能重设私有 renderer frame；
    // 仅当 frame 仍是本轮原生基线或插件上次值时，才将实际视频面同步到 portrait cell bounds。
    CGRect currentRenderFrame = renderView.frame;
    BOOL rendererFrameOwned =
        CGRectEqualToRect(currentRenderFrame, state.baseline.renderFrame) ||
        CGRectEqualToRect(currentRenderFrame, state.applied.renderFrame) ||
        (playerLayoutCompleted && !state.hasApplied &&
         CGRectEqualToRect(currentRenderFrame, targetFrame));
    if (rendererFrameOwned &&
        !CGRectEqualToRect(currentRenderFrame, targetFrame) &&
        axs_hg999_playerRenderBindingMatches(binding) &&
        axs_hg999_renderViewForSelector(playerView, @selector(playerView)) == renderView) {
        renderView.frame = targetFrame;
        [renderView setNeedsLayout];
        [renderView layoutIfNeeded];
    }

    AxsHG999PlayerRects applied = {};
    if (axs_hg999_playerRenderBindingMatches(binding) &&
        axs_hg999_renderViewForSelector(playerView, @selector(playerViewContainerView)) == containerView &&
        axs_hg999_renderViewForSelector(playerView, @selector(playerView)) == renderView &&
        axs_hg999_readPlayerRects(playerView, mediaContainer, containerView, renderView, &applied)) {
        state.applied = applied;
    }
}

static BOOL axs_hg999_isActiveHomeFeedCell(UIView *cellView) {
    SSTabBarController *rootController = axs_hg999_layoutRootTabBarController();
    UIViewController *feedController = rootController
        ? axs_hg999_findVideoFeedController(rootController, 0) : nil;
    UIViewController *activeFeedController = axs_hg999_homePortraitFeedController();
    UIViewController *activeListController = activeFeedController
        ? axs_hg999_findActiveHomeFeedListController(feedController, 0) : nil;
    return rootController && feedController && activeFeedController == feedController &&
        activeListController && activeListController.isViewLoaded &&
        [cellView isDescendantOfView:activeListController.view] &&
        axs_hg999_videoPlayerCellIsPortrait(cellView) &&
        [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] &&
        axs_hg999_isVideoFullscreenEnabled();
}

// cell布局与原生播放器晚布局均从此处决策；仅几何确实改变时才创建快照。
static void axs_hg999_coordinateCellPlayerRender(UIView *cellView, BOOL forceRestore,
                                                 BOOL playerLayoutCompleted) {
    if (!cellView) {
        return;
    }
    UIView *playerView = axs_hg999_renderViewForSelector(cellView, @selector(vPlayer));
    UIView *mediaContainer = axs_hg999_renderViewForSelector(cellView, @selector(playerSuperView));
    AxsHG999PlayerRenderBinding *binding = axs_hg999_playerRenderBinding(cellView);
    AxsHG999PlayerRenderBinding *playerBinding = axs_hg999_playerRenderBinding(playerView);
    AxsHG999PlayerRenderBinding *guard = axs_hg999_playerRenderGuard(cellView);
    if (!guard) {
        guard = axs_hg999_playerRenderGuard(playerView);
    }
    BOOL active = !forceRestore && axs_hg999_isActiveHomeFeedCell(cellView);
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
        axs_hg999_applyBoundPlayerRenderGeometry(binding, playerLayoutCompleted);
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
    AxsHG999PlayerRenderBinding *binding = axs_hg999_playerRenderBinding((UIView *)self);
    if (!binding) {
        binding = axs_hg999_playerRenderGuard((UIView *)self);
    }
    UIView *owner = binding.owner;
    if (owner && binding.player == (UIView *)self) {
        axs_hg999_coordinateCellPlayerRender(owner, NO, YES);
    }
}

%end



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
@property (nonatomic, assign) CGRect cellBounds;
@property (nonatomic, assign) CGRect baseline;
@property (nonatomic, assign) CGRect applied;
@property (nonatomic, assign) BOOL hasApplied;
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

static void axs_hg999_restoreCellControlGeometry(UIView *cellView) {
    AxsHG999PlayerControlGeometry *state = axs_hg999_cellControlGeometry(cellView);
    if (!state) {
        return;
    }
    UIView *controlView = state.controlView;
    BOOL sameBinding = state.owner == cellView && controlView &&
                       controlView.superview == state.superview && state.superview;
    if (state.hasApplied && sameBinding &&
        axs_hg999_shouldRestorePlayerControlRect(state.cellBounds, cellView.bounds,
                                                  controlView.frame, state.applied)) {
        CGRect restored = axs_hg999_originalPlayerRect(state.baseline, state.applied,
                                                       controlView.frame);
        if (!CGRectEqualToRect(restored, controlView.frame)) {
            controlView.frame = restored;
            [controlView setNeedsLayout];
            [controlView layoutIfNeeded];
        }
    }
    // On disable/reuse, native layout is authoritative. Never replay a stale snapshot
    // after the cell bounds or control-view identity/parent changed.
    axs_hg999_clearPlayerControlGeometry(cellView, state);
}

static void axs_hg999_applyPlayerControlGeometry(UIView *cellView,
                                                  UIView *controlView,
                                                  CGFloat originalHeight) {
    if (!cellView || !controlView || originalHeight <= 0.0) {
        return;
    }
    AxsHG999PlayerControlGeometry *state = axs_hg999_cellControlGeometry(cellView);
    if (state && (state.owner != cellView || state.controlView != controlView ||
                  state.superview != controlView.superview)) {
        axs_hg999_restoreCellControlGeometry(cellView);
        state = nil;
    }

    CGRect current = controlView.frame;
    // The saved baseline is the pre-plugin frame constrained to the native
    // content viewport, never the already-expanded full-height UI root.
    CGRect baseline = axs_hg999_playerControlRect(current, originalHeight);
    if (state && state.hasApplied && CGRectEqualToRect(current, state.applied)) {
        baseline = state.baseline;
    }
    CGRect target = axs_hg999_playerControlRect(baseline, originalHeight);
    // Origin and width track native layout; only the vertical extent is capped.
    target.origin = current.origin;
    target.size.width = current.size.width;
    if (CGRectEqualToRect(current, target)) {
        if (state) {
            axs_hg999_clearPlayerControlGeometry(cellView, state);
        }
        return;
    }

    if (!state) {
        state = [AxsHG999PlayerControlGeometry new];
        state.owner = cellView;
        state.controlView = controlView;
        state.superview = controlView.superview;
    }
    state.cellBounds = cellView.bounds;
    state.baseline = baseline;
    state.applied = target;
    state.hasApplied = YES;
    objc_setAssociatedObject(cellView, &axs_hg999_playerControlGeometryKey, state,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);

    // Resize the real overlay root once and let UIKit relayout its descendants.
    // Do not hand-adjust buttons, interaction lists, or the progress bar.
    controlView.frame = target;
    [controlView setNeedsLayout];
    [controlView layoutIfNeeded];
}

static void axs_hg999_restorePlayerControlInset(UIView *controlView) {
    if (!controlView) {
        return;
    }
    NSNumber *previousInset = objc_getAssociatedObject(
        controlView, &axs_hg999_lastControlInsetKey);
    SEL setInsetSelector = @selector(setContentInsetBottom:);
    if (!previousInset || ![controlView respondsToSelector:setInsetSelector]) {
        return;
    }
    if (fabs(previousInset.doubleValue) > 0.5) {
        ((void (*)(id, SEL, double))objc_msgSend)(controlView, setInsetSelector, 0.0);
    }
    objc_setAssociatedObject(controlView, &axs_hg999_lastControlInsetKey, @(0.0),
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 视频 cell 加高后只扩展视频画面，互动控件仍停在透明底栏上方。
%hook FQVShortVideoPlayerCellView

- (void)layoutSubviews {
    %orig;
    UIView *cellView = (UIView *)self;
    SSTabBarController *rootController = axs_hg999_layoutRootTabBarController();
    UIViewController *feedController = rootController
        ? axs_hg999_findVideoFeedController(rootController, 0) : nil;
    UIViewController *activeFeedController = axs_hg999_homePortraitFeedController();
    UIViewController *listController = feedController
        ? axs_hg999_findHomeFeedListController(feedController, feedController, 0) : nil;
    BOOL isHomeFeedCell = rootController && feedController && listController &&
        listController.isViewLoaded &&
        [cellView isDescendantOfView:listController.view];
    BOOL enabled = isHomeFeedCell && activeFeedController == feedController &&
                   [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] &&
                   axs_hg999_isVideoFullscreenEnabled();
    if (!enabled) {
        // %orig has already run; release only a still-owned overlay clamp.
        axs_hg999_restoreCellControlGeometry(cellView);
    }

    axs_hg999_coordinateCellPlayerRender(cellView, NO, NO);

    UIView *controlView =
        ((id (*)(id, SEL))objc_msgSend)(self, @selector(vPlayerControlView));
    if (controlView) {
        CGFloat originalHeight = 0.0;
        if (listController && listController.isViewLoaded) {
            NSMutableDictionary *heightMap = axs_hg999_viewportHeightMap(
                listController, listController.view.bounds.size);
            NSString *key = [NSString stringWithFormat:@"%.1f-%.1f",
                             listController.view.bounds.size.width,
                             listController.view.bounds.size.height];
            originalHeight = [heightMap[key] doubleValue];
        }
        CGFloat bottomInset = enabled && originalHeight > 0.0
            ? MAX(0.0, cellView.bounds.size.height - originalHeight)
            : 0.0;
        if (enabled && originalHeight > 0.0) {
            axs_hg999_applyPlayerControlGeometry(cellView, controlView, originalHeight);
            // The root is now clamped to the native viewport. A positive delta here
            // would apply the old 90pt compensation a second time, so clear it.
            bottomInset = 0.0;
        }
        NSNumber *previousInset = objc_getAssociatedObject(
            controlView, &axs_hg999_lastControlInsetKey);
        if ([controlView respondsToSelector:@selector(setContentInsetBottom:)] &&
            (enabled || previousInset) &&
            (!previousInset || fabs(previousInset.doubleValue - bottomInset) > 0.5)) {
            ((void (*)(id, SEL, double))objc_msgSend)(
                controlView, @selector(setContentInsetBottom:), bottomInset);
            objc_setAssociatedObject(controlView, &axs_hg999_lastControlInsetKey,
                                     @(bottomInset), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
}

- (void)resetToRecycle {
    UIView *cellView = (UIView *)self;
    AxsHG999PlayerRenderBinding *recyclingBinding =
        axs_hg999_playerRenderBinding(cellView);
    axs_hg999_coordinateCellPlayerRender(cellView, YES, NO);
    axs_hg999_restoreCellControlGeometry(cellView);
    UIView *controlView =
        ((id (*)(id, SEL))objc_msgSend)(self, @selector(vPlayerControlView));
    axs_hg999_restorePlayerControlInset(controlView);
    @try {
        %orig;
    } @finally {
        // 保持 recycling 闸贯穿原生拆卸；结束后仅清旧弱链接，不恢复或新建快照。
        if (recyclingBinding) {
            axs_hg999_clearPlayerRenderBinding(recyclingBinding);
            recyclingBinding.geometry = nil;
            recyclingBinding.recycling = NO;
        }
    }
}

%end

// IGList 以 collectionContext 的容器大小作为视频分页高度；跟随整屏视口重算。
%hook FQVShortVideoSectionController

- (CGSize)sizeForItemAtIndex:(NSInteger)index {
    CGSize originalSize = %orig;
    id collectionContext =
        ((id (*)(id, SEL))objc_msgSend)(self, @selector(collectionContext));
    UIViewController *listController = collectionContext
        ? ((id (*)(id, SEL))objc_msgSend)(collectionContext, @selector(viewController))
        : nil;
    UIViewController *feedController = axs_hg999_homePortraitFeedController();
    SEL modelSelector = NSSelectorFromString(@"model");
    id dataModel = [self respondsToSelector:modelSelector]
        ? ((id (*)(id, SEL))objc_msgSend)(self, modelSelector) : nil;
    if (!listController || !feedController ||
        axs_hg999_findActiveHomeFeedListController(feedController, 0) != listController ||
        !axs_hg999_videoModelIsPortrait(dataModel) ||
        ![[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] ||
        !axs_hg999_isVideoFullscreenEnabled()) {
        return originalSize;
    }

    CGSize fullScreenSize = listController.view.bounds.size;
    originalSize.height = fullScreenSize.height;
    return originalSize;
}

%end

// 只恢复当前 collection 可见的播放器 cell；横屏或未知方向由协调器保持原生几何。
static void axs_hg999_reconcileVisiblePlayerCell(UIView *view, Class playerCellClass) {
    if (!view) {
        return;
    }
    if ([view isKindOfClass:playerCellClass]) {
        axs_hg999_coordinateCellPlayerRender(view, NO, NO);
        return;
    }
    for (UIView *child in view.subviews) {
        axs_hg999_reconcileVisiblePlayerCell(child, playerCellClass);
    }
}

static void axs_hg999_refreshVisiblePlayerRenderCells(UIViewController *listController) {
    if (!listController.isViewLoaded) {
        return;
    }
    UICollectionView *collectionView =
        axs_hg999_findVideoCollectionView(listController.view, 0);
    Class playerCellClass = objc_getClass("FQVShortVideoPlayerCellView");
    if (!collectionView || !playerCellClass) {
        return;
    }
    for (UICollectionViewCell *cell in collectionView.visibleCells) {
        axs_hg999_reconcileVisiblePlayerCell(cell, playerCellClass);
    }
}

// 设置开关或返回首页后请求当前短视频列表和可见竖屏 renderer 重新布局。
void axs_hg999_refreshVideoFeedLayout(void) {
    void (^refresh)(void) = ^{
        SSTabBarController *rootController = axs_hg999_layoutRootTabBarController();
        UIViewController *activeFeedController = axs_hg999_homePortraitFeedController();
        UIViewController *feedController = activeFeedController ?:
            (rootController ? axs_hg999_findVideoFeedController(rootController, 0) : nil);
        if (!feedController) {
            return;
        }
        UIViewController *listController = activeFeedController
            ? axs_hg999_findActiveHomeFeedListController(feedController, 0)
            : axs_hg999_findHomeFeedListController(feedController, feedController, 0);
        if (listController.isViewLoaded) {
            [listController.view setNeedsLayout];
            [listController.view layoutIfNeeded];
            axs_hg999_updateVideoListViewport(listController);

            BOOL fullscreenPortraitFeed = activeFeedController == feedController &&
                [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] &&
                axs_hg999_isVideoFullscreenEnabled();
            if (fullscreenPortraitFeed) {
                UICollectionView *collectionView =
                    axs_hg999_findVideoCollectionView(listController.view, 0);
                [collectionView.collectionViewLayout invalidateLayout];
                [collectionView setNeedsLayout];
                [collectionView layoutIfNeeded];
                axs_hg999_refreshVisiblePlayerRenderCells(listController);
            }
        }
    };
    if ([NSThread isMainThread]) {
        refresh();
    } else {
        dispatch_async(dispatch_get_main_queue(), refresh);
    }
}
