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
    [axs_hg999_homeForTopBar().simpleTabView setNeedsLayout];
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
@property (nonatomic, assign) CGFloat minimumWidth;
@property (nonatomic, assign) CGPoint nativeOffset;
@property (nonatomic, assign) long long nativeIndex;
@property (nonatomic, strong) NSHashTable<UIView *> *maskedIndicators;
- (CGRect)axs_hg999_frameAtIndex:(NSUInteger)index;
@end

@implementation AxsHG999TopBarLayout

- (CGRect)axs_hg999_frameAtIndex:(NSUInteger)index {
    CGSize bounds = self.collectionView.bounds.size;
    double x = 0, width = 0;
    if (!axs_hg999_topBarSlot(self.plan, index, bounds.width, self.minimumWidth, &x, &width)) return CGRectZero;
    return CGRectMake(x, 0, width, bounds.height);
}

- (CGSize)collectionViewContentSize {
    CGSize bounds = self.collectionView.bounds.size;
    return CGSizeMake(MAX(bounds.width, self.minimumWidth * self.plan.visible), bounds.height);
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

static AxsHG999TopBarPlan axs_hg999_homeTopBarPlan(SSHGBookStoreCategoryTitleView *title, CGFloat *minimum) {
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
    for (NSUInteger i = 0; i < plan.count; ++i) {
        if (axs_hg999_topBarHidden(plan, i)) continue;
        double labelWidth = [title getCellWidthAtIndex:i];
        if (!isfinite(labelWidth) || labelWidth <= 0) return {};
        *minimum = MAX(*minimum, labelWidth);
    }
    return plan;
}

%hook SSHGBookStoreCategoryTitleView

- (double)preferredCellWidthAtIndex:(long long)index {
    CGFloat original = %orig;
    if (index < 0 || !isfinite(original) || original <= 0) return original;
    SSVideoSeriesFeedViewController *home = axs_hg999_homeForTopBar();
    SSHGBookStoreCategoryTitleView *view = home.simpleTabView;
    NSArray *items = view.items, *models = home.tabModels, *cellModels = view.cellModels;
    FQRJXCategoryCollectionView *collection = view.collectionView;
    if (!home || ![[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] || view != self ||
        !view.window || ![view isDescendantOfView:home.headerView.tabContainer] ||
        !items.count || items.count > AXS_HG999_TOP_BAR_LIMIT ||
        index >= (long long)items.count || ![items isEqualToArray:models] ||
        cellModels.count != items.count || !collection ||
        collection.numberOfSections != 1 ||
        [collection numberOfItemsInSection:0] != (NSInteger)items.count) return original;
    SSBookStoreTabModel *item = items[(NSUInteger)index];
    SSBookStoreTabModel *modelItem = models[(NSUInteger)index];
    if (![item isKindOfClass:SSBookStoreTabModel.class] || item != modelItem ||
        ![cellModels[(NSUInteger)index] isKindOfClass:FQRJXCategoryTitleCellModel.class] ||
        ![((FQRJXCategoryTitleCellModel *)cellModels[(NSUInteger)index]).item isEqual:item])
        return original;
    int types[AXS_HG999_TOP_BAR_LIMIT] = {};
    if (!axs_hg999_readTopBarTypes(models, types)) return original;
    AxsHG999TopBarPlan plan = axs_hg999_requestedTopBarPlan(types, models.count);
    if (!plan.hidden) return original;
    if (axs_hg999_topBarHidden(plan, (NSUInteger)index)) return 0;
    // Compare real native cell widths while holding the same current selection; selected
    // items can use different widths in this app's underlying original implementation.
    NSUInteger selected = view.selectedIndex >= 0 && (NSUInteger)view.selectedIndex < plan.count
        ? (NSUInteger)view.selectedIndex : (NSUInteger)index;
    double selectedOriginal = selected == (NSUInteger)index ? original : %orig((long long)selected);
    if (!isfinite(selectedOriginal) || selectedOriginal <= 0) return original;
    double shared = MAX(original, selectedOriginal);
    for (NSUInteger i = 0; i < plan.count; ++i) {
        if (axs_hg999_topBarHidden(plan, i) || i == (NSUInteger)index || i == selected) continue;
        double candidate = %orig((long long)i);
        if (!isfinite(candidate) || candidate <= 0) return original;
        shared = MAX(shared, candidate);
    }
    return shared;
}

- (CGRect)adjustCellFrameForExpandableRightIcon:(CGRect)frame atIndex:(long long)index {
    CGRect adjusted = %orig;
    SSVideoSeriesFeedViewController *home = axs_hg999_homeForTopBar();
    SSHGBookStoreCategoryTitleView *view = home.simpleTabView;
    NSArray *items = view.items;
    if (!home || ![[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] || view != self ||
        !view.window || ![view isDescendantOfView:home.headerView.tabContainer] ||
        index < 0 || !items.count || items.count > AXS_HG999_TOP_BAR_LIMIT ||
        index >= (long long)items.count) return adjusted;
    int types[AXS_HG999_TOP_BAR_LIMIT] = {};
    if (!axs_hg999_readTopBarTypes(items, types)) return adjusted;
    AxsHG999TopBarPlan plan = axs_hg999_requestedTopBarPlan(types, items.count);
    CGFloat x, width;
    if (plan.hidden && axs_hg999_topBarSlot(plan, (NSUInteger)index,
        CGRectGetWidth(self.collectionView.bounds), 0, (double *)&x, (double *)&width)) {
        adjusted.origin.x = x;
        adjusted.size.width = width;
    }
    return adjusted;
}

%end

static void axs_hg999_applyTopBarLayout(SSHGBookStoreCategoryTitleView *title) {
    static BOOL updating;
    if (updating) return;
    FQRJXCategoryCollectionView *collection = title.collectionView;
    AxsHG999TopBarLayout *owned = axs_hg999_layoutForTopBar(title);
    UICollectionViewFlowLayout *native = owned ? owned.nativeLayout : (id)collection.collectionViewLayout;
    if (!native || ![native isMemberOfClass:UICollectionViewFlowLayout.class] ||
        native.scrollDirection != UICollectionViewScrollDirectionHorizontal ||
        !CGSizeEqualToSize(native.estimatedItemSize, CGSizeZero)) return;
    CGFloat minimum = 0;
    AxsHG999TopBarPlan next = axs_hg999_homeTopBarPlan(title, &minimum);
    if (!owned && !next.hidden) return;
    if (owned && next.hidden && next.count == owned.plan.count && next.hidden == owned.plan.hidden &&
        minimum == owned.minimumWidth) {
        axs_hg999_updateTopBarIndicators(title);
        return;
    }

    // Swap only the layout; the category view still owns every model, cell and selection index.
    updating = YES;
    [UIView performWithoutAnimation:^{
        if (!next.hidden) {
            axs_hg999_restoreTopBarIndicators(owned);
            [collection setCollectionViewLayout:native animated:NO];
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
                layout.nativeIndex = title.selectedIndex;
                layout.scrollDirection = UICollectionViewScrollDirectionHorizontal;
                layout.maskedIndicators = [NSHashTable weakObjectsHashTable];
            }
            layout.plan = next;
            layout.minimumWidth = minimum;
            if (!owned) [collection setCollectionViewLayout:layout animated:NO];
            else [layout invalidateLayout];
            collection.contentOffset = CGPointZero;
            [collection layoutIfNeeded];
        }
        [title refreshState];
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
    axs_hg999_updateTopBarIndicators(self);
}

- (BOOL)selectCellAtIndex:(long long)index selectedType:(unsigned long long)type needAnimation:(BOOL)animated {
    BOOL selected = %orig;
    axs_hg999_updateTopBarIndicators(self);
    return selected;
}

%end
