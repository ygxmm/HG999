#import <objc/runtime.h>

#import "HG999NativeInterfaces.h"
#import "HG999StartupMute.h"
#import "HG999MuteButtonGeometry.h"

// 按钮唯一归属为同卡 LikeView/rightInteractionView；头像只用于优先几何锚定。
static char hg999_likeMuteBindingKey;
static char hg999_interactionMuteBindingKey;

static uintptr_t hg999_muteObjectIdentity(id object) {
    return (uintptr_t)(__bridge void *)object;
}

@interface HG999MuteButtonBinding : NSObject
@property (nonatomic, weak) SSShortVideoRightInteractionLikeView *likeView;
@property (nonatomic, weak) SSShortVideoRightInteractionView *interaction;
@property (nonatomic, weak) FQVShortVideoBaseInfoView *infoView;
@property (nonatomic, strong) UIButton *button;
@property (nonatomic, strong) id notificationToken;
@property (nonatomic, assign) BOOL active;
@property (nonatomic, assign) BOOL savedClipsToBounds;
@property (nonatomic, assign) BOOL appliedClipsToBounds;
@property (nonatomic, assign) BOOL hasAppliedClipping;
- (instancetype)initWithLikeView:(SSShortVideoRightInteractionLikeView *)likeView;
- (void)attachToInteraction:(SSShortVideoRightInteractionView *)interaction infoView:(FQVShortVideoBaseInfoView *)infoView;
- (void)commitAfterNativeLayoutForInfoView:(FQVShortVideoBaseInfoView *)infoView;
- (void)detachFromCurrentInteraction;
- (void)withdrawButton;
- (BOOL)isCurrentForInfoView:(FQVShortVideoBaseInfoView *)infoView;
- (BOOL)acceptsButtonPoint:(CGPoint)point;
- (void)hg999_muteButtonTapped:(UIButton *)sender;
@end

@implementation HG999MuteButtonBinding

- (instancetype)initWithLikeView:(SSShortVideoRightInteractionLikeView *)likeView {
    self = [super init];
    if (!self) return nil;
    _likeView = likeView;
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.accessibilityLabel = @"解除静音";
    button.accessibilityHint = @"恢复短视频声音";
    button.accessibilityIdentifier = @"HG999StartupUnmuteButton";
    button.tintColor = UIColor.whiteColor;
    button.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.58];
    button.layer.cornerRadius = 22.0;
    button.layer.masksToBounds = YES;
    button.exclusiveTouch = YES;
    if (@available(iOS 13.0, *)) {
        UIImage *speaker = [UIImage systemImageNamed:@"speaker.wave.2.fill"];
        [button setImage:speaker forState:UIControlStateNormal];
    }
    if (!button.imageView.image) [button setTitle:@"🔊" forState:UIControlStateNormal];
    [button addTarget:self action:@selector(hg999_muteButtonTapped:)
     forControlEvents:UIControlEventTouchUpInside];
    button.hidden = YES;
    button.userInteractionEnabled = NO;
    _button = button;

    __weak HG999MuteButtonBinding *weakSelf = self;
    _notificationToken = [[NSNotificationCenter defaultCenter]
        addObserverForName:HG999StartupMuteDidEnd object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(__unused NSNotification *note) {
        HG999MuteButtonBinding *binding = weakSelf;
        if (binding && [binding isCurrentForInfoView:binding.infoView]) [binding withdrawButton];
    }];
    return self;
}

- (void)dealloc {
    if (_notificationToken) [[NSNotificationCenter defaultCenter] removeObserver:_notificationToken];
}

- (BOOL)isCurrentForInfoView:(FQVShortVideoBaseInfoView *)infoView {
    SSShortVideoRightInteractionLikeView *likeView = self.likeView;
    SSShortVideoRightInteractionView *interaction = self.interaction;
    uintptr_t owner = hg999_muteObjectIdentity(self);
    return self.active && likeView && interaction && infoView && self.infoView == infoView &&
        likeView.superview == interaction && interaction.superview == infoView &&
        infoView.rightInteractionView == interaction &&
        hg999_muteBindingMatches(owner, hg999_muteObjectIdentity(
            objc_getAssociatedObject(likeView, &hg999_likeMuteBindingKey))) &&
        hg999_muteBindingMatches(owner, hg999_muteObjectIdentity(
            objc_getAssociatedObject(interaction, &hg999_interactionMuteBindingKey)));
}

- (void)attachToInteraction:(SSShortVideoRightInteractionView *)interaction infoView:(FQVShortVideoBaseInfoView *)infoView {
    if (self.interaction != interaction) {
        [self detachFromCurrentInteraction];
        self.interaction = interaction;
        self.hasAppliedClipping = NO;
    }
    self.infoView = infoView;
    HG999MuteButtonBinding *other =
        objc_getAssociatedObject(interaction, &hg999_interactionMuteBindingKey);
    if (other && other != self) [other detachFromCurrentInteraction];
    self.active = YES;
    objc_setAssociatedObject(interaction, &hg999_interactionMuteBindingKey,
                             self, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

- (void)restoreNativeClipping {
    SSShortVideoRightInteractionView *interaction = self.interaction;
    if (!interaction || !self.hasAppliedClipping ||
        objc_getAssociatedObject(interaction, &hg999_interactionMuteBindingKey) != self) return;
    if (interaction.clipsToBounds == self.appliedClipsToBounds) {
        interaction.clipsToBounds = self.savedClipsToBounds;
    }
    self.hasAppliedClipping = NO;
}

- (void)withdrawButton {
    self.button.hidden = YES;
    self.button.userInteractionEnabled = NO;
    [self.button removeFromSuperview];
    [self restoreNativeClipping];
}

- (void)detachFromCurrentInteraction {
    SSShortVideoRightInteractionView *interaction = self.interaction;
    [self withdrawButton];
    if (interaction && objc_getAssociatedObject(interaction,
            &hg999_interactionMuteBindingKey) == self) {
        objc_setAssociatedObject(interaction, &hg999_interactionMuteBindingKey,
                                 nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    self.active = NO;
    self.interaction = nil;
    self.infoView = nil;
    self.hasAppliedClipping = NO;
}

- (BOOL)acceptsButtonPoint:(CGPoint)point {
    UIButton *button = self.button;
    if (!button || button.hidden || !button.userInteractionEnabled ||
        button.superview != self.interaction || !self.infoView ||
        ![self isCurrentForInfoView:self.infoView]) return NO;
    HG999MuteRect rect = {button.frame.origin.x, button.frame.origin.y,
                             button.frame.size.width, button.frame.size.height};
    HG999MutePoint target = {point.x, point.y};
    return hg999_muteButtonContainsPoint(rect, target);
}

- (void)commitAfterNativeLayoutForInfoView:(FQVShortVideoBaseInfoView *)infoView {
    SSShortVideoRightInteractionLikeView *likeView = self.likeView;
    SSShortVideoRightInteractionView *interaction = self.interaction;
    if (![self isCurrentForInfoView:infoView] || !likeView || !interaction) {
        [self detachFromCurrentInteraction];
        return;
    }
    BOOL hostVisible = !infoView.hidden && infoView.window && !interaction.hidden &&
        interaction.window == infoView.window && !likeView.hidden && likeView.window == infoView.window;
    HG999MuteRect avatarAnchor = {0, 0, 0, 0};
    HG999MuteRect collectAnchor = {0, 0, 0, 0};
    BOOL avatarValid = NO;
    BOOL collectValid = NO;
    if (hostVisible) {
        Class avatarClass = objc_getClass("SSShortVideoRightInteractionAvatarView");
        UIView *uniqueAvatar = nil;
        NSUInteger count = MIN(interaction.subviews.count, (NSUInteger)16);
        for (NSUInteger i = 0; i < count; i++) {
            UIView *candidate = interaction.subviews[i];
            if (!avatarClass || ![candidate isKindOfClass:avatarClass] || candidate.hidden || candidate.alpha <= 0.01) continue;
            UIView *image = (UIView *)[(SSShortVideoRightInteractionAvatarView *)candidate avatarView];
            if (!image || image.hidden || image.alpha <= 0.01 || image.window != interaction.window || CGRectIsEmpty(image.bounds)) continue;
            if (uniqueAvatar) { uniqueAvatar = nil; break; }
            uniqueAvatar = candidate;
        }
        if (uniqueAvatar) {
            UIView *image = (UIView *)[(SSShortVideoRightInteractionAvatarView *)uniqueAvatar avatarView];
            CGRect frame = [image convertRect:image.bounds toView:interaction];
            avatarValid = !CGRectIsNull(frame) && !CGRectIsEmpty(frame);
            if (avatarValid) avatarAnchor = (HG999MuteRect){frame.origin.x, frame.origin.y, frame.size.width, frame.size.height};
        }
        if (!avatarValid) {
            Class collectClass = objc_getClass("SSShortVideoRightInteractionCollectView");
            UIView *uniqueCollect = nil;
            for (NSUInteger i = 0; i < count; i++) {
                UIView *candidate = interaction.subviews[i];
                if (!collectClass || ![candidate isKindOfClass:collectClass] || candidate.hidden || candidate.alpha <= 0.01) continue;
                if (uniqueCollect) { uniqueCollect = nil; break; }
                uniqueCollect = candidate;
            }
            UIImageView *starIcon = [(SSShortVideoRightInteractionCollectView *)uniqueCollect starIcon];
            if (uniqueCollect && starIcon && !starIcon.hidden && starIcon.alpha > 0.01 &&
                starIcon.window == interaction.window && !CGRectIsEmpty(starIcon.bounds)) {
                CGRect frame = [(SSShortVideoRightInteractionCollectView *)uniqueCollect convertCollectIconFrameToView:interaction];
                if (CGRectIsNull(frame) || CGRectIsEmpty(frame)) frame = [starIcon convertRect:starIcon.bounds toView:interaction];
                collectValid = !CGRectIsNull(frame) && !CGRectIsEmpty(frame);
                if (collectValid) collectAnchor = (HG999MuteRect){frame.origin.x, frame.origin.y, frame.size.width, frame.size.height};
            }
        }
    }
    HG999MuteRect anchor = {0, 0, 0, 0};
    BOOL anchorValid = hg999_muteSelectAnchor(avatarValid, avatarAnchor, collectValid, collectAnchor, &anchor);
    BOOL show = hg999_muteButtonShouldShow(HG999StartupMuted(),
        [self isCurrentForInfoView:infoView], !infoView.hidden && infoView.window != nil,
        !interaction.hidden && interaction.window == infoView.window,
        !likeView.hidden && likeView.window == infoView.window, anchorValid);
    if (!show) { [self withdrawButton]; return; }

    HG999MuteRect calculated = hg999_muteButtonFrame(anchor, 8.0, 44.0);
    CGRect frame = CGRectMake(calculated.x, calculated.y, calculated.width, calculated.height);
    if (self.hasAppliedClipping && interaction.clipsToBounds != self.appliedClipsToBounds) {
        self.savedClipsToBounds = interaction.clipsToBounds;
    } else if (!self.hasAppliedClipping) {
        self.savedClipsToBounds = interaction.clipsToBounds;
    }
    if (interaction.clipsToBounds) interaction.clipsToBounds = NO;
    self.appliedClipsToBounds = NO;
    self.hasAppliedClipping = YES;
    UIButton *button = self.button;
    if (button.superview != interaction) [interaction addSubview:button];
    button.frame = frame;
    button.hidden = NO;
    button.userInteractionEnabled = YES;
    button.imageView.contentMode = UIViewContentModeScaleAspectFit;
    button.layer.cornerRadius = 22.0;
    [interaction bringSubviewToFront:button];
}

- (void)hg999_muteButtonTapped:(UIButton *)sender {
    if (sender != self.button || ![self isCurrentForInfoView:self.infoView] ||
        sender.superview != self.interaction) return;
    if (HG999StartupMuted()) HG999ReleaseStartupMute();
    [self withdrawButton];
}

@end

static HG999MuteButtonBinding *hg999_muteButtonBindingForLike(
    SSShortVideoRightInteractionLikeView *likeView, BOOL create) {
    if (!likeView) return nil;
    HG999MuteButtonBinding *binding = objc_getAssociatedObject(likeView, &hg999_likeMuteBindingKey);
    if (!binding && create) {
        binding = [[HG999MuteButtonBinding alloc] initWithLikeView:likeView];
        if (binding) objc_setAssociatedObject(likeView, &hg999_likeMuteBindingKey,
                                               binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    return binding;
}

static HG999MuteButtonBinding *hg999_muteButtonSynchronizeLike(
    SSShortVideoRightInteractionLikeView *likeView, BOOL create) {
    HG999MuteButtonBinding *binding = hg999_muteButtonBindingForLike(likeView, create);
    if (!binding) return nil;
    UIView *parent = likeView.superview;
    UIView *infoCandidate = parent.superview;
    Class interactionClass = objc_getClass("SSShortVideoRightInteractionView");
    Class infoClass = objc_getClass("FQVShortVideoBaseInfoView");
    if (!interactionClass || !infoClass || ![parent isKindOfClass:interactionClass] ||
        ![infoCandidate isKindOfClass:infoClass]) {
        [binding detachFromCurrentInteraction];
        return binding;
    }
    SSShortVideoRightInteractionView *interaction = (id)parent;
    FQVShortVideoBaseInfoView *infoView = (id)infoCandidate;
    if (infoView.rightInteractionView != interaction) {
        [binding detachFromCurrentInteraction];
        return binding;
    }
    [binding attachToInteraction:interaction infoView:infoView];
    [binding commitAfterNativeLayoutForInfoView:infoView];
    return binding;
}

static void hg999_muteButtonCommitForInfoLayout(FQVShortVideoBaseInfoView *infoView) {
    UIView *candidate = infoView.rightInteractionView;
    Class interactionClass = objc_getClass("SSShortVideoRightInteractionView");
    Class likeClass = objc_getClass("SSShortVideoRightInteractionLikeView");
    if (!candidate || !interactionClass || !likeClass || ![candidate isKindOfClass:interactionClass]) return;
    SSShortVideoRightInteractionView *interaction = (id)candidate;
    SSShortVideoRightInteractionLikeView *likeView = nil;
    NSUInteger count = MIN(interaction.subviews.count, (NSUInteger)16);
    for (NSUInteger i = 0; i < count; i++) {
        UIView *child = interaction.subviews[i];
        if (![child isKindOfClass:likeClass]) continue;
        if (likeView) { likeView = nil; break; }
        likeView = (id)child;
    }
    if (!likeView) {
        HG999MuteButtonBinding *old = objc_getAssociatedObject(interaction, &hg999_interactionMuteBindingKey);
        [old detachFromCurrentInteraction];
        return;
    }
    hg999_muteButtonSynchronizeLike(likeView, YES);
}

static void hg999_muteButtonRefreshFromAvatar(SSShortVideoRightInteractionAvatarView *avatar) {
    UIView *parent = avatar.superview;
    Class interactionClass = objc_getClass("SSShortVideoRightInteractionView");
    if (!interactionClass || ![parent isKindOfClass:interactionClass]) return;
    HG999MuteButtonBinding *binding = objc_getAssociatedObject(parent, &hg999_interactionMuteBindingKey);
    if (binding) [binding commitAfterNativeLayoutForInfoView:binding.infoView];
}

static void hg999_muteButtonRefreshFromCollect(SSShortVideoRightInteractionCollectView *collectView) {
    UIView *parent = collectView.superview;
    Class interactionClass = objc_getClass("SSShortVideoRightInteractionView");
    if (!interactionClass || ![parent isKindOfClass:interactionClass]) return;
    HG999MuteButtonBinding *binding = objc_getAssociatedObject(parent, &hg999_interactionMuteBindingKey);
    if (binding) [binding commitAfterNativeLayoutForInfoView:binding.infoView];
}

%hook FQVShortVideoBaseInfoView

- (void)layoutRightInteractionViewWithAboveProgressView:(id)progressView {
    %orig(progressView);
    hg999_muteButtonCommitForInfoLayout(self);
}

%end

%hook SSShortVideoRightInteractionLikeView

- (void)layoutSubviews {
    %orig;
    hg999_muteButtonSynchronizeLike(self, YES);
}

- (void)didMoveToSuperview {
    %orig;
    hg999_muteButtonSynchronizeLike(self, YES);
}

- (void)didMoveToWindow {
    %orig;
    HG999MuteButtonBinding *binding = hg999_muteButtonBindingForLike(self, NO);
    if (!self.window) [binding withdrawButton];
    else hg999_muteButtonSynchronizeLike(self, NO);
}

- (void)setHidden:(BOOL)hidden {
    %orig;
    HG999MuteButtonBinding *binding = hg999_muteButtonBindingForLike(self, NO);
    if (hidden) [binding withdrawButton];
    else hg999_muteButtonSynchronizeLike(self, NO);
}

%end

%hook SSShortVideoRightInteractionAvatarView

- (void)layoutSubviews {
    %orig;
    hg999_muteButtonRefreshFromAvatar(self);
}

- (void)didMoveToSuperview {
    UIView *oldParent = self.superview;
    Class interactionClass = objc_getClass("SSShortVideoRightInteractionView");
    HG999MuteButtonBinding *oldBinding = interactionClass && [oldParent isKindOfClass:interactionClass]
        ? objc_getAssociatedObject(oldParent, &hg999_interactionMuteBindingKey) : nil;
    %orig;
    [oldBinding commitAfterNativeLayoutForInfoView:oldBinding.infoView];
    hg999_muteButtonRefreshFromAvatar(self);
}

- (void)didMoveToWindow {
    %orig;
    hg999_muteButtonRefreshFromAvatar(self);
}

- (void)setHidden:(BOOL)hidden {
    %orig;
    hg999_muteButtonRefreshFromAvatar(self);
}

%end

%hook SSShortVideoRightInteractionCollectView

- (void)layoutSubviews {
    %orig;
    hg999_muteButtonRefreshFromCollect(self);
}

- (void)didMoveToSuperview {
    UIView *oldParent = self.superview;
    Class interactionClass = objc_getClass("SSShortVideoRightInteractionView");
    HG999MuteButtonBinding *oldBinding = interactionClass && [oldParent isKindOfClass:interactionClass]
        ? objc_getAssociatedObject(oldParent, &hg999_interactionMuteBindingKey) : nil;
    %orig;
    [oldBinding commitAfterNativeLayoutForInfoView:oldBinding.infoView];
    hg999_muteButtonRefreshFromCollect(self);
}

- (void)setHidden:(BOOL)hidden {
    %orig;
    hg999_muteButtonRefreshFromCollect(self);
}

%end

%hook SSShortVideoRightInteractionView

- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    if (%orig(point, event)) return YES;
    HG999MuteButtonBinding *binding =
        objc_getAssociatedObject(self, &hg999_interactionMuteBindingKey);
    return [binding acceptsButtonPoint:point];
}

%end
