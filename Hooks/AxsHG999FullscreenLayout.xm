#import <objc/message.h>
#import <objc/runtime.h>

#import "AxsHG999Private.h"

static char axs_hg999_nativeViewportHeightsKey;
static char axs_hg999_nativeViewportGapKey;
static char axs_hg999_lastControlInsetKey;
static char axs_hg999_playerControlGeometryKey;
static char axs_hg999_playerRenderGeometryKey;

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
        axs_hg999_findHomeFeedListController(feedController, feedController, 0) != listController) {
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
    BOOL enabled = activeFeedController == feedController &&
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
            UIViewController *feedController = rootController
                ? axs_hg999_findVideoFeedController(rootController, 0) : nil;
            if (!currentCollection || !currentList || !feedController ||
                axs_hg999_findHomeFeedListController(feedController, feedController, 0) != currentList) {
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

- (void)viewDidLayoutSubviews {
    %orig;
    UIViewController *listController = (UIViewController *)self;
    SSTabBarController *tabController = axs_hg999_layoutRootTabBarController();
    UIViewController *feedController = tabController
        ? axs_hg999_findVideoFeedController(tabController, 0) : nil;
    if (feedController &&
        axs_hg999_findHomeFeedListController(feedController, feedController, 0) == listController) {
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

// Snapshot is shared through weak associations with cell/player. It never retains views.
@interface AxsHG999PlayerRenderGeometry : NSObject
@property (nonatomic, weak) UIView *owner;
@property (nonatomic, weak) UIView *player;
@property (nonatomic, weak) UIView *mediaContainer;
@property (nonatomic, weak) UIView *containerView;
@property (nonatomic, weak) UIView *renderView;
@property (nonatomic, assign) AxsHG999PlayerRects baseline;
@property (nonatomic, assign) AxsHG999PlayerRects applied;
@property (nonatomic, assign) BOOL hasApplied;
@end

@implementation AxsHG999PlayerRenderGeometry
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

static AxsHG999PlayerRenderGeometry *axs_hg999_cellRenderGeometry(UIView *cellView) {
    id value = objc_getAssociatedObject(cellView, &axs_hg999_playerRenderGeometryKey);
    return [value isKindOfClass:[AxsHG999PlayerRenderGeometry class]]
        ? (AxsHG999PlayerRenderGeometry *)value : nil;
}

static AxsHG999PlayerRenderGeometry *axs_hg999_playerRenderGeometry(id player) {
    id value = objc_getAssociatedObject(player, &axs_hg999_playerRenderGeometryKey);
    return [value isKindOfClass:[AxsHG999PlayerRenderGeometry class]]
        ? (AxsHG999PlayerRenderGeometry *)value : nil;
}

static void axs_hg999_clearPlayerRenderGeometry(AxsHG999PlayerRenderGeometry *state) {
    UIView *owner = state.owner;
    UIView *player = state.player;
    if (owner && objc_getAssociatedObject(owner, &axs_hg999_playerRenderGeometryKey) == state) {
        objc_setAssociatedObject(owner, &axs_hg999_playerRenderGeometryKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (player && objc_getAssociatedObject(player, &axs_hg999_playerRenderGeometryKey) == state) {
        objc_setAssociatedObject(player, &axs_hg999_playerRenderGeometryKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

static void axs_hg999_restorePlayerRenderGeometry(
    AxsHG999PlayerRenderGeometry *state) {
    if (!state) {
        return;
    }
    // Drop both owner links first, but retain this local state while restoring.
    // The cache restore is independent of view availability after renderer teardown.
    axs_hg999_clearPlayerRenderGeometry(state);
    UIView *playerView = state.player;
    AxsHG999PlayerRects current = {};
    BOOL haveCaches = axs_hg999_playerCacheSelectorsAvailable(playerView);
    if (haveCaches) {
        current.playerCache =
            ((CGRect (*)(id, SEL))objc_msgSend)(playerView, @selector(playerViewFrame));
        current.containerCache =
            ((CGRect (*)(id, SEL))objc_msgSend)(playerView, @selector(containerViewFrame));
        AxsHG999PlayerRects restored = state.baseline;
        restored.playerCache = axs_hg999_originalPlayerRect(
            state.baseline.playerCache, state.applied.playerCache, current.playerCache);
        restored.containerCache = axs_hg999_originalPlayerRect(
            state.baseline.containerCache, state.applied.containerCache,
            current.containerCache);
        if (!CGRectEqualToRect(restored.playerCache, current.playerCache) ||
            !CGRectEqualToRect(restored.containerCache, current.containerCache)) {
            axs_hg999_writePlayerCaches(playerView, restored);
        }
    }

    UIView *containerView = state.containerView;
    UIView *renderView = state.renderView;
    BOOL sameBinding = NO;
    if (playerView && [playerView respondsToSelector:@selector(playerViewContainerView)] &&
        [playerView respondsToSelector:@selector(playerView)]) {
        UIView *currentContainerView = ((id (*)(id, SEL))objc_msgSend)(
            playerView, @selector(playerViewContainerView));
        UIView *currentRenderView = ((id (*)(id, SEL))objc_msgSend)(
            playerView, @selector(playerView));
        sameBinding = containerView == state.containerView &&
                      renderView == state.renderView &&
                      currentContainerView == containerView &&
                      currentRenderView == renderView;
    }
    if (state.hasApplied && sameBinding && containerView && renderView) {
        BOOL cachesStillOurs = haveCaches &&
            CGRectEqualToRect(current.playerCache, state.applied.playerCache) &&
            CGRectEqualToRect(current.containerCache, state.applied.containerCache);
        if (cachesStillOurs &&
            [playerView respondsToSelector:@selector(updatePlayerLayout)]) {
            ((void (*)(id, SEL))objc_msgSend)(playerView,
                                              @selector(updatePlayerLayout));
        }
        CGRect restoreContainer = axs_hg999_originalPlayerRect(
            state.baseline.containerFrame, state.applied.containerFrame,
            containerView.frame);
        CGRect restoreRender = axs_hg999_originalPlayerRect(
            state.baseline.renderFrame, state.applied.renderFrame, renderView.frame);
        if (!CGRectEqualToRect(restoreContainer, containerView.frame)) {
            containerView.frame = restoreContainer;
            [containerView setNeedsLayout];
            [containerView layoutIfNeeded];
        }
        if (!CGRectEqualToRect(restoreRender, renderView.frame)) {
            renderView.frame = restoreRender;
            [renderView setNeedsLayout];
            [renderView layoutIfNeeded];
        }
    }

    UIView *mediaContainer = state.mediaContainer;
    if (state.hasApplied && mediaContainer) {
        CGRect restoreMedia = axs_hg999_originalPlayerRect(
            state.baseline.mediaContainerFrame, state.applied.mediaContainerFrame,
            mediaContainer.frame);
        if (!CGRectEqualToRect(restoreMedia, mediaContainer.frame)) {
            mediaContainer.frame = restoreMedia;
            [mediaContainer setNeedsLayout];
            [mediaContainer layoutIfNeeded];
        }
    }
    if (state.hasApplied && playerView) {
        CGRect restorePlayer = axs_hg999_originalPlayerRect(
            state.baseline.playerViewFrame, state.applied.playerViewFrame,
            playerView.frame);
        if (!CGRectEqualToRect(restorePlayer, playerView.frame)) {
            playerView.frame = restorePlayer;
            [playerView setNeedsLayout];
            [playerView layoutIfNeeded];
        }
    }
}

static void axs_hg999_restoreCellRenderGeometry(UIView *cellView) {
    AxsHG999PlayerRenderGeometry *state = axs_hg999_cellRenderGeometry(cellView);
    if (!state) {
        return;
    }
    // The cache pair is restored independently of surface lookup: a torn-down render
    // subtree must not strand plugin-written CGRect caches or its associated snapshot.
    axs_hg999_restorePlayerRenderGeometry(state);
}

static void axs_hg999_applyPlayerRenderGeometry(UIView *cellView,
                                                 UIView *mediaContainer,
                                                 UIView *playerView,
                                                 CGRect targetFrame) {
    UIView *containerView = nil;
    UIView *renderView = nil;
    AxsHG999PlayerRenderGeometry *state = axs_hg999_cellRenderGeometry(cellView);
    AxsHG999PlayerRenderGeometry *playerState = axs_hg999_playerRenderGeometry(playerView);
    if (state && (state.owner != cellView || state.player != playerView ||
                  state.mediaContainer != mediaContainer)) {
        axs_hg999_restorePlayerRenderGeometry(state);
        state = nil;
        playerState = nil;
    }
    if (playerState && playerState != state) {
        axs_hg999_restorePlayerRenderGeometry(playerState);
        state = nil;
    }
    if (!axs_hg999_playerRenderSelectorsAvailable(playerView) || !mediaContainer) {
        if (state) {
            axs_hg999_restorePlayerRenderGeometry(state);
        }
        return;
    }
    containerView = ((id (*)(id, SEL))objc_msgSend)(
        playerView, @selector(playerViewContainerView));
    renderView = ((id (*)(id, SEL))objc_msgSend)(playerView, @selector(playerView));
    if (!containerView || !renderView) {
        if (state) {
            axs_hg999_restorePlayerRenderGeometry(state);
        }
        return;
    }
    if (state && (state.containerView != containerView ||
                  state.renderView != renderView)) {
        axs_hg999_restorePlayerRenderGeometry(state);
        state = nil;
        playerState = nil;
    }

    AxsHG999PlayerRects current = {};
    if (!axs_hg999_readPlayerRects(playerView, mediaContainer, containerView,
                                   renderView, &current)) {
        return;
    }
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
    if (!needsChange) {
        return;
    }

    if (state) {
        state.baseline.playerCache = axs_hg999_originalPlayerRect(
            state.baseline.playerCache, state.applied.playerCache, current.playerCache);
        state.baseline.containerCache = axs_hg999_originalPlayerRect(
            state.baseline.containerCache, state.applied.containerCache,
            current.containerCache);
        state.baseline.containerFrame = axs_hg999_originalPlayerRect(
            state.baseline.containerFrame, state.applied.containerFrame,
            current.containerFrame);
        state.baseline.renderFrame = axs_hg999_originalPlayerRect(
            state.baseline.renderFrame, state.applied.renderFrame, current.renderFrame);
        state.baseline.mediaContainerFrame = axs_hg999_originalPlayerRect(
            state.baseline.mediaContainerFrame, state.applied.mediaContainerFrame,
            current.mediaContainerFrame);
        state.baseline.playerViewFrame = axs_hg999_originalPlayerRect(
            state.baseline.playerViewFrame, state.applied.playerViewFrame,
            current.playerViewFrame);
    } else {
        state = [AxsHG999PlayerRenderGeometry new];
        state.owner = cellView;
        state.player = playerView;
        state.mediaContainer = mediaContainer;
        state.containerView = containerView;
        state.renderView = renderView;
        state.baseline = current;
    }

    // Snapshot all pre-change geometry before enlarging the outer wrapper.
    mediaContainer.frame = cellView.bounds;
    playerView.frame = mediaContainer.bounds;
    axs_hg999_writePlayerCaches(playerView, target);
    ((void (*)(id, SEL))objc_msgSend)(playerView, @selector(updatePlayerLayout));
    containerView.frame = targetFrame;
    [containerView setNeedsLayout];
    [containerView layoutIfNeeded];
    [renderView setNeedsLayout];
    [renderView layoutIfNeeded];

    AxsHG999PlayerRects applied = state.applied;
    axs_hg999_readPlayerRects(playerView, mediaContainer, containerView,
                              renderView, &applied);
    state.applied = applied;
    state.hasApplied = YES;
    objc_setAssociatedObject(cellView, &axs_hg999_playerRenderGeometryKey, state,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    objc_setAssociatedObject(playerView, &axs_hg999_playerRenderGeometryKey, state,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

static CGRect axs_hg999_fullscreenRenderRect(CGRect cellBounds) {
    return CGRectMake(0.0, 0.0, cellBounds.size.width, cellBounds.size.height);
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

    UIView *mediaContainer =
        ((id (*)(id, SEL))objc_msgSend)(self, @selector(playerSuperView));
    UIView *playerView = ((id (*)(id, SEL))objc_msgSend)(self, @selector(vPlayer));
    if (enabled && mediaContainer && playerView &&
        playerView.superview == mediaContainer) {
        CGRect renderTargetFrame = axs_hg999_fullscreenRenderRect(cellView.bounds);
        axs_hg999_applyPlayerRenderGeometry(
            cellView, mediaContainer, playerView, renderTargetFrame);
    } else {
        axs_hg999_restoreCellRenderGeometry(cellView);
    }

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
    axs_hg999_restoreCellRenderGeometry(cellView);
    axs_hg999_restoreCellControlGeometry(cellView);
    UIView *controlView =
        ((id (*)(id, SEL))objc_msgSend)(self, @selector(vPlayerControlView));
    axs_hg999_restorePlayerControlInset(controlView);
    %orig;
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
    if (!listController || !feedController ||
        axs_hg999_findHomeFeedListController(feedController, feedController, 0) != listController ||
        ![[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] ||
        !axs_hg999_isVideoFullscreenEnabled()) {
        return originalSize;
    }

    CGSize fullScreenSize = listController.view.bounds.size;
    originalSize.height = fullScreenSize.height;
    return originalSize;
}

%end

// 设置开关后立即请求当前首页列表执行一次布局更新。
void axs_hg999_refreshVideoFeedLayout(void) {
    void (^refresh)(void) = ^{
        SSTabBarController *rootController = axs_hg999_layoutRootTabBarController();
        UIViewController *activeFeedController = axs_hg999_homePortraitFeedController();
        UIViewController *feedController = activeFeedController ?:
            (rootController ? axs_hg999_findVideoFeedController(rootController, 0) : nil);
        if (!feedController) {
            return;
        }
        UIViewController *listController =
            axs_hg999_findHomeFeedListController(feedController, feedController, 0);
        if (listController.isViewLoaded) {
            [listController.view setNeedsLayout];
            [listController.view layoutIfNeeded];
            axs_hg999_updateVideoListViewport(listController);
        }
    };
    if ([NSThread isMainThread]) {
        refresh();
    } else {
        dispatch_async(dispatch_get_main_queue(), refresh);
    }
}
