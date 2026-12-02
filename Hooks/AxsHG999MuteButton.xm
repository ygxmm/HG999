#import <objc/runtime.h>

#import "AxsHG999NativeInterfaces.h"
#import "AxsHG999StartupMute.h"

// 只绑定红果原生短视频头像视图；不查找或遍历任意视图树。
static char axs_hg999_muteButtonBindingKey;

@interface AxsHG999MuteButtonBinding : NSObject
@property (nonatomic, weak) SSShortVideoRightInteractionAvatarView *host;
@property (nonatomic, strong) UIButton *button;
@property (nonatomic, strong) id notificationToken;
- (instancetype)initWithHost:(SSShortVideoRightInteractionAvatarView *)host;
- (void)refreshVisibility;
- (UIView *)nativeButtonHostWithFrame:(CGRect *)buttonFrame;
- (void)layoutButton;
- (void)axs_hg999_muteButtonTapped:(UIButton *)sender;
@end

@implementation AxsHG999MuteButtonBinding

- (instancetype)initWithHost:(SSShortVideoRightInteractionAvatarView *)host {
    self = [super init];
    if (!self) {
        return nil;
    }

    _host = host;
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.accessibilityLabel = @"解除静音";
    button.accessibilityHint = @"恢复短视频声音";
    button.accessibilityIdentifier = @"AxsHG999StartupUnmuteButton";
    button.tintColor = UIColor.whiteColor;
    button.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.58];
    button.layer.cornerRadius = 22.0;
    button.layer.masksToBounds = YES;
    button.exclusiveTouch = YES;
    if (@available(iOS 13.0, *)) {
        UIImage *speaker = [UIImage systemImageNamed:@"speaker.wave.2.fill"];
        [button setImage:speaker forState:UIControlStateNormal];
    }
    if (!button.imageView.image) {
        [button setTitle:@"🔊" forState:UIControlStateNormal];
    }
    [button addTarget:self action:@selector(axs_hg999_muteButtonTapped:)
     forControlEvents:UIControlEventTouchUpInside];
    button.hidden = YES;
    _button = button;

    __weak AxsHG999MuteButtonBinding *weakSelf = self;
    _notificationToken = [[NSNotificationCenter defaultCenter]
        addObserverForName:AxsHG999StartupMuteDidEnd
                    object:nil
                     queue:[NSOperationQueue mainQueue]
                usingBlock:^(__unused NSNotification *note) {
        [weakSelf refreshVisibility];
    }];
    return self;
}

- (void)dealloc {
    if (_notificationToken) {
        [[NSNotificationCenter defaultCenter] removeObserver:_notificationToken];
    }
}

// 从真实互动栏沿同卡祖先向上找首个容得下热区的宿主，止于原生控件根。
- (UIView *)nativeButtonHostWithFrame:(CGRect *)buttonFrame {
    SSShortVideoRightInteractionAvatarView *host = self.host;
    UIView *avatar = (UIView *)host.avatarView;
    UIView *interaction = host.superview;
    Class interactionClass = objc_lookUpClass("SSShortVideoRightInteractionView");
    Class rootClass = objc_lookUpClass("FQVShortVideoVPlayerControlView");
    if (!host || !avatar || !interaction || !interactionClass || !rootClass ||
        ![interaction isKindOfClass:interactionClass] || host.hidden || avatar.hidden ||
        host.window == nil || avatar.window != host.window || CGRectIsEmpty(avatar.bounds)) {
        return nil;
    }

    UIView *root = interaction;
    while (root && ![root isKindOfClass:rootClass]) {
        root = root.superview;
    }
    if (!root || root.hidden || ![host isDescendantOfView:root]) {
        return nil;
    }

    const CGFloat side = 44.0;
    const CGFloat gap = 8.0;
    for (UIView *candidate = interaction; candidate; candidate = candidate.superview) {
        if (candidate.hidden) {
            return nil;
        }
        CGRect avatarFrame = [host convertRect:host.bounds toView:candidate];
        CGRect frame = CGRectMake(CGRectGetMidX(avatarFrame) - side * 0.5,
                                  CGRectGetMinY(avatarFrame) - gap - side,
                                  side, side);
        if (!CGRectIsNull(avatarFrame) && !CGRectIsEmpty(avatarFrame) &&
            CGRectContainsRect(candidate.bounds, frame)) {
            if (buttonFrame) {
                *buttonFrame = frame;
            }
            return candidate;
        }
        if (candidate == root) {
            break;
        }
    }
    return nil;
}

- (void)refreshVisibility {
    SSShortVideoRightInteractionAvatarView *host = self.host;
    UIButton *button = self.button;
    if (!host || !button) {
        return;
    }

    UIView *container = [self nativeButtonHostWithFrame:NULL];
    BOOL visible = container != nil && !CGRectIsEmpty(host.bounds) &&
                   AxsHG999StartupMuted();
    button.hidden = !visible;
    button.userInteractionEnabled = visible;
    if (!visible) {
        [button removeFromSuperview];
        return;
    }

    if (button.superview != container) {
        [container addSubview:button];
    }
    [self layoutButton];
}

- (void)layoutButton {
    SSShortVideoRightInteractionAvatarView *host = self.host;
    UIButton *button = self.button;
    CGRect buttonFrame = CGRectNull;
    UIView *container = [self nativeButtonHostWithFrame:&buttonFrame];
    if (!host || !button || !container || CGRectIsEmpty(host.bounds)) {
        button.hidden = YES;
        return;
    }

    if (button.superview != container) {
        [container addSubview:button];
    }
    button.frame = buttonFrame;
    button.imageView.contentMode = UIViewContentModeScaleAspectFit;
    button.layer.cornerRadius = CGRectGetWidth(button.bounds) * 0.5;
    [container bringSubviewToFront:button];
}

- (void)axs_hg999_muteButtonTapped:(UIButton *)sender {
    (void)sender;
    if (!AxsHG999StartupMuted()) {
        [self refreshVisibility];
        return;
    }

    AxsHG999ReleaseStartupMute();
    [self refreshVisibility];
}

@end

static AxsHG999MuteButtonBinding *axs_hg999_muteButtonBinding(
    SSShortVideoRightInteractionAvatarView *avatarView, BOOL create) {
    if (!avatarView) {
        return nil;
    }

    AxsHG999MuteButtonBinding *binding =
        objc_getAssociatedObject(avatarView, &axs_hg999_muteButtonBindingKey);
    if (!binding && create) {
        binding = [[AxsHG999MuteButtonBinding alloc] initWithHost:avatarView];
        if (binding) {
            objc_setAssociatedObject(avatarView, &axs_hg999_muteButtonBindingKey,
                                     binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    return binding;
}

%hook SSShortVideoRightInteractionAvatarView

- (void)layoutSubviews {
    %orig;
    AxsHG999MuteButtonBinding *binding = axs_hg999_muteButtonBinding(self, YES);
    [binding refreshVisibility];
}

- (void)didMoveToWindow {
    %orig;
    AxsHG999MuteButtonBinding *binding = axs_hg999_muteButtonBinding(self, NO);
    [binding refreshVisibility];
}

- (void)didMoveToSuperview {
    %orig;
    AxsHG999MuteButtonBinding *binding = axs_hg999_muteButtonBinding(self, NO);
    [binding refreshVisibility];
}

- (void)setHidden:(BOOL)hidden {
    %orig;
    AxsHG999MuteButtonBinding *binding = axs_hg999_muteButtonBinding(self, NO);
    [binding refreshVisibility];
}

%end
