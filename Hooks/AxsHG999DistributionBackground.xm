#import <QuartzCore/QuartzCore.h>
#import "AxsHG999Private.h"
#import "AxsHG999DistributionBackgroundPolicy.h"

@interface AxsHG999DistributionViewFill : NSObject
@property (nonatomic, weak) UIView *view;
@property (nonatomic, strong) UIColor *nativeColor;
@property (nonatomic, assign) BOOL changedColor;
@property (nonatomic, assign) BOOL changedOpaque;
- (void)clearView:(UIView *)view;
- (void)restore;
@end

@implementation AxsHG999DistributionViewFill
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

static UIView *axs_hg999_ownedDistributionSubview(SSShortVideoBottomDistributionView *card, UIView *view) {
    return view && view != card && [view isDescendantOfView:card] ? view : nil;
}

static CALayer *axs_hg999_ownedDistributionGuideLayer(SSShortVideoBottomDistributionView *card) {
    CALayer *guide = card.seriesGuideBackgroundLayer;
    CALayer *rootLayer = card.layer;
    if (guide == rootLayer || [guide.delegate isKindOfClass:UIView.class]) return nil;
    for (CALayer *parent = guide.superlayer; parent; parent = parent.superlayer) {
        if (parent == rootLayer) return guide;
    }
    return nil;
}

static void axs_hg999_setDistributionGuideHidden(CALayer *guide, BOOL hidden) {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    guide.hidden = hidden;
    [CATransaction commit];
}

@interface AxsHG999DistributionAppearance : NSObject
@property (nonatomic, strong) AxsHG999DistributionViewFill *cardFill;
@property (nonatomic, strong) AxsHG999DistributionViewFill *contentFill;
@property (nonatomic, strong) AxsHG999DistributionViewFill *subFill;
@property (nonatomic, weak) CALayer *hiddenGuide;
@property (nonatomic, assign) NSUInteger nativeUpdateDepth;
- (void)clearCard:(SSShortVideoBottomDistributionView *)card;
- (void)restore;
@end

@implementation AxsHG999DistributionAppearance
- (void)restoreGuide {
    CALayer *guide = self.hiddenGuide;
    if (guide.hidden) axs_hg999_setDistributionGuideHidden(guide, NO);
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
        self.cardFill = [[AxsHG999DistributionViewFill alloc] init];
        self.contentFill = [[AxsHG999DistributionViewFill alloc] init];
        self.subFill = [[AxsHG999DistributionViewFill alloc] init];
    }
    UIView *content = axs_hg999_ownedDistributionSubview(card, card.contentView);
    UIView *sub = axs_hg999_ownedDistributionSubview(card, card.subBackgroundView);
    CALayer *guide = axs_hg999_ownedDistributionGuideLayer(card);
    if (sub == content) sub = nil;

    [UIView performWithoutAnimation:^{
        // Retire old targets before styling their replacements, including swapped roles.
        if (self.contentFill.view != content) [self.contentFill restore];
        if (self.subFill.view != sub) [self.subFill restore];
        if (self.hiddenGuide != guide) [self restoreGuide];
        [self.cardFill clearView:card];
        [self.contentFill clearView:content];
        [self.subFill clearView:sub];
        if (guide && !guide.hidden) {
            self.hiddenGuide = guide;
            axs_hg999_setDistributionGuideHidden(guide, YES);
        }
    }];
}
@end

static char axs_hg999_distributionAppearanceKey;
static NSHashTable<SSShortVideoBottomDistributionView *> *axs_hg999_mountedDistributionCards;
static void axs_hg999_updateDistributionBackground(SSShortVideoBottomDistributionView *card);

static AxsHG999DistributionAppearance *axs_hg999_distributionAppearance(
    SSShortVideoBottomDistributionView *card, BOOL create) {
    AxsHG999DistributionAppearance *style = objc_getAssociatedObject(card, &axs_hg999_distributionAppearanceKey);
    if (!style && create) {
        style = [[AxsHG999DistributionAppearance alloc] init];
        objc_setAssociatedObject(card, &axs_hg999_distributionAppearanceKey, style, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return style;
}

static void axs_hg999_trackMountedDistributionCard(SSShortVideoBottomDistributionView *card) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        axs_hg999_mountedDistributionCards = [NSHashTable weakObjectsHashTable];
        [[NSNotificationCenter defaultCenter]
            addObserverForName:AxsHG999PreferencesChanged
                        object:[AxsHG999Config axs_hg999_shared]
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification *note) {
            (void)note;
            for (SSShortVideoBottomDistributionView *mounted in axs_hg999_mountedDistributionCards.allObjects) {
                axs_hg999_updateDistributionBackground(mounted);
            }
        }];
    });
    [axs_hg999_mountedDistributionCards addObject:card];
}

static void axs_hg999_updateDistributionBackground(SSShortVideoBottomDistributionView *card) {
    if (![NSThread isMainThread]) return;
    AxsHG999DistributionAppearance *style = axs_hg999_distributionAppearance(card, NO);
    BOOL mounted = card.window != nil;
    AxsHG999DistributionAction action = axs_hg999_distributionBackgroundAction(mounted,
        [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled],
        axs_hg999_isVideoFullscreenEnabled(), style.nativeUpdateDepth);
    if (action == AxsHG999DistributionDefer) return;

    if (mounted) axs_hg999_trackMountedDistributionCard(card);
    else [axs_hg999_mountedDistributionCards removeObject:card];
    if (action == AxsHG999DistributionRestore) {
        if (style) {
            [style restore];
            objc_setAssociatedObject(card, &axs_hg999_distributionAppearanceKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        return;
    }
    [axs_hg999_distributionAppearance(card, YES) clearCard:card];
}

static AxsHG999DistributionAppearance *axs_hg999_beginDistributionNativeUpdate(
    SSShortVideoBottomDistributionView *card) {
    if (![NSThread isMainThread]) return nil;
    AxsHG999DistributionAppearance *style = axs_hg999_distributionAppearance(card, YES);
    if (style.nativeUpdateDepth++ == 0 && style.cardFill) [style restore];
    return style;
}

static void axs_hg999_endDistributionNativeUpdate(SSShortVideoBottomDistributionView *card,
                                                  AxsHG999DistributionAppearance *style) {
    if (!style) return;
    --style.nativeUpdateDepth;
    axs_hg999_updateDistributionBackground(card);
}

%hook SSShortVideoBottomDistributionView

- (void)renderWithModel:(id)model {
    AxsHG999DistributionAppearance *style = axs_hg999_beginDistributionNativeUpdate(self);
    @try { %orig(model); }
    @finally { axs_hg999_endDistributionNativeUpdate(self, style); }
}

- (void)updateSeriesGuideVisibility:(BOOL)visible {
    AxsHG999DistributionAppearance *style = axs_hg999_beginDistributionNativeUpdate(self);
    @try { %orig(visible); }
    @finally { axs_hg999_endDistributionNativeUpdate(self, style); }
}

- (void)layoutSubviews {
    %orig;
    axs_hg999_updateDistributionBackground(self);
}

- (void)didMoveToWindow {
    %orig;
    axs_hg999_updateDistributionBackground(self);
}

%end
