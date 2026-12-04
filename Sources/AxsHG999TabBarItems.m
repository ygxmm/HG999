#import "AxsHG999Private.h"
#import "AxsHG999TabBarItemPolicy.h"

// 保存的只有本模块写过的状态；弱引用不把离开的底栏/旧按钮保活。
@interface AxsHG999TabItemSnapshot : NSObject
@property (nonatomic, weak) UIControl *button;
@property (nonatomic, weak) UIView *parent;
@property (nonatomic, weak) id<SSTabBarButtonItemProtocol> item;
@property (nonatomic, assign) CGRect nativeBounds;
@property (nonatomic, assign) CGRect appliedBounds;
@property (nonatomic, assign) CGPoint nativeCenter;
@property (nonatomic, assign) CGPoint appliedCenter;
@property (nonatomic, assign) BOOL nativeHidden;
@property (nonatomic, assign) BOOL appliedHidden;
@property (nonatomic, assign) BOOL hadModel;
@property (nonatomic, assign) int itemType;
@end
@implementation AxsHG999TabItemSnapshot
@end

static char axs_hg999_tabItemSnapshotsKey;

// 原生按钮自己的布局入口会重算 icon/text 内容容器；外框尺寸变化时必须同步调用。
static void axs_hg999_relayoutNativeTabButtonContents(UIControl *button) {
    if (![button respondsToSelector:@selector(updateLayoutConstraints)]) return;
    [(id<SSTabBarTextButtonLayoutProtocol>)button updateLayoutConstraints];
}

void axs_hg999_refreshTabBarItems(void) {
    void (^refresh)(void) = ^{
        [axs_hg999_rootTabBarController().customTabBar setNeedsLayout];
    };
    if (NSThread.isMainThread) refresh();
    else dispatch_async(dispatch_get_main_queue(), refresh);
}

static void axs_hg999_observeTabItemPreferences(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        // 常驻一次的进程级观察者；回调不持有旧底栏或按钮。
        [[NSNotificationCenter defaultCenter] addObserverForName:AxsHG999PreferencesChanged
            object:nil queue:NSOperationQueue.mainQueue usingBlock:^(__unused NSNotification *note) {
                axs_hg999_refreshTabBarItems();
            }];
    });
}

static BOOL axs_hg999_isOwnedTabItemBar(SSTabBar *bar) {
    return bar && axs_hg999_rootTabBarController().customTabBar == bar;
}

// 只处理原生明确登记且仍在 contentView 下的控件；既不搜索文字，也不改按钮点击 block。
static NSArray<UIControl *> *axs_hg999_nativeItemButtons(SSTabBar *bar) {
    UIView *content = bar.contentView;
    if (![content isKindOfClass:UIView.class] || content.superview != bar ||
        ![bar.tabBarButtons isKindOfClass:NSArray.class] ||
        bar.tabBarButtons.count == 0 || bar.tabBarButtons.count > 32) return @[];
    NSMutableArray<UIControl *> *buttons = [NSMutableArray array];
    for (id candidate in bar.tabBarButtons) {
        if (![candidate isKindOfClass:UIControl.class] ||
            [candidate superview] != content ||
            [buttons indexOfObjectIdenticalTo:candidate] != NSNotFound) return @[];
        [buttons addObject:candidate];
    }
    return buttons;
}

static id<SSTabBarButtonItemProtocol> axs_hg999_modelForTabButton(SSTabBar *bar,
                                                                 UIControl *button) {
    id<SSTabBarButtonItemProtocol> match = nil;
    if (![bar.items isKindOfClass:NSArray.class]) return nil;
    for (id<SSTabBarButtonItemProtocol> item in bar.items) {
        if (![item respondsToSelector:@selector(type)] ||
            ![item respondsToSelector:@selector(tabBarButton)] ||
            item.tabBarButton != button) continue;
        if (match) return nil; // 非唯一归属不猜测。
        match = item;
    }
    if (!match) return nil;
    for (id<SSTabBarButtonItemProtocol> item in bar.items) {
        if (item != match && [item respondsToSelector:@selector(type)] &&
            item.type == match.type) return nil; // 重复 type 不能作为独立身份。
    }
    return match;
}

NSArray<NSDictionary *> *axs_hg999_tabBarItemOptions(void) {
    if (!NSThread.isMainThread) return @[];
    axs_hg999_observeTabItemPreferences();
    SSTabBar *bar = axs_hg999_rootTabBarController().customTabBar;
    if (!axs_hg999_isOwnedTabItemBar(bar)) return @[];
    NSMutableArray<NSDictionary *> *options = [NSMutableArray array];
    // 按原生按钮顺序显示配置；标题只作显示，隐藏键一律来自真实的 type。
    for (UIControl *button in axs_hg999_nativeItemButtons(bar)) {
        id<SSTabBarButtonItemProtocol> item = axs_hg999_modelForTabButton(bar, button);
        if (!item) continue;
        NSString *title = [item respondsToSelector:@selector(title)] ? item.title : nil;
        if (![title isKindOfClass:NSString.class] || title.length == 0)
            title = [NSString stringWithFormat:@"底栏项目 %d", item.type];
        [options addObject:@{@"type": @(item.type), @"title": title}];
    }
    return options;
}

static BOOL axs_hg999_restoreTabItemGeometryIfOwned(
    SSTabBar *bar, AxsHG999TabItemSnapshot *saved) {
    UIControl *button = saved.button;
    if (!button ||
        (saved.hadModel && (!saved.item || saved.item.type != saved.itemType ||
         saved.item.tabBarButton != button)) ||
        axs_hg999_modelForTabButton(bar, button) != saved.item) return NO;
    BOOL contentGeometryChanged = NO;
    if (button.superview == saved.parent && saved.parent) {
        if (CGRectEqualToRect(button.bounds, saved.appliedBounds) &&
            !CGRectEqualToRect(button.bounds, saved.nativeBounds)) {
            button.bounds = saved.nativeBounds;
            contentGeometryChanged = YES;
        }
        if (CGPointEqualToPoint(button.center, saved.appliedCenter) &&
            !CGPointEqualToPoint(button.center, saved.nativeCenter)) {
            button.center = saved.nativeCenter;
            contentGeometryChanged = YES;
        }
    }
    if (contentGeometryChanged)
        axs_hg999_relayoutNativeTabButtonContents(button);
    return YES;
}

// 原生布局开始前只归还几何，不揭开插件隐藏项，也保留快照供布局结束时判定原生状态。
void axs_hg999_restoreTabBarItemGeometry(SSTabBar *bar) {
    if (!NSThread.isMainThread) return;
    NSArray<AxsHG999TabItemSnapshot *> *snapshots =
        objc_getAssociatedObject(bar, &axs_hg999_tabItemSnapshotsKey);
    if (!snapshots.count) return;
    [UIView performWithoutAnimation:^{
        for (AxsHG999TabItemSnapshot *saved in snapshots)
            axs_hg999_restoreTabItemGeometryIfOwned(bar, saved);
    }];
}

void axs_hg999_restoreTabBarItems(SSTabBar *bar) {
    NSArray<AxsHG999TabItemSnapshot *> *snapshots =
        objc_getAssociatedObject(bar, &axs_hg999_tabItemSnapshotsKey);
    if (!snapshots.count) return;
    objc_setAssociatedObject(bar, &axs_hg999_tabItemSnapshotsKey, nil,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [UIView performWithoutAnimation:^{
        for (AxsHG999TabItemSnapshot *saved in snapshots) {
            UIControl *button = saved.button;
            if (!axs_hg999_restoreTabItemGeometryIfOwned(bar, saved)) continue;
            // 同一模型临时换父层也撤回 hidden，旧父层坐标则不跨层恢复.
            if (button.hidden == saved.appliedHidden) button.hidden = saved.nativeHidden;
        }
    }];
}

void axs_hg999_applyTabBarItems(SSTabBar *bar) {
    // 每次提交都重新取得当前原生布局，关闭或换根栏只撤销自己的变更。
    if (!NSThread.isMainThread) return;
    axs_hg999_observeTabItemPreferences();
    axs_hg999_restoreTabBarItems(bar);
    if (!axs_hg999_isOwnedTabItemBar(bar) ||
        ![[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled]) return;
    NSArray<UIControl *> *buttons = [axs_hg999_nativeItemButtons(bar)
        sortedArrayUsingComparator:^NSComparisonResult(UIControl *a, UIControl *b) {
            CGFloat left = a.center.x - CGRectGetWidth(a.bounds) * 0.5;
            CGFloat right = b.center.x - CGRectGetWidth(b.bounds) * 0.5;
            return left < right ? NSOrderedAscending :
                (left > right ? NSOrderedDescending : NSOrderedSame);
        }];
    NSUInteger count = buttons.count;
    if (count == 0 || count > 32) return;
    bool nativeHidden[32] = {0}, requested[32] = {0}, hidden[32] = {0};
    double origins[32] = {0}, widths[32] = {0};
    NSMutableArray<AxsHG999TabItemSnapshot *> *snapshots = [NSMutableArray array];
    for (NSUInteger i = 0; i < count; ++i) {
        UIControl *button = buttons[i];
        CGRect bounds = button.bounds;
        CGPoint center = button.center;
        if (!isfinite(center.x) || !isfinite(center.y) ||
            !isfinite(bounds.origin.x) || !isfinite(bounds.origin.y) ||
            !isfinite(bounds.size.width) || !isfinite(bounds.size.height) ||
            bounds.size.width <= 0.0 || bounds.size.height <= 0.0) return;
        id<SSTabBarButtonItemProtocol> item = axs_hg999_modelForTabButton(bar, button);
        nativeHidden[i] = button.hidden;
        // 未识别或新增的原生项目默认保留，不用字符串/位置猜其身份。
        requested[i] = item && axs_hg999_isTabBarItemHidden(item.type);
        AxsHG999TabItemSnapshot *saved = [AxsHG999TabItemSnapshot new];
        saved.button = button;
        saved.parent = button.superview;
        saved.item = item;
        saved.hadModel = item != nil;
        saved.itemType = item ? item.type : 0;
        saved.nativeBounds = bounds;
        saved.nativeCenter = center;
        saved.nativeHidden = button.hidden;
        [snapshots addObject:saved];
    }
    CGRect bounds = bar.contentView.bounds;
    if (!axs_hg999_tabItemSlots(CGRectGetMinX(bounds), CGRectGetWidth(bounds),
        nativeHidden, requested, count, true, hidden, origins, widths)) return;
    for (NSUInteger i = 0; i < count; ++i) {
        AxsHG999TabItemSnapshot *saved = snapshots[i];
        CGRect bounds = saved.nativeBounds;
        CGPoint center = saved.nativeCenter;
        if (!hidden[i]) {
            bounds.size.width = widths[i];
            center.x = origins[i] + widths[i] * 0.5;
        }
        saved.appliedBounds = bounds;
        saved.appliedCenter = center;
        saved.appliedHidden = hidden[i];
    }
    objc_setAssociatedObject(bar, &axs_hg999_tabItemSnapshotsKey, snapshots,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [UIView performWithoutAnimation:^{
        for (AxsHG999TabItemSnapshot *saved in snapshots) {
            saved.button.hidden = saved.appliedHidden;
            BOOL contentGeometryChanged = NO;
            if (!CGRectEqualToRect(saved.button.bounds, saved.appliedBounds)) {
                saved.button.bounds = saved.appliedBounds;
                contentGeometryChanged = YES;
            }
            if (!CGPointEqualToPoint(saved.button.center, saved.appliedCenter)) {
                saved.button.center = saved.appliedCenter;
                contentGeometryChanged = YES;
            }
            if (contentGeometryChanged && !saved.appliedHidden)
                axs_hg999_relayoutNativeTabButtonContents(saved.button);
        }
    }];
}
