#import "AxsHG999Private.h"

static const NSInteger AxsHG999DynamicIslandOptionRow = 5;
static const NSInteger AxsHG999WelfarePendantOptionRow = 6;
static const NSInteger AxsHG999SystemStatusBarOptionRow = 7;
static const NSInteger AxsHG999BooleanOptionCount = AxsHG999SystemStatusBarOptionRow + 1;
static const NSInteger AxsHG999AboutSection = 2;
static const NSInteger AxsHG999AboutRow = 0;
static const NSInteger AxsHG999LicenseRow = 1;

@interface AxsHG999SettingsViewController ()
@property (nonatomic, assign) BOOL axs_hg999_savedNavigationBarHidden;
@property (nonatomic, assign) BOOL axs_hg999_capturedNavigationBarState;
@end

@implementation AxsHG999SettingsViewController

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    UINavigationController *navigationController = self.navigationController;
    if (!navigationController) return;

    if (!self.axs_hg999_capturedNavigationBarState) {
        self.axs_hg999_savedNavigationBarHidden = navigationController.navigationBarHidden;
        self.axs_hg999_capturedNavigationBarState = YES;
    }
    [navigationController setNavigationBarHidden:NO animated:animated];
}

- (void)viewWillDisappear:(BOOL)animated {
    UINavigationController *navigationController = self.navigationController;
    BOOL leavingPage = self.isMovingFromParentViewController || self.isBeingDismissed;
    if (leavingPage && self.axs_hg999_capturedNavigationBarState) {
        [navigationController setNavigationBarHidden:self.axs_hg999_savedNavigationBarHidden
                                            animated:animated];
    }
    [super viewWillDisappear:animated];
}

- (void)axs_hg999_backToSettings {
    UINavigationController *navigationController = self.navigationController;
    if (navigationController.topViewController == self) {
        [navigationController popViewControllerAnimated:YES];
    }
}

- (void)viewDidLoad {
    [super viewDidLoad];
    [self.navigationItem setTitle:@"HG999"];
    self.navigationItem.hidesBackButton = YES;
    UIButton *backButton = [UIButton buttonWithType:UIButtonTypeSystem];
    backButton.frame = CGRectMake(0.0, 0.0, 44.0, 44.0);
    backButton.accessibilityLabel = @"返回";
    [backButton setImage:[UIImage systemImageNamed:@"chevron.left"]
                forState:UIControlStateNormal];
    backButton.tintColor = UIColor.labelColor;
    [backButton addTarget:self action:@selector(axs_hg999_backToSettings)
         forControlEvents:UIControlEventTouchUpInside];
    self.navigationItem.leftBarButtonItem =
        [[UIBarButtonItem alloc] initWithCustomView:backButton];

    self.tableView.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.rowHeight = 48.0;
    self.tableView.sectionHeaderHeight = 0.01;
    self.tableView.sectionFooterHeight = 0.01;
    if (@available(iOS 15.0, *)) {
        self.tableView.sectionHeaderTopPadding = 0.0;
    }
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return AxsHG999AboutSection + 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 1) return 3;
    if (section == AxsHG999AboutSection) return AxsHG999LicenseRow + 1;
    return section == 0 ? AxsHG999BooleanOptionCount : 0;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return section == AxsHG999AboutSection ? UITableViewAutomaticDimension : 0.01;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == AxsHG999AboutSection ? @"关于" : nil;
}

- (void)settingSwitchChanged:(UISwitch *)sender {
    BOOL saved = NO;
    if (sender.tag == 0) {
        saved = axs_hg999_setVideoFullscreenEnabled(sender.isOn);
    } else if (sender.tag == 1) {
        saved = axs_hg999_setTabBarBackgroundTransparent(sender.isOn);
    } else if (sender.tag == 2) {
        saved = axs_hg999_setShortVideoAdFilterEnabled(sender.isOn);
    } else if (sender.tag == 3) {
        saved = axs_hg999_setLiveFilterEnabled(sender.isOn);
    } else if (sender.tag == 4) {
        saved = axs_hg999_setStartupMuteEnabled(sender.isOn);
    } else if (sender.tag == AxsHG999DynamicIslandOptionRow) {
        saved = axs_hg999_setDynamicIslandBlocked(sender.isOn);
    } else if (sender.tag == AxsHG999WelfarePendantOptionRow) {
        saved = axs_hg999_setWelfarePendantBlocked(sender.isOn);
    } else if (sender.tag == AxsHG999SystemStatusBarOptionRow) {
        saved = axs_hg999_setSystemStatusBarHidden(sender.isOn);
    }
    if (!saved) {
        [sender setOn:(sender.tag == AxsHG999SystemStatusBarOptionRow
            ? axs_hg999_isSystemStatusBarHidden() : !sender.isOn) animated:YES];
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == AxsHG999AboutSection &&
        (indexPath.row == AxsHG999AboutRow || indexPath.row == AxsHG999LicenseRow)) {
        static NSString * const reuseID = @"AxsHG999.aboutEntry";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuseID];
        if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:reuseID];
        BOOL license = indexPath.row == AxsHG999LicenseRow;
        cell.textLabel.text = license ? @"开源协议" : @"关于插件";
        cell.textLabel.textColor = UIColor.labelColor;
        cell.detailTextLabel.text = license ? @"MIT License" : axs_hg999_packageVersion();
        cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        cell.imageView.image = [UIImage systemImageNamed:license ? @"doc.text" : @"info.circle"];
        cell.imageView.tintColor = UIColor.labelColor;
        cell.backgroundColor = UIColor.clearColor;
        if (!cell.backgroundView) cell.backgroundView = [[UIView alloc] initWithFrame:CGRectZero];
        cell.backgroundView.backgroundColor = axs_hg999_settingsCardColor();
        cell.backgroundView.layer.cornerRadius = 9.0;
        cell.backgroundView.layer.masksToBounds = YES;
        cell.backgroundView.layer.maskedCorners = license
            ? kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner
            : kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    if (indexPath.section == 1 && indexPath.row >= 0 && indexPath.row < 3) {
        static NSString * const entryID = @"AxsHG999.barHiddenEntry";
        UITableViewCell *entry = [tableView dequeueReusableCellWithIdentifier:entryID];
        if (!entry) entry = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                                  reuseIdentifier:entryID];
        entry.textLabel.text = indexPath.row == 0 ? @"底栏隐藏"
            : (indexPath.row == 1 ? @"顶栏隐藏" : @"隐藏首页");
        entry.textLabel.textColor = UIColor.labelColor;
        entry.backgroundColor = UIColor.clearColor;
        entry.contentView.backgroundColor = UIColor.clearColor;
        if (!entry.backgroundView) entry.backgroundView = [[UIView alloc] initWithFrame:CGRectZero];
        entry.backgroundView.backgroundColor = axs_hg999_settingsCardColor();
        entry.backgroundView.layer.cornerRadius = 9.0;
        entry.backgroundView.layer.masksToBounds = YES;
        entry.backgroundView.layer.maskedCorners = indexPath.row == 0
            ? kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner
            : (indexPath.row == 2 ? kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner : 0);
        entry.accessoryView = nil;
        entry.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return entry;
    }
    if (indexPath.section != 0 || indexPath.row < 0 || indexPath.row >= AxsHG999BooleanOptionCount) {
        return [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                      reuseIdentifier:nil];
    }

    static NSString * const reuseIdentifier = @"AxsHG999.booleanOption";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuseIdentifier];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                     reuseIdentifier:reuseIdentifier];
        cell.selectionStyle = UITableViewCellSelectionStyleNone;
    }
    // 使用实际的 backgroundView 填色；只给首尾行的外侧设置圆角，保留整组卡片。
    cell.backgroundColor = UIColor.clearColor;
    cell.contentView.backgroundColor = UIColor.clearColor;
    UIView *cardBackground = cell.backgroundView;
    if (!cardBackground) {
        cardBackground = [[UIView alloc] initWithFrame:CGRectZero];
        cell.backgroundView = cardBackground;
    }
    cardBackground.backgroundColor = axs_hg999_settingsCardColor();
    cardBackground.layer.cornerRadius = 9.0;
    cardBackground.layer.masksToBounds = YES;
    if (indexPath.row == 0) {
        cardBackground.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    } else if (indexPath.row == AxsHG999BooleanOptionCount - 1) {
        cardBackground.layer.maskedCorners = kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner;
    } else {
        cardBackground.layer.maskedCorners = 0;
    }
    cell.textLabel.textColor = UIColor.labelColor;

    UISwitch *toggle = [cell.accessoryView isKindOfClass:UISwitch.class]
        ? (UISwitch *)cell.accessoryView : nil;
    if (!toggle) {
        toggle = [[UISwitch alloc] initWithFrame:CGRectZero];
        [toggle addTarget:self action:@selector(settingSwitchChanged:)
         forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    }

    toggle.tag = indexPath.row;
    // Redfruit's native settings uses the orange accent sampled from the native UISwitch.
    toggle.onTintColor = [UIColor colorWithRed:(233.0 / 255.0)
                                         green:(126.0 / 255.0)
                                          blue:(49.0 / 255.0)
                                         alpha:1.0];
    if (indexPath.row == 0) {
        cell.textLabel.text = @"视频全屏播放";
        [toggle setOn:axs_hg999_isVideoFullscreenEnabled() animated:NO];
    } else if (indexPath.row == 1) {
        cell.textLabel.text = @"底栏背景透明";
        [toggle setOn:axs_hg999_isTabBarBackgroundTransparent() animated:NO];
    } else if (indexPath.row == 2) {
        cell.textLabel.text = @"过滤短视频广告";
        [toggle setOn:axs_hg999_isShortVideoAdFilterEnabled() animated:NO];
    } else if (indexPath.row == 3) {
        cell.textLabel.text = @"过滤直播";
        [toggle setOn:axs_hg999_isLiveFilterEnabled() animated:NO];
    } else if (indexPath.row == AxsHG999DynamicIslandOptionRow) {
        cell.textLabel.text = @"屏蔽上灵动岛";
        [toggle setOn:axs_hg999_isDynamicIslandBlocked() animated:NO];
    } else if (indexPath.row == AxsHG999WelfarePendantOptionRow) {
        cell.textLabel.text = @"屏蔽福利挂件";
        [toggle setOn:axs_hg999_isWelfarePendantBlocked() animated:NO];
    } else if (indexPath.row == 4) {
        cell.textLabel.text = @"启动静音";
        [toggle setOn:axs_hg999_isStartupMuteEnabled() animated:NO];
    } else {
        cell.textLabel.text = @"隐藏系统状态栏";
        [toggle setOn:axs_hg999_isSystemStatusBarHidden() animated:NO];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.navigationController.topViewController != self) return;
    if (indexPath.section == AxsHG999AboutSection &&
        (indexPath.row == AxsHG999AboutRow || indexPath.row == AxsHG999LicenseRow)) {
        axs_hg999_showAboutDialog(self, indexPath.row == AxsHG999LicenseRow);
        return;
    }
    if (indexPath.section != 1 || indexPath.row < 0 || indexPath.row >= 3) return;
    AxsHG999SettingsViewController *page;
    if (indexPath.row == 0) {
        page = [[AxsHG999TabBarSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    } else if (indexPath.row == 1) {
        page = [[AxsHG999TopBarSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    } else {
        page = [[AxsHG999HomeSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    }
    [self.navigationController pushViewController:page animated:YES];
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    return section == 0 ? UITableViewAutomaticDimension : 0.01;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section == 0
        ? @"启动静音仅在开启后下次冷启动生效。当前运行不变。\n屏蔽上灵动岛也会隐藏红果的锁屏和控制中心播放卡片。"
        : nil;
}

@end
