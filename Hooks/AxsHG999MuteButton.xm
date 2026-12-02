#import <objc/runtime.h>

#import "AxsHG999NativeInterfaces.h"
#import "AxsHG999StartupMute.h"

// 只绑定红果原生短视频点赞交互视图；不查找或遍历任意视图树。
static char axs_hg999_muteButtonBindingKey;

@interface AxsHG999MuteButtonBinding : NSObject
@property (nonatomic, weak) SSShortVideoRightInteractionLikeView *host;
@property (nonatomic, strong) UIButton *button;
@property (nonatomic, strong) id notificationToken;
- (instancetype)initWithHost:(SSShortVideoRightInteractionLikeView *)host;
- (void)refreshVisibility;
- (UIView *)nativeInteractionContainer;
- (void)layoutButton;
- (void)axs_hg999_muteButtonTapped:(UIButton *)sender;
@end

@implementation AxsHG999MuteButtonBinding

- (instancetype)initWithHost:(SSShortVideoRightInteractionLikeView *)host {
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
    button.adjustsImageWhenHighlighted = YES;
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

// 精确要求点赞视图直接挂在该版原生互动容器下；不向上遍历或猜测容器。
- (UIView *)nativeInteractionContainer {
    SSShortVideoRightInteractionLikeView *host = self.host;
    UIView *container = host.superview;
    Class containerClass = objc_lookUpClass("SSShortVideoRightInteractionView");
    if (!host || !container || !containerClass || ![container isKindOfClass:containerClass]) {
        return nil;
    }
    return container;
}

- (void)refreshVisibility {
    SSShortVideoRightInteractionLikeView *host = self.host;
    UIButton *button = self.button;
    if (!host || !button) {
        return;
    }

    UIView *container = [self nativeInteractionContainer];
    BOOL visible = host.window != nil && container != nil &&
                   !CGRectIsEmpty(host.bounds) && AxsHG999StartupMuted();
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
    SSShortVideoRightInteractionLikeView *host = self.host;
    UIButton *button = self.button;
    UIView *container = [self nativeInteractionContainer];
    if (!host || !button || !container || CGRectIsEmpty(host.bounds) || !host.likeIcon) {
        button.hidden = YES;
        return;
    }

    // 原生方法把点赞图标坐标直接转换到互动栏；按钮只放在图标正上方，不改原生布局。
    CGRect likeIconFrame = [host convertLikeIconFrameToView:container];
    if (CGRectIsNull(likeIconFrame) || CGRectIsEmpty(likeIconFrame)) {
        button.hidden = YES;
        return;
    }

    const CGFloat side = 44.0;
    const CGFloat gap = 8.0;
    CGRect buttonFrame = CGRectMake(CGRectGetMidX(likeIconFrame) - side * 0.5,
                                    CGRectGetMinY(likeIconFrame) - gap - side,
                                    side, side);
    // 若原生互动容器在该锚点上方没有足够空间，不显示按钮，不越出容器 bounds。
    if (!CGRectContainsRect(container.bounds, buttonFrame)) {
        button.hidden = YES;
        return;
    }

    button.frame = buttonFrame;
    button.imageView.contentMode = UIViewContentModeScaleAspectFit;
    button.imageEdgeInsets = UIEdgeInsetsMake(11.0, 11.0, 11.0, 11.0);
    button.layer.cornerRadius = side * 0.5;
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
    SSShortVideoRightInteractionLikeView *likeView, BOOL create) {
    if (!likeView) {
        return nil;
    }

    AxsHG999MuteButtonBinding *binding =
        objc_getAssociatedObject(likeView, &axs_hg999_muteButtonBindingKey);
    if (!binding && create) {
        binding = [[AxsHG999MuteButtonBinding alloc] initWithHost:likeView];
        if (binding) {
            objc_setAssociatedObject(likeView, &axs_hg999_muteButtonBindingKey,
                                     binding, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    return binding;
}

%hook SSShortVideoRightInteractionLikeView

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

%end
