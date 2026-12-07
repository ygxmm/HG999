#import <QuartzCore/QuartzCore.h>
#import "HG999Private.h"
#import "HG999DistributionBackgroundPolicy.h"

@interface HG999DistributionViewFill : NSObject
@property (nonatomic, weak) UIView *view;
@property (nonatomic, strong) UIColor *nativeColor;
@property (nonatomic, assign) BOOL changedColor;
@property (nonatomic, assign) BOOL changedOpaque;
- (void)clearView:(UIView *)view;
- (void)restore;
@end

@implementation HG999DistributionViewFill
- (void)clearView:(UIView *)view {
    if (!view) return;
    self.view = view;
    UIColor *color = view.backgroundColor;
    if (color && ![color isEqual:UIColor.clearColor]) {
        self.nativeColor = color;
        self.changedColor = YES;
        view.backgroundColor = UIColor.clearColor;
    }
    if (view.opaque) {
        self.changedOpaque = YES;
        view.opaque = NO;
    }
}

- (void)restore {
    UIView *view = self.view;
    if (self.changedColor && [view.backgroundColor isEqual:UIColor.clearColor]) {
        view.backgroundColor = self.nativeColor;
    }
    if (self.changedOpaque && !view.opaque) view.opaque = YES;
    self.view = nil;
    self.nativeColor = nil;
    self.changedColor = NO;
    self.changedOpaque = NO;
}
@end

static UIView *hg999_ownedDistributionSubview(SSShortVideoBottomDistributionView *card, UIView *view) {
    return view && view != card && [view isDescendantOfView:card] ? view : nil;
}

static CALayer *hg999_ownedDistributionGuideLayer(SSShortVideoBottomDistributionView *card) {
    CALayer *guide = card.seriesGuideBackgroundLayer;
    CALayer *rootLayer = card.layer;
    if (guide == rootLayer || [guide.delegate isKindOfClass:UIView.class]) return nil;
    for (CALayer *parent = guide.superlayer; parent; parent = parent.superlayer) {
        if (parent == rootLayer) return guide;
    }
    return nil;
}

static void hg999_setDistributionGuideHidden(CALayer *guide, BOOL hidden) {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    guide.hidden = hidden;
    [CATransaction commit];
}

@interface HG999DistributionAppearance : NSObject
@property (nonatomic, strong) HG999DistributionViewFill *cardFill;
@property (nonatomic, strong) HG999DistributionViewFill *contentFill;
@property (nonatomic, strong) HG999DistributionViewFill *subFill;
@property (nonatomic, weak) CALayer *hiddenGuide;
@property (nonatomic, assign) NSUInteger nativeUpdateDepth;
- (void)clearCard:(SSShortVideoBottomDistributionView *)card;
- (void)restore;
@end

@implementation HG999DistributionAppearance
- (void)restoreGuide {
    CALayer *guide = self.hiddenGuide;
    if (guide.hidden) hg999_setDistributionGuideHidden(guide, NO);
    self.hiddenGuide = nil;
}

- (void)restore {
    [UIView performWithoutAnimation:^{
        [self.cardFill restore];
        [self.contentFill restore];
        [self.subFill restore];
        [self restoreGuide];
    }];
}

- (void)clearCard:(SSShortVideoBottomDistributionView *)card {
    if (!self.cardFill) {
        self.cardFill = [[HG999DistributionViewFill alloc] init];
        self.contentFill = [[HG999DistributionViewFill alloc] init];
        self.subFill = [[HG999DistributionViewFill alloc] init];
    }
    UIView *content = hg999_ownedDistributionSubview(card, card.contentView);
    UIView *sub = hg999_ownedDistributionSubview(card, card.subBackgroundView);
    CALayer *guide = hg999_ownedDistributionGuideLayer(card);
    if (sub == content) sub = nil;

    [UIView performWithoutAnimation:^{
        // 先停用旧目标，再为替代目标设置样式，包括两个目标交换角色的情况。
        if (self.contentFill.view != content) [self.contentFill restore];
        if (self.subFill.view != sub) [self.subFill restore];
        if (self.hiddenGuide != guide) [self restoreGuide];
        [self.cardFill clearView:card];
        [self.contentFill clearView:content];
        [self.subFill clearView:sub];
        if (guide && !guide.hidden) {
            self.hiddenGuide = guide;
            hg999_setDistributionGuideHidden(guide, YES);
        }
    }];
}
@end

static char hg999_distributionAppearanceKey;
static NSHashTable<SSShortVideoBottomDistributionView *> *hg999_mountedDistributionCards;
static void hg999_updateDistributionBackground(SSShortVideoBottomDistributionView *card);

static HG999DistributionAppearance *hg999_distributionAppearance(
    SSShortVideoBottomDistributionView *card, BOOL create) {
    HG999DistributionAppearance *style = objc_getAssociatedObject(card, &hg999_distributionAppearanceKey);
    if (!style && create) {
        style = [[HG999DistributionAppearance alloc] init];
        objc_setAssociatedObject(card, &hg999_distributionAppearanceKey, style, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return style;
}

static void hg999_trackMountedDistributionCard(SSShortVideoBottomDistributionView *card) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        hg999_mountedDistributionCards = [NSHashTable weakObjectsHashTable];
        [[NSNotificationCenter defaultCenter]
            addObserverForName:HG999PreferencesChanged
                        object:[HG999Config hg999_shared]
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification *note) {
            (void)note;
            for (SSShortVideoBottomDistributionView *mounted in hg999_mountedDistributionCards.allObjects) {
                hg999_updateDistributionBackground(mounted);
            }
        }];
    });
    [hg999_mountedDistributionCards addObject:card];
}

static void hg999_updateDistributionBackground(SSShortVideoBottomDistributionView *card) {
    if (![NSThread isMainThread]) return;
    HG999DistributionAppearance *style = hg999_distributionAppearance(card, NO);
    BOOL mounted = card.window != nil;
    HG999DistributionAction action = hg999_distributionBackgroundAction(mounted,
        [[HG999Config hg999_shared] hg999_isEnabled],
        hg999_isVideoFullscreenEnabled(), style.nativeUpdateDepth);
    if (action == HG999DistributionDefer) return;

    if (mounted) hg999_trackMountedDistributionCard(card);
    else [hg999_mountedDistributionCards removeObject:card];
    if (action == HG999DistributionRestore) {
        if (style) {
            [style restore];
            objc_setAssociatedObject(card, &hg999_distributionAppearanceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    [hg999_distributionAppearance(card, YES) clearCard:card];
}

static HG999DistributionAppearance *hg999_beginDistributionNativeUpdate(
    SSShortVideoBottomDistributionView *card) {
    if (![NSThread isMainThread]) return nil;
    HG999DistributionAppearance *style = hg999_distributionAppearance(card, YES);
    if (style.nativeUpdateDepth++ == 0 && style.cardFill) [style restore];
    return style;
}

static void hg999_endDistributionNativeUpdate(SSShortVideoBottomDistributionView *card,
                                                  HG999DistributionAppearance *style) {
    if (!style) return;
    --style.nativeUpdateDepth;
    hg999_updateDistributionBackground(card);
}

%hook SSShortVideoBottomDistributionView

- (void)renderWithModel:(id)model {
    HG999DistributionAppearance *style = hg999_beginDistributionNativeUpdate(self);
    @try { %orig(model); }
    @finally { hg999_endDistributionNativeUpdate(self, style); }
}

- (void)updateSeriesGuideVisibility:(BOOL)visible {
    HG999DistributionAppearance *style = hg999_beginDistributionNativeUpdate(self);
    @try { %orig(visible); }
    @finally { hg999_endDistributionNativeUpdate(self, style); }
}

- (void)layoutSubviews {
    %orig;
    hg999_updateDistributionBackground(self);
}

- (void)didMoveToWindow {
    %orig;
    hg999_updateDistributionBackground(self);
}

%end
