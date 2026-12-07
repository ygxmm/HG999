#import "HG999Private.h"
#import "HG999TopBarPolicy.h"

static SSVideoSeriesFeedViewController *hg999_homeForTopBar(void) {
    Class homeClass = objc_lookUpClass("SSVideoSeriesFeedViewController");
    if (!homeClass) return nil;
    SSVideoSeriesFeedViewController *home = nil;
    for (UIViewController *controller in hg999_rootTabBarController().viewControllers) {
        UIViewController *candidate = [controller isKindOfClass:UINavigationController.class]
            ? ((UINavigationController *)controller).viewControllers.firstObject : controller;
        if (![candidate isKindOfClass:homeClass]) continue;
        if (home) return nil;
        home = (SSVideoSeriesFeedViewController *)candidate;
    }
    return home;
}

static BOOL hg999_isTopBarModel(id model) {
    Protocol *protocol = objc_getProtocol("SSBookStoreTabModelProtocol");
    return protocol && [model conformsToProtocol:protocol] &&
        [model respondsToSelector:@selector(tabType)] && [model respondsToSelector:@selector(title)];
}

static BOOL hg999_readTopBarTypes(NSArray *models, int *types) {
    if (!types || ![models isKindOfClass:NSArray.class] ||
        models.count == 0 || models.count > HG999_TOP_BAR_LIMIT) return NO;
    NSUInteger index = 0;
    for (id<SSBookStoreTabModelProtocol> model in models) {
        if (!hg999_isTopBarModel(model)) return NO;
        types[index++] = model.tabType;
    }
    return hg999_topBarPlan(types, index, 0).count != 0;
}

static NSUInteger hg999_novelTopBarIndex(NSArray *models) {
    NSUInteger found = NSNotFound;
    for (NSUInteger i = 0; i < models.count; ++i) {
        id<SSBookStoreTabModelProtocol> model = models[i];
        if (!hg999_isTopBarModel(model)) continue;
        NSString *title = model.title;
        if (![title isKindOfClass:NSString.class] || ![title isEqualToString:@"小说"]) continue;
        if (found != NSNotFound) return NSNotFound;
        found = i;
    }
    return found;
}

static NSString *hg999_topBarKey(NSInteger type) {
    if (type == HG999_TOP_BAR_NOVEL_OPTION) return @"top_bar_novel_hidden";
    return [NSString stringWithFormat:@"top_bar_item_hidden_%ld", (long)type];
}

static BOOL hg999_topBarPreference(HG999Config *config, NSInteger type) {
    id value = [config hg999_valueForKey:hg999_topBarKey(type) defaultValue:@NO];
    return [value isKindOfClass:NSNumber.class] && [value boolValue];
}

static HG999TopBarPlan hg999_requestedTopBarPlan(const int *types, NSUInteger count, NSArray *models) {
    uint32_t requested = 0;
    HG999Config *config = [HG999Config hg999_shared];
    NSUInteger novelIndex = hg999_novelTopBarIndex(models);
    id novelValue = [config hg999_valueForKey:hg999_topBarKey(HG999_TOP_BAR_NOVEL_OPTION) defaultValue:nil];
    for (NSUInteger i = 0; i < count; ++i) {
        BOOL hidden = hg999_topBarOptionRequested(hg999_topBarPreference(config, types[i]), i == novelIndex,
            [novelValue isKindOfClass:NSNumber.class], [novelValue isKindOfClass:NSNumber.class] && [novelValue boolValue]);
        if (hidden) requested |= 1u << i;
    }
    return hg999_topBarPlan(types, count, requested);
}

static NSArray<NSDictionary *> *hg999_knownTopBarOptions(void) {
    // 五项编号已由同版模型和缓存确认；小说为预配置入口，加载后按唯一原生模型绑定。
    // 这里只补设置项，不创建原生栏目，也不把配置项身份当作原生编号。
    return @[
        @{@"type": @55, @"title": @"合集"},
        @{@"type": @45, @"title": @"关注"},
        @{@"type": @36, @"title": @"漫剧"},
        @{@"type": @39, @"title": @"真人剧"},
        @{@"type": @16, @"title": @"推荐"},
        @{@"type": @(HG999_TOP_BAR_NOVEL_OPTION), @"title": @"小说"},
    ];
}

static NSString *hg999_knownTopBarTitle(NSInteger type) {
    for (NSDictionary *entry in hg999_knownTopBarOptions()) {
        if ([entry[@"type"] integerValue] == type) return entry[@"title"];
    }
    return nil;
}

NSArray<NSDictionary *> *hg999_topBarItemOptions(void) {
    NSArray<NSDictionary *> *known = hg999_knownTopBarOptions();
    if (!NSThread.isMainThread) return known;
    NSArray<id<SSBookStoreTabModelProtocol>> *models = hg999_homeForTopBar().tabModels;
    if (![models isKindOfClass:NSArray.class] || models.count > 128) return known;
    NSUInteger novelIndex = hg999_novelTopBarIndex(models);

    // 设置枚举与布局准入分开：单个坏标题、重复类型或未加载不能使整页变空。
    NSMutableDictionary<NSNumber *, NSNumber *> *counts = [NSMutableDictionary dictionary];
    for (id<SSBookStoreTabModelProtocol> model in models) {
        if (!hg999_isTopBarModel(model)) continue;
        NSNumber *type = @(model.tabType);
        counts[type] = @([counts[type] unsignedIntegerValue] + 1);
    }
    NSMutableArray<NSDictionary *> *options = [NSMutableArray array];
    for (NSUInteger i = 0; i < models.count; ++i) {
        if (!hg999_isTopBarModel(models[i])) continue;
        int type = models[i].tabType;
        if ([counts[@(type)] unsignedIntegerValue] != 1) continue;
        NSString *title = models[i].title;
        if (![title isKindOfClass:NSString.class] || !title.length) {
            title = hg999_knownTopBarTitle(type) ?: [NSString stringWithFormat:@"顶栏项目 %d", type];
        }
        NSInteger option = i == novelIndex ? HG999_TOP_BAR_NOVEL_OPTION : type;
        [options addObject:@{@"type": @(option), @"title": title}];
    }
    // 原生顺序和标题优先；反向补齐缺席的已知项目，不重排实时栏目。
    NSUInteger insertionIndex = options.count;
    for (NSDictionary *entry in known.reverseObjectEnumerator) {
        NSUInteger index = [options indexOfObjectPassingTest:^BOOL(NSDictionary *option, __unused NSUInteger position, __unused BOOL *stop) {
            return [option[@"type"] isEqual:entry[@"type"]];
        }];
        if (index == NSNotFound) [options insertObject:entry atIndex:insertionIndex];
        else insertionIndex = index;
    }
    return [options copy];
}

static HG999TopBarPlan hg999_topBarOptionPlan(NSInteger type, NSUInteger *index) {
    NSArray *models = hg999_homeForTopBar().tabModels;
    int types[HG999_TOP_BAR_LIMIT] = {};
    *index = NSNotFound;
    if (!hg999_readTopBarTypes(models, types)) return {};
    if (type == HG999_TOP_BAR_NOVEL_OPTION) *index = hg999_novelTopBarIndex(models);
    else for (NSUInteger i = 0; i < models.count; ++i) if (type == types[i]) { *index = i; break; }
    return hg999_requestedTopBarPlan(types, models.count, models);
}

BOOL hg999_isTopBarItemHidden(NSInteger type) {
    NSUInteger index;
    HG999TopBarPlan plan = hg999_topBarOptionPlan(type, &index);
    // 已加载项回显实际生效值，保留最后一项；缺席项回显已保存的独立偏好。
    if (index < plan.count) return hg999_topBarHidden(plan, index);
    return hg999_topBarPreference([HG999Config hg999_shared], type);
}

static BOOL hg999_canSetTopBarItem(NSInteger type, BOOL hidden) {
    if (!NSThread.isMainThread) return NO;
    NSUInteger index;
    HG999TopBarPlan plan = hg999_topBarOptionPlan(type, &index);
    BOOL known = hg999_knownTopBarTitle(type) != nil;
    return hg999_canWriteTopBarOption(plan, index, known, hidden);
}

BOOL hg999_canChangeTopBarItem(NSInteger type) {
    return hg999_canSetTopBarItem(type, !hg999_isTopBarItemHidden(type));
}

static void hg999_requestTopBarLayout(void) {
    SSHGBookStoreCategoryTitleView *title = hg999_homeForTopBar().simpleTabView;
    [title setNeedsLayout];
    // 设置页可能遮挡首页：不要让新方案一直处于待处理状态，等到之后偶然发生滚动/布局时才提交；由同一个 layoutSubviews 协调器立即完成提交。
    [title layoutIfNeeded];
}

BOOL hg999_setTopBarItemHidden(NSInteger type, BOOL hidden) {
    if (!hg999_canSetTopBarItem(type, hidden)) return NO;
    if (!hg999_writePreference(hg999_topBarKey(type), @(hidden), NULL)) return NO;
    [[HG999Config hg999_shared] hg999_reload];
    hg999_requestTopBarLayout();
    return YES;
}

@interface HG999TopBarLayout : UICollectionViewFlowLayout
@property (nonatomic, weak) SSHGBookStoreCategoryTitleView *titleView;
@property (nonatomic, strong) UICollectionViewFlowLayout *nativeLayout;
@property (nonatomic, assign) HG999TopBarPlan plan;
@property (nonatomic, assign) HG999TopBarMetrics metrics;
@property (nonatomic, assign) CGPoint nativeOffset;
@property (nonatomic, assign) long long nativeIndex;
@property (nonatomic, assign) CGSize committedBoundsSize;
@property (nonatomic, strong) NSHashTable<UIView *> *maskedIndicators;
- (CGRect)hg999_frameAtIndex:(NSUInteger)index;
- (CGPoint)hg999_constrainedContentOffset:(CGPoint)offset;
@end

@implementation HG999TopBarLayout

- (CGRect)hg999_frameAtIndex:(NSUInteger)index {
    CGSize bounds = self.collectionView.bounds.size;
    double x = 0, width = 0;
    if (!hg999_topBarSlot(self.plan, index, bounds.width, self.metrics, &x, &width)) return CGRectZero;
    return CGRectMake(x, 0, width, bounds.height);
}

- (CGSize)collectionViewContentSize {
    CGSize bounds = self.collectionView.bounds.size;
    double extent = hg999_topBarContentWidth(self.plan, self.metrics, bounds.width);
    return CGSizeMake(isfinite(extent) ? extent : bounds.width, bounds.height);
}

- (CGPoint)hg999_constrainedContentOffset:(CGPoint)offset {
    UICollectionView *collection = self.collectionView;
    // 使用模块自有布局的内容尺寸，而不是暂时的原生 contentSize。
    CGSize content = [self collectionViewContentSize];
    offset.x = hg999_topBarOffset(offset.x, content.width, CGRectGetWidth(collection.bounds));
    return offset;
}
- (BOOL)shouldInvalidateLayoutForBoundsChange:(CGRect)newBounds {
    return !CGSizeEqualToSize(newBounds.size, self.collectionView.bounds.size);
}

- (UICollectionViewLayoutAttributes *)layoutAttributesForItemAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section != 0 || (NSUInteger)indexPath.item >= self.plan.count) return nil;
    UICollectionViewLayoutAttributes *attr = [UICollectionViewLayoutAttributes layoutAttributesForCellWithIndexPath:indexPath];
    attr.frame = [self hg999_frameAtIndex:indexPath.item];
    attr.hidden = hg999_topBarHidden(self.plan, indexPath.item);
    return attr;
}

- (NSArray<UICollectionViewLayoutAttributes *> *)layoutAttributesForElementsInRect:(CGRect)rect {
    NSMutableArray<UICollectionViewLayoutAttributes *> *result = [NSMutableArray array];
    for (NSUInteger i = 0; i < self.plan.count; ++i) {
        if (hg999_topBarHidden(self.plan, i)) continue;
        CGRect frame = [self hg999_frameAtIndex:i];
        if (CGRectIntersectsRect(rect, frame)) {
            [result addObject:[self layoutAttributesForItemAtIndexPath:[NSIndexPath indexPathForItem:i inSection:0]]];
        }
    }
    return result;
}

@end

static HG999TopBarLayout *hg999_layoutForTopBar(SSHGBookStoreCategoryTitleView *title) {
    UICollectionViewLayout *layout = title.collectionView.collectionViewLayout;
    if (![layout isKindOfClass:HG999TopBarLayout.class]) return nil;
    HG999TopBarLayout *owned = (HG999TopBarLayout *)layout;
    return owned.titleView == title ? owned : nil;
}

static void hg999_restoreTopBarIndicators(HG999TopBarLayout *layout) {
    for (UIView *view in layout.maskedIndicators) {
        if (view.superview == layout.collectionView && view.hidden) view.hidden = NO;
    }
    [layout.maskedIndicators removeAllObjects];
}

static HG999TopBarLayout *hg999_ownedTopBarCollection(UICollectionView *collection) {
    UICollectionViewLayout *candidate = collection.collectionViewLayout;
    if (![candidate isKindOfClass:HG999TopBarLayout.class]) return nil;
    HG999TopBarLayout *layout = (HG999TopBarLayout *)candidate;
    SSHGBookStoreCategoryTitleView *title = layout.titleView;
    if (!layout.plan.hidden || layout.collectionView != collection ||
        title.collectionView != collection || collection.superview != title ||
        collection.delegate != (id)title || collection.dataSource != (id)title ||
        !UIEdgeInsetsEqualToEdgeInsets(collection.adjustedContentInset, UIEdgeInsetsZero)) return nil;
    return layout;
}

static void hg999_normalizeTopBarOffset(UICollectionView *collection) {
    HG999TopBarLayout *layout = hg999_ownedTopBarCollection(collection);
    if (!layout) return;
    CGPoint actual = collection.contentOffset;
    CGPoint expected = [layout hg999_constrainedContentOffset:actual];
    if (!CGPointEqualToPoint(actual, expected))
        [collection setContentOffset:expected animated:NO];
}

static void hg999_updateTopBarIndicators(SSHGBookStoreCategoryTitleView *title) {
    HG999TopBarLayout *layout = hg999_layoutForTopBar(title);
    if (!layout) return;
    if (!hg999_topBarHidden(layout.plan, (NSUInteger)title.selectedIndex)) {
        hg999_restoreTopBarIndicators(layout);
        return;
    }
    for (UIView *view in title.indicators) {
        if ([view isKindOfClass:UIView.class] && view.superview == layout.collectionView && !view.hidden) {
            [layout.maskedIndicators addObject:view];
            view.hidden = YES;
        }
    }
}

static void hg999_observeTopBarPreferences(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        [[NSNotificationCenter defaultCenter] addObserverForName:HG999PreferencesChanged
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *notification) {
                hg999_requestTopBarLayout();
            }];
    });
}

static HG999TopBarPlan hg999_homeTopBarPlan(SSHGBookStoreCategoryTitleView *title, HG999TopBarMetrics *metrics) {
    SSVideoSeriesFeedViewController *home = hg999_homeForTopBar();
    UIView *host = home.headerView.tabContainer;
    FQRJXCategoryCollectionView *collection = title.collectionView;
    if (!home || home.simpleTabView != title || !host || ![title isDescendantOfView:host] ||
        collection.superview != title || collection.delegate != (id)title ||
        collection.dataSource != (id)title || !CGRectGetWidth(collection.bounds) ||
        UIEdgeInsetsEqualToEdgeInsets(collection.adjustedContentInset, UIEdgeInsetsZero) == NO) return {};
    hg999_observeTopBarPreferences();
    if (![[HG999Config hg999_shared] hg999_isEnabled]) return {};
    int types[HG999_TOP_BAR_LIMIT] = {};
    NSArray *models = home.tabModels;
    NSArray *items = title.items;
    if (!hg999_readTopBarTypes(models, types) || ![items isEqualToArray:models] ||
        collection.numberOfSections != 1 || [collection numberOfItemsInSection:0] != (NSInteger)models.count) return {};
    HG999TopBarPlan plan = hg999_requestedTopBarPlan(types, models.count, models);
    if (!plan.hidden) return {};
    metrics->leading = [title getContentEdgeInsetLeft];
    metrics->trailing = [title getContentEdgeInsetRight];
    metrics->spacing = [title cellSpacing];
    for (NSUInteger i = 0; i < plan.count; ++i) {
        double labelWidth = [title getCellWidthAtIndex:i];
        if (!isfinite(labelWidth) || labelWidth <= 0) return {};
        metrics->widths[i] = labelWidth;
    }
    if (!isfinite(hg999_topBarContentWidth(plan, *metrics, CGRectGetWidth(collection.bounds)))) return {};
    return plan;
}

// 原生分类视图可能在上次提交后再次布局或复用单元格。偏好掩码未变化，并不能证明当前显示的单元格仍与该掩码一致。
static BOOL hg999_topBarCellsNeedCommit(HG999TopBarLayout *layout) {
    UICollectionView *collection = layout.collectionView;
    if (!CGSizeEqualToSize(layout.committedBoundsSize, collection.bounds.size)) return YES;
    if (collection.window && layout.plan.visible && !collection.visibleCells.count) return YES;
    for (UICollectionViewCell *cell in collection.visibleCells) {
        NSIndexPath *path = [collection indexPathForCell:cell];
        if (!path || path.section != 0 || (NSUInteger)path.item >= layout.plan.count) return YES;
        if (hg999_topBarHidden(layout.plan, (NSUInteger)path.item)) {
            if (!cell.hidden) return YES;
            continue;
        }
        CGRect expected = [layout hg999_frameAtIndex:(NSUInteger)path.item];
        CGRect actual = cell.frame;
        if (cell.hidden || fabs(actual.origin.x - expected.origin.x) > 0.5 ||
            fabs(actual.origin.y - expected.origin.y) > 0.5 ||
            fabs(actual.size.width - expected.size.width) > 0.5 ||
            fabs(actual.size.height - expected.size.height) > 0.5) return YES;
    }
    return NO;
}

static void hg999_applyTopBarLayout(SSHGBookStoreCategoryTitleView *title) {
    static BOOL updating;
    if (updating) return;
    FQRJXCategoryCollectionView *collection = title.collectionView;
    HG999TopBarLayout *owned = hg999_layoutForTopBar(title);
    UICollectionViewFlowLayout *native = owned ? owned.nativeLayout : (id)collection.collectionViewLayout;
    if (!native || ![native isMemberOfClass:UICollectionViewFlowLayout.class] ||
        native.scrollDirection != UICollectionViewScrollDirectionHorizontal ||
        !CGSizeEqualToSize(native.estimatedItemSize, CGSizeZero)) return;
    HG999TopBarMetrics metrics = {};
    HG999TopBarPlan next = hg999_homeTopBarPlan(title, &metrics);
    if (!owned && !next.hidden) return;
    if (owned && next.hidden && next.count == owned.plan.count && next.hidden == owned.plan.hidden &&
        hg999_topBarMetricsEqual(metrics, owned.metrics, next.count) && !hg999_topBarCellsNeedCommit(owned)) {
        hg999_normalizeTopBarOffset(collection);
        hg999_updateTopBarIndicators(title);
        return;
    }

    // 只替换布局；分类视图仍负责管理所有模型、单元格和选择索引。
    updating = YES;
    [UIView performWithoutAnimation:^{
        if (!next.hidden) {
            hg999_restoreTopBarIndicators(owned);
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
            HG999TopBarLayout *layout = owned ?: [HG999TopBarLayout new];
            if (!owned) {
                layout.titleView = title;
                layout.nativeLayout = native;
                layout.nativeOffset = collection.contentOffset;
                layout.nativeIndex = title.selectedIndex;
                layout.scrollDirection = UICollectionViewScrollDirectionHorizontal;
                layout.maskedIndicators = [NSHashTable weakObjectsHashTable];
            }
            layout.plan = next;
            layout.metrics = metrics;
            if (!owned) [collection setCollectionViewLayout:layout animated:NO];
            // 提交新的可见项目几何前，先刷新原生单元格状态。
            // 仅使 flow layout 失效，可能会让复用过的旧单元格或被隐藏的单元格继续显示在屏幕上。
            [title refreshState];
            [collection reloadData];
            [layout invalidateLayout];
            CGSize content = [layout collectionViewContentSize];
            collection.contentOffset = CGPointMake(MAX(0, content.width - CGRectGetWidth(collection.bounds)), 0);
            [collection layoutIfNeeded];
            layout.committedBoundsSize = collection.bounds.size;
        }
        hg999_updateTopBarIndicators(title);
    }];
    updating = NO;
}

%hook SSHGBookStoreCategoryTitleView

- (void)layoutSubviews {
    %orig;
    hg999_applyTopBarLayout(self);
}

- (CGRect)getTargetCellFrame:(long long)index {
    HG999TopBarLayout *layout = hg999_layoutForTopBar(self);
    if (layout && (NSUInteger)index < layout.plan.count) return [layout hg999_frameAtIndex:index];
    return %orig;
}

- (CGRect)getTargetSelectedCellFrame:(long long)index selectedType:(unsigned long long)type {
    HG999TopBarLayout *layout = hg999_layoutForTopBar(self);
    if (layout && (NSUInteger)index < layout.plan.count) return [layout hg999_frameAtIndex:index];
    return %orig;
}

- (void)refreshState {
    %orig;
    hg999_applyTopBarLayout(self);
    hg999_updateTopBarIndicators(self);
}

- (BOOL)selectCellAtIndex:(long long)index selectedType:(unsigned long long)type needAnimation:(BOOL)animated {
    BOOL selected = %orig;
    hg999_updateTopBarIndicators(self);
    return selected;
}

%end

// 只修改当前绑定到模块自有首页顶部栏的分类 collection。原生分类自动居中不能沿用根据旧五个槽位计算出的偏移。
%hook FQRJXCategoryCollectionView
- (void)setContentOffset:(CGPoint)offset {
    HG999TopBarLayout *layout = hg999_ownedTopBarCollection(self);
    %orig(layout ? [layout hg999_constrainedContentOffset:offset] : offset);
}
- (void)setContentOffset:(CGPoint)offset animated:(BOOL)animated {
    HG999TopBarLayout *layout = hg999_ownedTopBarCollection(self);
    %orig(layout ? [layout hg999_constrainedContentOffset:offset] : offset, animated);
}
- (void)layoutSubviews {
    %orig;
    // 覆盖 UIKit 的私有/内部 bounds 更新以及公开 setter。
    hg999_normalizeTopBarOffset(self);
}
%end
