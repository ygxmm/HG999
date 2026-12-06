#import "AxsHG999Private.h"
#import "AxsHG999TabBarItemPolicy.h"

// Only the root bar's verified horizontal chain is replaced. UIKit continues
// to own the vertical axis and the buttons' internal text/icon constraints.
@interface AxsHG999TabLayout : NSObject
@property (nonatomic, weak) UIView *content;
@property (nonatomic, copy) NSArray<UIControl *> *buttons;
@property (nonatomic, copy) NSArray<NSLayoutConstraint *> *native;
@property (nonatomic, copy) NSArray<NSLayoutConstraint *> *installed;
@property (nonatomic, copy) NSIndexSet *visible;
@property (nonatomic, strong) NSHashTable<UIControl *> *hiddenByPlugin;
@end
@implementation AxsHG999TabLayout
@end

static char axs_hg999_tabLayoutKey;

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
    // 红果 7.4.7.32 确认的底栏类型。缺席时仅用于预先保存隐藏偏好。
    NSArray<NSDictionary *> *presets = @[
        @{@"type": @7, @"title": @"首页", @"preset": @YES},
        @{@"type": @0, @"title": @"剧场", @"preset": @YES},
        @{@"type": @5, @"title": @"商城", @"preset": @YES},
        @{@"type": @2, @"title": @"福利", @"preset": @YES},
        @{@"type": @4, @"title": @"我的", @"preset": @YES},
    ];
    SSTabBar *bar = axs_hg999_rootTabBarController().customTabBar;
    if (!axs_hg999_isOwnedTabItemBar(bar)) return presets;

    NSMutableArray<NSDictionary *> *options = [NSMutableArray array];
    for (UIControl *button in axs_hg999_nativeItemButtons(bar)) {
        id<SSTabBarButtonItemProtocol> item = axs_hg999_modelForTabButton(bar, button);
        if (!item) continue;
        NSNumber *type = @(item.type);
        NSString *title = [item respondsToSelector:@selector(title)] ? item.title : nil;
        if (![title isKindOfClass:NSString.class] || title.length == 0) {
            title = [NSString stringWithFormat:@"底栏项目 %d", item.type];
            for (NSDictionary *preset in presets) {
                if ([preset[@"type"] isEqualToNumber:type]) {
                    title = preset[@"title"];
                    break;
                }
            }
        }
        [options addObject:@{@"type": type, @"title": title}];
    }

    // 从后向前补齐缺项，插在下一个已知栏目之前，保留原生项目的相对顺序。
    NSUInteger insertionIndex = options.count;
    for (NSDictionary *preset in presets.reverseObjectEnumerator) {
        NSNumber *type = preset[@"type"];
        NSUInteger index = [options indexOfObjectPassingTest:^BOOL(NSDictionary *option, __unused NSUInteger position, __unused BOOL *stop) {
            return [option[@"type"] isEqualToNumber:type];
        }];
        if (index == NSNotFound) [options insertObject:preset atIndex:insertionIndex];
        else insertionIndex = index;
    }
    return options;
}

static BOOL axs_hg999_horizontal(NSLayoutAttribute a) {
    switch (a) {
        case NSLayoutAttributeLeft: case NSLayoutAttributeRight:
        case NSLayoutAttributeLeading: case NSLayoutAttributeTrailing:
        case NSLayoutAttributeWidth: case NSLayoutAttributeCenterX:
        case NSLayoutAttributeLeftMargin: case NSLayoutAttributeRightMargin:
        case NSLayoutAttributeLeadingMargin: case NSLayoutAttributeTrailingMargin:
        case NSLayoutAttributeCenterXWithinMargins: return YES;
        default: return NO;
    }
}

static NSArray<NSLayoutConstraint *> *axs_hg999_horizontalChain(UIView *content, NSArray *buttons) {
    NSMutableArray *chain = [NSMutableArray array];
    for (NSLayoutConstraint *c in content.constraints) {
        if (!c.active) continue;
        if ((axs_hg999_horizontal(c.firstAttribute) && [buttons indexOfObjectIdenticalTo:c.firstItem] != NSNotFound) ||
            (c.secondItem && axs_hg999_horizontal(c.secondAttribute) &&
             [buttons indexOfObjectIdenticalTo:c.secondItem] != NSNotFound)) [chain addObject:c];
    }
    return chain;
}

static BOOL axs_hg999_hasLink(NSArray<NSLayoutConstraint *> *chain, id first, NSLayoutAttribute a,
                              id second, NSLayoutAttribute b, CGFloat gap) {
    for (NSLayoutConstraint *c in chain) {
        if (c.firstItem == first && c.firstAttribute == a && c.secondItem == second &&
            c.secondAttribute == b && c.relation == NSLayoutRelationEqual &&
            c.multiplier == 1 && c.priority == UILayoutPriorityRequired && c.constant == gap) return YES;
    }
    return NO;
}

static BOOL axs_hg999_isNativeChain(UIView *content, NSArray<UIControl *> *buttons,
                                   NSArray<NSLayoutConstraint *> *chain) {
    if (!buttons.count || chain.count != 2 * buttons.count) return NO;
    if (!axs_hg999_hasLink(chain, buttons.firstObject, NSLayoutAttributeLeft, content, NSLayoutAttributeLeft, 0) ||
        !axs_hg999_hasLink(chain, buttons.lastObject, NSLayoutAttributeRight, content, NSLayoutAttributeRight, 0)) return NO;
    for (NSUInteger i = 0; i < buttons.count; ++i) {
        UIControl *button = buttons[i];
        if (button.translatesAutoresizingMaskIntoConstraints) return NO;
        if (i && (!axs_hg999_hasLink(chain, button, NSLayoutAttributeLeft, buttons[i-1], NSLayoutAttributeRight, 4) ||
                  !axs_hg999_hasLink(chain, button, NSLayoutAttributeWidth, buttons[i-1], NSLayoutAttributeWidth, 0))) return NO;
    }
    return YES;
}

static void axs_hg999_releaseHorizontal(AxsHG999TabLayout *state) {
    if (!state.installed.count) return;
    [NSLayoutConstraint deactivateConstraints:state.installed];
    UIView *content = state.content;
    BOOL intact = content != nil;
    for (UIControl *button in state.buttons) intact &= button.superview == content;
    // If UIKit has already installed a replacement chain, never revive the old one over it.
    if (intact && !axs_hg999_horizontalChain(content, state.buttons).count)
        [NSLayoutConstraint activateConstraints:state.native];
    state.installed = nil;
    state.native = nil;
    state.visible = nil;
}

void axs_hg999_prepareTabBarItemsForRebuild(SSTabBar *bar) {
    if (!NSThread.isMainThread || !bar) return;
    axs_hg999_releaseHorizontal(objc_getAssociatedObject(bar, &axs_hg999_tabLayoutKey));
}

static BOOL axs_hg999_sameButtons(NSArray *old, NSArray *buttons) {
    if (old.count != buttons.count) return NO;
    for (NSUInteger i = 0; i < buttons.count; ++i) if (old[i] != buttons[i]) return NO;
    return YES;
}

static NSArray<NSLayoutConstraint *> *axs_hg999_buildSlots(UIView *content, NSArray<UIControl *> *buttons,
                                                          NSIndexSet *visible, const double *widths) {
    NSMutableArray *slots = [NSMutableArray array];
    UIControl *previous = nil;
    for (NSUInteger i = 0; i < buttons.count; ++i) {
        UIControl *button = buttons[i];
        if ([visible containsIndex:i]) {
            [slots addObject:[button.leftAnchor constraintEqualToAnchor:previous ? previous.rightAnchor : content.leftAnchor]];
            [slots addObject:[button.widthAnchor constraintEqualToAnchor:content.widthAnchor multiplier:widths[i]]];
            previous = button;
        } else {
            // Keep an unambiguous, noninteractive location for the hidden native view.
            [slots addObject:[button.centerXAnchor constraintEqualToAnchor:content.centerXAnchor]];
            [slots addObject:[button.widthAnchor constraintEqualToAnchor:content.widthAnchor multiplier:1.0 / buttons.count]];
        }
    }
    return slots;
}

static void axs_hg999_reconcileTabBarItems(SSTabBar *bar, AxsHG999TabLayout *state) {
    BOOL enabled = axs_hg999_isOwnedTabItemBar(bar) && [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled];
    NSArray<UIControl *> *buttons = enabled ? axs_hg999_nativeItemButtons(bar) : @[];
    UIView *content = bar.contentView;
    bool nativeHidden[32] = {0}, requested[32] = {0}, hidden[32] = {0};
    double origins[32] = {0}, widths[32] = {0};
    NSUInteger count = buttons.count;
    for (NSUInteger i = 0; i < count; ++i) {
        UIControl *button = buttons[i];
        id<SSTabBarButtonItemProtocol> item = axs_hg999_modelForTabButton(bar, button);
        nativeHidden[i] = button.hidden && ![state.hiddenByPlugin containsObject:button];
        requested[i] = item && axs_hg999_isTabBarItemHidden(item.type);
    }
    BOOL changed = axs_hg999_tabItemSlots(0, 1, nativeHidden, requested, count, true, hidden, origins, widths);
    NSMutableIndexSet *visible = [NSMutableIndexSet indexSet];
    NSHashTable<UIControl *> *nextHidden = [NSHashTable weakObjectsHashTable];
    for (NSUInteger i = 0; i < count; ++i) {
        if (!hidden[i]) [visible addIndex:i];
        if (requested[i] && !nativeHidden[i]) [nextHidden addObject:buttons[i]];
    }
    for (UIControl *button in nextHidden) if (!button.hidden) button.hidden = YES;
    BOOL compact = changed && visible.count > 0;
    BOOL keep = compact && state.installed.count && state.content == content &&
        axs_hg999_sameButtons(state.buttons, buttons) && [state.visible isEqualToIndexSet:visible];
    if (keep) {
        NSArray *active = axs_hg999_horizontalChain(content, buttons);
        keep = active.count == state.installed.count;
        for (NSLayoutConstraint *c in state.installed) if ([active indexOfObjectIdenticalTo:c] == NSNotFound) keep = NO;
    }
    if (!keep) {
        axs_hg999_releaseHorizontal(state);
        NSArray *native = compact ? axs_hg999_horizontalChain(content, buttons) : nil;
        if (compact && axs_hg999_isNativeChain(content, buttons, native)) {
            NSArray *slots = axs_hg999_buildSlots(content, buttons, visible, widths);
            [NSLayoutConstraint deactivateConstraints:native];
            [NSLayoutConstraint activateConstraints:slots];
            state.content = content;
            state.buttons = buttons;
            state.native = native;
            state.installed = slots;
            state.visible = visible;
        } else {
            state.content = nil;
            state.buttons = nil;
        }
    }
    for (UIControl *button in state.hiddenByPlugin) {
        if (![nextHidden containsObject:button] && button.hidden) button.hidden = NO;
    }
    state.hiddenByPlugin = nextHidden;
}

void axs_hg999_applyTabBarItems(SSTabBar *bar) {
    if (!NSThread.isMainThread || !bar) return;
    AxsHG999TabLayout *state = objc_getAssociatedObject(bar, &axs_hg999_tabLayoutKey);
    if (!state) {
        if (!axs_hg999_isOwnedTabItemBar(bar)) return;
        state = [AxsHG999TabLayout new];
        objc_setAssociatedObject(bar, &axs_hg999_tabLayoutKey, state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    axs_hg999_observeTabItemPreferences();
    [UIView performWithoutAnimation:^{ axs_hg999_reconcileTabBarItems(bar, state); }];
}
