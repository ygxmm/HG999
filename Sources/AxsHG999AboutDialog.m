#import "AxsHG999Private.h"

#define AXS_HG999_STRINGIFY_INNER(value) #value
#define AXS_HG999_STRINGIFY(value) AXS_HG999_STRINGIFY_INNER(value)

static NSString * const AxsHG999RepositoryURL = @"https://github.com/ygxmm/HG999";
static NSString * const AxsHG999LicenseDate = @"2026-12-05";

// 保留 LICENSE 原文，独立 dylib 也能离线显示。
static NSString * const AxsHG999LicenseText =
    @"MIT License\n\n"
    @"Copyright (c) 2026 ygxmm\n\n"
    @"Permission is hereby granted, free of charge, to any person obtaining a copy\n"
    @"of this software and associated documentation files (the \"Software\"), to deal\n"
    @"in the Software without restriction, including without limitation the rights\n"
    @"to use, copy, modify, merge, publish, distribute, sublicense, and/or sell\n"
    @"copies of the Software, and to permit persons to whom the Software is\n"
    @"furnished to do so, subject to the following conditions:\n\n"
    @"The above copyright notice and this permission notice shall be included in all\n"
    @"copies or substantial portions of the Software.\n\n"
    @"THE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR\n"
    @"IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,\n"
    @"FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE\n"
    @"AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER\n"
    @"LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,\n"
    @"OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE\n"
    @"SOFTWARE.\n";

NSString *axs_hg999_packageVersion(void) {
    return @AXS_HG999_STRINGIFY(AXS_HG999_PACKAGE_VERSION);
}

@interface AxsHG999AboutDialogController : UIViewController
@property (nonatomic, assign) BOOL showsLicense;
@end

static UILabel *axs_hg999_aboutLabel(NSString *text, UIFontTextStyle style, UIColor *color) {
    UILabel *label = [[UILabel alloc] init];
    label.text = text;
    label.font = [UIFont preferredFontForTextStyle:style];
    label.adjustsFontForContentSizeCategory = YES;
    label.textColor = color;
    label.numberOfLines = 0;
    return label;
}

static UIStackView *axs_hg999_aboutStack(NSArray<UIView *> *items, CGFloat spacing) {
    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:items];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.spacing = spacing;
    return stack;
}

@implementation AxsHG999AboutDialogController

- (UIButton *)axs_hg999_repositoryButton {
    UIButtonConfiguration *config = [UIButtonConfiguration plainButtonConfiguration];
    config.title = @"前往 GitHub";
    config.subtitle = @"ygxmm/HG999";
    config.titleAlignment = UIButtonConfigurationTitleAlignmentLeading;
    config.image = [UIImage systemImageNamed:@"arrow.up.right"];
    config.imagePlacement = NSDirectionalRectEdgeTrailing;
    config.imagePadding = 8.0;
    config.contentInsets = NSDirectionalEdgeInsetsMake(8.0, 12.0, 8.0, 12.0);
    config.baseForegroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return traits.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithRed:0.04 green:0.87 blue:0.60 alpha:1.0]
            : [UIColor colorWithRed:0.07 green:0.47 blue:0.32 alpha:1.0];
    }];
    UIBackgroundConfiguration *background = config.background;
    background.backgroundColor = UIColor.systemGroupedBackgroundColor;
    background.cornerRadius = 8.0;
    background.strokeWidth = 1.0;
    background.strokeColor = UIColor.separatorColor;
    config.background = background;
    UIButton *button = [UIButton buttonWithConfiguration:config primaryAction:nil];
    button.contentHorizontalAlignment = UIControlContentHorizontalAlignmentFill;
    button.accessibilityLabel = @"前往 GitHub，ygxmm/HG999";
    [button addTarget:self action:@selector(axs_hg999_openRepository)
        forControlEvents:UIControlEventTouchUpInside];
    [[button.heightAnchor constraintGreaterThanOrEqualToConstant:48.0] setActive:YES];
    return button;
}

- (UIStackView *)axs_hg999_dialogBody {
    if (self.showsLicense) {
        NSString *body = [AxsHG999LicenseText substringFromIndex:[@"MIT License\n\n" length]];
        body = [body stringByReplacingOccurrencesOfString:@"\n\n" withString:@"\r"];
        body = [[body stringByReplacingOccurrencesOfString:@"\n" withString:@" "]
            stringByReplacingOccurrencesOfString:@"\r" withString:@"\n\n"];
        return axs_hg999_aboutStack(@[
            axs_hg999_aboutLabel(@"MIT 允许使用、修改和分发，须保留版权声明及许可文本。", UIFontTextStyleFootnote, UIColor.labelColor),
            axs_hg999_aboutLabel(body, UIFontTextStyleFootnote, UIColor.secondaryLabelColor),
        ], 12.0);
    }
    NSString *version = [NSString stringWithFormat:@"版本：%@", axs_hg999_packageVersion()];
    UIStackView *identity = axs_hg999_aboutStack(@[
        axs_hg999_aboutLabel(@"HG999 · 红果短剧插件", UIFontTextStyleHeadline, UIColor.labelColor),
        axs_hg999_aboutLabel(version, UIFontTextStyleSubheadline, UIColor.secondaryLabelColor),
        axs_hg999_aboutLabel(@"维护者：ygxmm", UIFontTextStyleSubheadline, UIColor.secondaryLabelColor),
    ], 4.0);
    UIStackView *credit = axs_hg999_aboutStack(@[
        axs_hg999_aboutLabel(@"开发说明", UIFontTextStyleHeadline, UIColor.labelColor),
        axs_hg999_aboutLabel(@"本插件代码由 AI 编写。", UIFontTextStyleSubheadline, UIColor.secondaryLabelColor),
    ], 4.0);
    return axs_hg999_aboutStack(@[identity, [self axs_hg999_repositoryButton], credit], 12.0);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.24];

    UIVisualEffectView *blur = [[UIVisualEffectView alloc]
        initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
    blur.frame = self.view.bounds;
    blur.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    blur.alpha = 0.32;
    blur.userInteractionEnabled = NO;
    [self.view addSubview:blur];

    UIView *panel = [[UIView alloc] init];
    panel.translatesAutoresizingMaskIntoConstraints = NO;
    panel.layer.cornerRadius = 12.0;
    panel.clipsToBounds = YES;
    panel.accessibilityViewIsModal = YES;
    panel.backgroundColor = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
        return traits.userInterfaceStyle == UIUserInterfaceStyleDark
            ? [UIColor colorWithWhite:38.0 / 255.0 alpha:1.0] : UIColor.whiteColor;
    }];
    [self.view addSubview:panel];

    UILabel *title = axs_hg999_aboutLabel(self.showsLicense ? @"MIT License" : @"关于 HG999",
        UIFontTextStyleTitle3, UIColor.labelColor);
    title.textAlignment = NSTextAlignmentCenter;
    title.accessibilityTraits |= UIAccessibilityTraitHeader;
    UIStackView *header = axs_hg999_aboutStack(@[title], 4.0);
    if (self.showsLicense) {
        UILabel *date = axs_hg999_aboutLabel(AxsHG999LicenseDate,
            UIFontTextStyleSubheadline, UIColor.secondaryLabelColor);
        date.textAlignment = NSTextAlignmentCenter;
        [header addArrangedSubview:date];
    }

    UIScrollView *scroll = [[UIScrollView alloc] init];
    scroll.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    UIStackView *body = [self axs_hg999_dialogBody];
    body.translatesAutoresizingMaskIntoConstraints = NO;
    [scroll addSubview:body];

    UIButton *done = [UIButton buttonWithType:UIButtonTypeSystem];
    [done setTitle:@"确定" forState:UIControlStateNormal];
    [done setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
    done.titleLabel.font = [UIFont preferredFontForTextStyle:UIFontTextStyleHeadline];
    done.titleLabel.adjustsFontForContentSizeCategory = YES;
    [done addTarget:self action:@selector(axs_hg999_close) forControlEvents:UIControlEventTouchUpInside];

    UIView *separator = [[UIView alloc] init];
    separator.backgroundColor = UIColor.separatorColor;
    for (UIView *element in @[header, scroll, separator, done]) {
        element.translatesAutoresizingMaskIntoConstraints = NO;
        [panel addSubview:element];
    }

    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    // 窄屏自动收窄。长协议只滚动正文，标题、日期和关闭按钮留在原位。
    NSLayoutConstraint *width = [panel.widthAnchor constraintEqualToConstant:300.0];
    width.priority = UILayoutPriorityDefaultHigh;
    NSLayoutConstraint *naturalHeight = [scroll.frameLayoutGuide.heightAnchor
        constraintEqualToAnchor:scroll.contentLayoutGuide.heightAnchor];
    naturalHeight.priority = UILayoutPriorityDefaultLow;
    [NSLayoutConstraint activateConstraints:@[
        [panel.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [panel.centerYAnchor constraintEqualToAnchor:safe.centerYAnchor],
        [panel.widthAnchor constraintLessThanOrEqualToAnchor:safe.widthAnchor constant:-40.0],
        [panel.topAnchor constraintGreaterThanOrEqualToAnchor:safe.topAnchor constant:16.0],
        [panel.bottomAnchor constraintLessThanOrEqualToAnchor:safe.bottomAnchor constant:-16.0],
        width,
        [header.topAnchor constraintEqualToAnchor:panel.topAnchor constant:18.0],
        [header.leadingAnchor constraintEqualToAnchor:panel.leadingAnchor constant:20.0],
        [header.trailingAnchor constraintEqualToAnchor:panel.trailingAnchor constant:-20.0],
        [scroll.topAnchor constraintEqualToAnchor:header.bottomAnchor constant:12.0],
        [scroll.leadingAnchor constraintEqualToAnchor:panel.leadingAnchor],
        [scroll.trailingAnchor constraintEqualToAnchor:panel.trailingAnchor],
        [body.topAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.topAnchor],
        [body.bottomAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.bottomAnchor constant:-18.0],
        [body.leadingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.leadingAnchor constant:22.0],
        [body.trailingAnchor constraintEqualToAnchor:scroll.contentLayoutGuide.trailingAnchor constant:-22.0],
        [body.widthAnchor constraintEqualToAnchor:scroll.frameLayoutGuide.widthAnchor constant:-44.0],
        naturalHeight,
        [separator.topAnchor constraintEqualToAnchor:scroll.bottomAnchor],
        [separator.leadingAnchor constraintEqualToAnchor:panel.leadingAnchor],
        [separator.trailingAnchor constraintEqualToAnchor:panel.trailingAnchor],
        [separator.heightAnchor constraintEqualToConstant:0.5],
        [done.topAnchor constraintEqualToAnchor:separator.bottomAnchor],
        [done.bottomAnchor constraintEqualToAnchor:panel.bottomAnchor],
        [done.leadingAnchor constraintEqualToAnchor:panel.leadingAnchor],
        [done.trailingAnchor constraintEqualToAnchor:panel.trailingAnchor],
        [done.heightAnchor constraintGreaterThanOrEqualToConstant:54.0],
    ]];
}

- (void)axs_hg999_openRepository {
    NSURL *url = [NSURL URLWithString:AxsHG999RepositoryURL];
    [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
}

- (void)axs_hg999_close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (BOOL)accessibilityPerformEscape {
    [self axs_hg999_close];
    return YES;
}

@end

void axs_hg999_showAboutDialog(UIViewController *presenter, BOOL showLicense) {
    if (!presenter.viewIfLoaded.window || presenter.presentedViewController) return;
    AxsHG999AboutDialogController *dialog = [[AxsHG999AboutDialogController alloc] init];
    dialog.showsLicense = showLicense;
    dialog.modalPresentationStyle = UIModalPresentationOverFullScreen;
    dialog.modalTransitionStyle = UIModalTransitionStyleCrossDissolve;
    [presenter presentViewController:dialog animated:YES completion:nil];
}
