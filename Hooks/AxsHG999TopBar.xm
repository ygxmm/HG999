#import "AxsHG999Private.h"
#import "AxsHG999TopBarPolicy.h"

static SSVideoSeriesFeedViewController *axs_hg999_homeForTopBar(void) {
    Class homeClass = objc_lookUpClass("SSVideoSeriesFeedViewController");
    if (!homeClass) return nil;
    for (UIViewController *controller in axs_hg999_rootTabBarController().viewControllers) {
        if ([controller isKindOfClass:homeClass]) return (SSVideoSeriesFeedViewController *)controller;
    }
    return nil;
}

static BOOL axs_hg999_readTopBarTypes(NSArray *models, int *types) {
    Class modelClass = objc_lookUpClass("SSBookStoreTabModel");
    if (!modelClass || models.count == 0 || models.count > AXS_HG999_TOP_BAR_LIMIT) return NO;
    NSUInteger index = 0;
    for (SSBookStoreTabModel *model in models) {
        if (![model isKindOfClass:modelClass]) return NO;
        types[index++] = model.tabType;
    }
    return axs_hg999_topBarPlan(types, index, 0).count != 0;
}

static NSString *axs_hg999_topBarKey(NSInteger type) {
    return [NSString stringWithFormat:@"top_bar_item_hidden_%ld", (long)type];
}

static AxsHG999TopBarPlan axs_hg999_requestedTopBarPlan(const int *types, NSUInteger count) {
    uint32_t requested = 0;
    AxsHG999Config *config = [AxsHG999Config axs_hg999_shared];
    for (NSUInteger i = 0; i < count; ++i) {
        id value = [config axs_hg999_valueForKey:axs_hg999_topBarKey(types[i]) defaultValue:@NO];
        if ([value isKindOfClass:NSNumber.class] && [value boolValue]) requested |= 1u << i;
    }
    return axs_hg999_topBarPlan(types, count, requested);
}

NSArray<NSDictionary *> *axs_hg999_topBarItemOptions(void) {
    NSArray<SSBookStoreTabModel *> *models = axs_hg999_homeForTopBar().tabModels;
    int types[AXS_HG999_TOP_BAR_LIMIT] = {};
    if (!axs_hg999_readTopBarTypes(models, types)) return @[];
    NSMutableArray<NSDictionary *> *options = [NSMutableArray arrayWithCapacity:models.count];
    for (NSUInteger i = 0; i < models.count; ++i) {
        NSString *title = models[i].title;
        if (![title isKindOfClass:NSString.class] || !title.length) return @[];
        [options addObject:@{@"type": @(types[i]), @"title": title}];
    }
    return [options copy];
}

static AxsHG999TopBarPlan axs_hg999_topBarOptionPlan(NSInteger type, NSUInteger *index) {
    NSArray *models = axs_hg999_homeForTopBar().tabModels;
    int types[AXS_HG999_TOP_BAR_LIMIT] = {};
    *index = NSNotFound;
    if (!axs_hg999_readTopBarTypes(models, types)) return {};
    for (NSUInteger i = 0; i < models.count; ++i) if (type == types[i]) { *index = i; break; }
    return axs_hg999_requestedTopBarPlan(types, models.count);
}

BOOL axs_hg999_isTopBarItemHidden(NSInteger type) {
    NSUInteger index;
    AxsHG999TopBarPlan plan = axs_hg999_topBarOptionPlan(type, &index);
    return axs_hg999_topBarHidden(plan, index);
}

BOOL axs_hg999_canChangeTopBarItem(NSInteger type) {
    NSUInteger index;
    AxsHG999TopBarPlan plan = axs_hg999_topBarOptionPlan(type, &index);
    return index < plan.count && (plan.visible > 1 || axs_hg999_topBarHidden(plan, index));
}

static void axs_hg999_requestTopBarLayout(void) {
    SSHGBookStoreCategoryTitleView *title = axs_hg999_homeForTopBar().simpleTabView;
    [title setNeedsLayout];
    // Settings can obscure the home page: do not leave the new plan pending until a
    // later incidental scroll/layout. The same layoutSubviews coordinator commits it.
    [title layoutIfNeeded];
}

BOOL axs_hg999_setTopBarItemHidden(NSInteger type, BOOL hidden) {
    NSUInteger index;
    AxsHG999TopBarPlan plan = axs_hg999_topBarOptionPlan(type, &index);
    if (index >= plan.count || (hidden && plan.visible == 1 && !axs_hg999_topBarHidden(plan, index))) return NO;
    if (!axs_hg999_writePreference(axs_hg999_topBarKey(type), @(hidden), NULL)) return NO;
    [[AxsHG999Config axs_hg999_shared] axs_hg999_reload];
    axs_hg999_requestTopBarLayout();
    return YES;
}

@interface AxsHG999TopBarLayout : UICollectionViewFlowLayout
@property (nonatomic, weak) SSHGBookStoreCategoryTitleView *titleView;
@property (nonatomic, strong) UICollectionViewFlowLayout *nativeLayout;
@property (nonatomic, assign) AxsHG999TopBarPlan plan;
@property (nonatomic, assign) AxsHG999TopBarMetrics metrics;
@property (nonatomic, assign) CGPoint nativeOffset;
@property (nonatomic, assign) CGFloat recommendationTrailing;
@property (nonatomic, assign) CGFloat recommendationWidth;
@property (nonatomic, assign) long long nativeIndex;
@property (nonatomic, assign) CGSize committedBoundsSize;
@property (nonatomic, strong) NSHashTable<UIView *> *maskedIndicators;
- (CGRect)axs_hg999_frameAtIndex:(NSUInteger)index;
- (CGPoint)axs_hg999_constrainedContentOffset:(CGPoint)offset;
@end

@implementation AxsHG999TopBarLayout

- (CGRect)axs_hg999_frameAtIndex:(NSUInteger)index {
    CGSize bounds = self.collectionView.bounds.size;
    double x = 0, width = 0;
    if (!axs_hg999_topBarSlot(self.plan, index, bounds.width, self.metrics, &x, &width)) return CGRectZero;
    return CGRectMake(x, 0, width, bounds.height);
}

- (CGSize)collectionViewContentSize {
    CGSize bounds = self.collectionView.bounds.size;
    double extent = axs_hg999_topBarContentWidth(self.plan, self.metrics, bounds.width);
    return CGSizeMake(isfinite(extent) ? extent : bounds.width, bounds.height);
}

- (CGPoint)axs_hg999_constrainedContentOffset:(CGPoint)offset {
    UICollectionView *collection = self.collectionView;
    // Use the owned layout's content size, not a transient native contentSize.
    CGSize content = [self collectionViewContentSize];
    offset.x = axs_hg999_topBarOffset(offset.x, content.width, CGRectGetWidth(collection.bounds));
    return offset;
}
- (BOOL)shouldInvalidateLayoutForBoundsChange:(CGRect)newBounds {
    return !CGSizeEqualToSize(newBounds.size, self.collectionView.bounds.size);
}

- (UICollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section != 0 || (NSUInteger)indexPath.item >= self.plan.count) return nil;
    UICollectionViewLayoutAttributes *attr = [UICollectionViewLayoutAttributes layoutAttributesForCellWithIndexPath:indexPath];
    attr.frame = [self axs_hg999_frameAtIndex:indexPath.item];
    attr.hidden = axs_hg999_topBarHidden(self.plan, indexPath.item);
    return attr;
}

- (NSArray<UICollectionViewLayoutAttributes *> *)layoutAttributesForElementsInRect:(CGRect)rect {
    NSMutableArray<UICollectionViewLayoutAttributes *> *result = [NSMutableArray array];
    for (NSUInteger i = 0; i < self.plan.count; ++i) {
        if (axs_hg999_topBarHidden(self.plan, i)) continue;
        CGRect frame = [self axs_hg999_frameAtIndex:i];
        if (CGRectIntersectsRect(rect, frame)) {
            [result addObject:[self layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:i inSection:0]]];
        }
    }
    return result;
}

@end

static AxsHG999TopBarLayout *axs_hg999_layoutForTopBar(SSHGBookStoreCategoryTitleView *title) {
    UICollectionViewLayout *layout = title.collectionView.collectionViewLayout;
    if (![layout isKindOfClass:AxsHG999TopBarLayout.class]) return nil;
    AxsHG999TopBarLayout *owned = (AxsHG999TopBarLayout *)layout;
    return owned.titleView == title ? owned : nil;
}

static void axs_hg999_restoreTopBarIndicators(AxsHG999TopBarLayout *layout) {
    for (UIView *view in layout.maskedIndicators) {
        if (view.superview == layout.collectionView && view.hidden) view.hidden = NO;
    }
    [layout.maskedIndicators removeAllObjects];
}

static AxsHG999TopBarLayout *axs_hg999_ownedTopBarCollection(UICollectionView *collection) {
    UICollectionViewLayout *candidate = collection.collectionViewLayout;
    if (![candidate isKindOfClass:AxsHG999TopBarLayout.class]) return nil;
    AxsHG999TopBarLayout *layout = (AxsHG999TopBarLayout *)candidate;
    SSHGBookStoreCategoryTitleView *title = layout.titleView;
    if (!layout.plan.hidden || layout.collectionView != collection ||
        title.collectionView != collection || collection.superview != title ||
        collection.delegate != (id)title || collection.dataSource != (id)title ||
        !UIEdgeInsetsEqualToEdgeInsets(collection.adjustedContentInset, UIEdgeInsetsZero)) return nil;
    return layout;
}

static void axs_hg999_normalizeTopBarOffset(UICollectionView *collection) {
    AxsHG999TopBarLayout *layout = axs_hg999_ownedTopBarCollection(collection);
    if (!layout) return;
    CGPoint actual = collection.contentOffset;
    CGPoint expected = [layout axs_hg999_constrainedContentOffset:actual];
    if (!CGPointEqualToPoint(actual, expected))
        [collection setContentOffset:expected animated:NO];
}

static void axs_hg999_updateTopBarIndicators(SSHGBookStoreCategoryTitleView *title) {
    AxsHG999TopBarLayout *layout = axs_hg999_layoutForTopBar(title);
    if (!layout) return;
    if (!axs_hg999_topBarHidden(layout.plan, (NSUInteger)title.selectedIndex)) {
        axs_hg999_restoreTopBarIndicators(layout);
        return;
    }
    for (UIView *view in title.indicators) {
        if ([view isKindOfClass:UIView.class] && view.superview == layout.collectionView && !view.hidden) {
            [layout.maskedIndicators addObject:view];
            view.hidden = YES;
        }
    }
}

static void axs_hg999_observeTopBarPreferences(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [[NSNotificationCenter defaultCenter] addObserverForName:AxsHG999PreferencesChanged
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *notification) {
                axs_hg999_requestTopBarLayout();
            }];
    });
}

static AxsHG999TopBarPlan axs_hg999_homeTopBarPlan(SSHGBookStoreCategoryTitleView *title, AxsHG999TopBarMetrics *metrics) {
    SSVideoSeriesFeedViewController *home = axs_hg999_homeForTopBar();
    UIView *host = home.headerView.tabContainer;
    FQRJXCategoryCollectionView *collection = title.collectionView;
    if (!home || home.simpleTabView != title || !host || ![title isDescendantOfView:host] ||
        collection.superview != title || collection.delegate != (id)title ||
        collection.dataSource != (id)title || !CGRectGetWidth(collection.bounds) ||
        UIEdgeInsetsEqualToEdgeInsets(collection.adjustedContentInset, UIEdgeInsetsZero) == NO) return {};
    axs_hg999_observeTopBarPreferences();
    if (![[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled]) return {};
    int types[AXS_HG999_TOP_BAR_LIMIT] = {};
    NSArray *models = home.tabModels;
    NSArray *items = title.items;
    if (!axs_hg999_readTopBarTypes(models, types) || ![items isEqualToArray:models] ||
        collection.numberOfSections != 1 || [collection numberOfItemsInSection:0] != (NSInteger)models.count) return {};
    AxsHG999TopBarPlan plan = axs_hg999_requestedTopBarPlan(types, models.count);
    if (!plan.hidden) return {};
    // This version is anchored to the native recommendation at the trailing index.
    // A different model topology is not guessed at or silently reordered.
    if (types[plan.count - 1] != 16) return {};
    AxsHG999TopBarLayout *owned = axs_hg999_layoutForTopBar(title);
    CGFloat recommendationWidth = owned.recommendationWidth;
    metrics->leading = [title getContentEdgeInsetLeft];
    metrics->spacing = [title cellSpacing];
    if (owned) {
        metrics->trailing = owned.recommendationTrailing;
    } else {
        // Capture viewport coordinates BEFORE swapping away the native layout.
        NSIndexPath *path = [NSIndexPath indexPathForItem:plan.count - 1 inSection:0];
        UICollectionViewLayoutAttributes *attr = [collection.collectionViewLayout layoutAttributesForItemAtIndexPath:path];
        CGRect frame = attr.frame;
        double viewportRight = CGRectGetMaxX(frame) - collection.contentOffset.x;
        if (!attr || attr.hidden || !isfinite(viewportRight) ||
            viewportRight <= 0 || viewportRight > CGRectGetWidth(collection.bounds) ||
            !isfinite(frame.size.width) || frame.size.width <= 0) return {};
        metrics->trailing = CGRectGetWidth(collection.bounds) - viewportRight;
        recommendationWidth = frame.size.width;
    }
    for (NSUInteger i = 0; i < plan.count; ++i) {
        double labelWidth = [title getCellWidthAtIndex:i];
        if (!isfinite(labelWidth) || labelWidth <= 0) return {};
        metrics->widths[i] = labelWidth;
    }
    metrics->widths[plan.count - 1] = recommendationWidth;
    if (!isfinite(axs_hg999_topBarContentWidth(plan, *metrics, CGRectGetWidth(collection.bounds)))) return {};
    return plan;
}

// The native category view may lay out/reuse a cell after our previous commit.
// An unchanged preference mask does not prove that the displayed cells still match it.
static BOOL axs_hg999_topBarCellsNeedCommit(AxsHG999TopBarLayout *layout) {
    UICollectionView *collection = layout.collectionView;
    if (!CGSizeEqualToSize(layout.committedBoundsSize, collection.bounds.size)) return YES;
    if (collection.window && layout.plan.visible && !collection.visibleCells.count) return YES;
    for (UICollectionViewCell *cell in collection.visibleCells) {
        NSIndexPath *path = [collection indexPathForCell:cell];
        if (!path || path.section != 0 || (NSUInteger)path.item >= layout.plan.count) return YES;
        if (axs_hg999_topBarHidden(layout.plan, (NSUInteger)path.item)) {
            if (!cell.hidden) return YES;
            continue;
        }
        CGRect expected = [layout axs_hg999_frameAtIndex:(NSUInteger)path.item];
        CGRect actual = cell.frame;
        if (cell.hidden || fabs(actual.origin.x - expected.origin.x) > 0.5 ||
            fabs(actual.origin.y - expected.origin.y) > 0.5 ||
            fabs(actual.size.width - expected.size.width) > 0.5 ||
            fabs(actual.size.height - expected.size.height) > 0.5) return YES;
    }
    return NO;
}

static void axs_hg999_applyTopBarLayout(SSHGBookStoreCategoryTitleView *title) {
    static BOOL updating;
    if (updating) return;
    FQRJXCategoryCollectionView *collection = title.collectionView;
    AxsHG999TopBarLayout *owned = axs_hg999_layoutForTopBar(title);
    UICollectionViewFlowLayout *native = owned ? owned.nativeLayout : (id)collection.collectionViewLayout;
    if (!native || ![native isMemberOfClass:UICollectionViewFlowLayout.class] ||
        native.scrollDirection != UICollectionViewScrollDirectionHorizontal ||
        !CGSizeEqualToSize(native.estimatedItemSize, CGSizeZero)) return;
    AxsHG999TopBarMetrics metrics = {};
    AxsHG999TopBarPlan next = axs_hg999_homeTopBarPlan(title, &metrics);
    if (!owned && !next.hidden) return;
    if (owned && next.hidden && next.count == owned.plan.count && next.hidden == owned.plan.hidden &&
        axs_hg999_topBarMetricsEqual(metrics, owned.metrics, next.count) && !axs_hg999_topBarCellsNeedCommit(owned)) {
        axs_hg999_normalizeTopBarOffset(collection);
        axs_hg999_updateTopBarIndicators(title);
        return;
    }

    // Swap only the layout; the category view still owns every model, cell and selection index.
    updating = YES;
    [UIView performWithoutAnimation:^{
        if (!next.hidden) {
            axs_hg999_restoreTopBarIndicators(owned);
            [collection setCollectionViewLayout:native animated:NO];
            [title refreshState];
            [collection reloadData];
            [native invalidateLayout];
            [collection layoutIfNeeded];
            long long index = title.selectedIndex;
            if (index == owned.nativeIndex) collection.contentOffset = owned.nativeOffset;
            else if (index >= 0 && index < [collection numberOfItemsInSection:0]) {
                [collection scrollToItemAtIndexPath:[NSIndexPath indexPathForItem:index inSection:0]
                    atScrollPosition:UICollectionViewScrollPositionCenteredHorizontally animated:NO];
            }
        } else {
            AxsHG999TopBarLayout *layout = owned ?: [AxsHG999TopBarLayout new];
            if (!owned) {
                layout.titleView = title;
                layout.nativeLayout = native;
                layout.nativeOffset = collection.contentOffset;
                layout.recommendationTrailing = metrics.trailing;
                layout.recommendationWidth = metrics.widths[next.count - 1];
                layout.nativeIndex = title.selectedIndex;
                layout.scrollDirection = UICollectionViewScrollDirectionHorizontal;
                layout.maskedIndicators = [NSHashTable weakObjectsHashTable];
            }
            layout.plan = next;
            layout.metrics = metrics;
            if (!owned) [collection setCollectionViewLayout:layout animated:NO];
            // Refresh native cell state before committing the new visible-item geometry.
            // Invalidating a flow layout alone can leave old reused/hidden cells on screen.
            [title refreshState];
            [collection reloadData];
            [layout invalidateLayout];
            CGSize content = [layout collectionViewContentSize];
            collection.contentOffset = CGPointMake(MAX(0, content.width - CGRectGetWidth(collection.bounds)), 0);
            [collection layoutIfNeeded];
            layout.committedBoundsSize = collection.bounds.size;
        }
        axs_hg999_updateTopBarIndicators(title);
    }];
    updating = NO;
}

%hook SSHGBookStoreCategoryTitleView

- (void)layoutSubviews {
    %orig;
    axs_hg999_applyTopBarLayout(self);
}

- (CGRect)getTargetCellFrame:(long long)index {
    AxsHG999TopBarLayout *layout = axs_hg999_layoutForTopBar(self);
    if (layout && (NSUInteger)index < layout.plan.count) return [layout axs_hg999_frameAtIndex:index];
    return %orig;
}

- (CGRect)getTargetSelectedCellFrame:(long long)index selectedType:(unsigned long long)type {
    AxsHG999TopBarLayout *layout = axs_hg999_layoutForTopBar(self);
    if (layout && (NSUInteger)index < layout.plan.count) return [layout axs_hg999_frameAtIndex:index];
    return %orig;
}

- (void)refreshState {
    %orig;
    axs_hg999_applyTopBarLayout(self);
    axs_hg999_updateTopBarIndicators(self);
}

- (BOOL)selectCellAtIndex:(long long)index selectedType:(unsigned long long)type needAnimation:(BOOL)animated {
    BOOL selected = %orig;
    axs_hg999_updateTopBarIndicators(self);
    return selected;
}

%end

// Only the category collection currently bound to our owned home top bar is changed.
// Native category auto-centering must not reuse offsets computed for five old slots.
%hook FQRJXCategoryCollectionView
- (void)setContentOffset:(CGPoint)offset {
    AxsHG999TopBarLayout *layout = axs_hg999_ownedTopBarCollection(self);
    %orig(layout ? [layout axs_hg999_constrainedContentOffset:offset] : offset);
}
- (void)setContentOffset:(CGPoint)offset animated:(BOOL)animated {
    AxsHG999TopBarLayout *layout = axs_hg999_ownedTopBarCollection(self);
    %orig(layout ? [layout axs_hg999_constrainedContentOffset:offset] : offset, animated);
}
- (void)layoutSubviews {
    %orig;
    // Covers UIKit's private/internal bounds updates as well as public setters.
    axs_hg999_normalizeTopBarOffset(self);
}
%end
