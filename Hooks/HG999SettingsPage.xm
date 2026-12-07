#import "HG999Private.h"

static const NSInteger HG999DynamicIslandOptionRow = 5;
static const NSInteger HG999WelfarePendantOptionRow = 6;
static const NSInteger HG999SystemStatusBarOptionRow = 7;
static const NSInteger HG999BooleanOptionCount = HG999SystemStatusBarOptionRow + 1;
static const NSInteger HG999AboutSection = 2;
static const NSInteger HG999AboutRow = 0;
static const NSInteger HG999LicenseRow = 1;

@interface HG999SettingsViewController ()
@property (nonatomic, assign) BOOL hg999_savedNavigationBarHidden;
@property (nonatomic, assign) BOOL hg999_capturedNavigationBarState;
@end

@implementation HG999SettingsViewController

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    UINavigationController *navigationController = self.navigationController;
    if (!navigationController) return;

    if (!self.hg999_capturedNavigationBarState) {
        self.hg999_savedNavigationBarHidden = navigationController.navigationBarHidden;
        self.hg999_capturedNavigationBarState = YES;
    }
    [navigationController setNavigationBarHidden:NO animated:animated];
}

- (void)viewWillDisappear:(BOOL)animated {
    UINavigationController *navigationController = self.navigationController;
    BOOL leavingPage = self.isMovingFromParentViewController || self.isBeingDismissed;
    if (leavingPage && self.hg999_capturedNavigationBarState) {
        [navigationController setNavigationBarHidden:self.hg999_savedNavigationBarHidden
                                            animated:animated];
    }
    [super viewWillDisappear:animated];
}

- (void)hg999_backToSettings {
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
    [backButton addTarget:self action:@selector(hg999_backToSettings)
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
    return HG999AboutSection + 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (section == 1) return 3;
    if (section == HG999AboutSection) return HG999LicenseRow + 1;
    return section == 0 ? HG999BooleanOptionCount : 0;
}

- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return section == HG999AboutSection ? UITableViewAutomaticDimension : 0.01;
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return section == HG999AboutSection ? @"关于" : nil;
}

- (void)settingSwitchChanged:(UISwitch *)sender {
    BOOL saved = NO;
    if (sender.tag == 0) {
        saved = hg999_setVideoFullscreenEnabled(sender.isOn);
    } else if (sender.tag == 1) {
        saved = hg999_setTabBarBackgroundTransparent(sender.isOn);
    } else if (sender.tag == 2) {
        saved = hg999_setShortVideoAdFilterEnabled(sender.isOn);
    } else if (sender.tag == 3) {
        saved = hg999_setLiveFilterEnabled(sender.isOn);
    } else if (sender.tag == 4) {
        saved = hg999_setStartupMuteEnabled(sender.isOn);
    } else if (sender.tag == HG999DynamicIslandOptionRow) {
        saved = hg999_setDynamicIslandBlocked(sender.isOn);
    } else if (sender.tag == HG999WelfarePendantOptionRow) {
        saved = hg999_setWelfarePendantBlocked(sender.isOn);
    } else if (sender.tag == HG999SystemStatusBarOptionRow) {
        saved = hg999_setSystemStatusBarHidden(sender.isOn);
    }
    if (!saved) {
        [sender setOn:(sender.tag == HG999SystemStatusBarOptionRow
            ? hg999_isSystemStatusBarHidden() : !sender.isOn) animated:YES];
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section == HG999AboutSection &&
        (indexPath.row == HG999AboutRow || indexPath.row == HG999LicenseRow)) {
        static NSString * const reuseID = @"HG999.aboutEntry";
        UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuseID];
        if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleValue1 reuseIdentifier:reuseID];
        BOOL license = indexPath.row == HG999LicenseRow;
        cell.textLabel.text = license ? @"开源协议" : @"关于插件";
        cell.textLabel.textColor = UIColor.labelColor;
        cell.detailTextLabel.text = license ? @"MIT License" : hg999_packageVersion();
        cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
        cell.imageView.image = [UIImage systemImageNamed:license ? @"doc.text" : @"info.circle"];
        cell.imageView.tintColor = UIColor.labelColor;
        cell.backgroundColor = UIColor.clearColor;
        if (!cell.backgroundView) cell.backgroundView = [[UIView alloc] initWithFrame:CGRectZero];
        cell.backgroundView.backgroundColor = hg999_settingsCardColor();
        cell.backgroundView.layer.cornerRadius = 9.0;
        cell.backgroundView.layer.masksToBounds = YES;
        cell.backgroundView.layer.maskedCorners = license
            ? kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner
            : kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return cell;
    }
    if (indexPath.section == 1 && indexPath.row >= 0 && indexPath.row < 3) {
        static NSString * const entryID = @"HG999.barHiddenEntry";
        UITableViewCell *entry = [tableView dequeueReusableCellWithIdentifier:entryID];
        if (!entry) entry = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                                  reuseIdentifier:entryID];
        entry.textLabel.text = indexPath.row == 0 ? @"底栏隐藏"
            : (indexPath.row == 1 ? @"顶栏隐藏" : @"隐藏首页");
        entry.textLabel.textColor = UIColor.labelColor;
        entry.backgroundColor = UIColor.clearColor;
        entry.contentView.backgroundColor = UIColor.clearColor;
        if (!entry.backgroundView) entry.backgroundView = [[UIView alloc] initWithFrame:CGRectZero];
        entry.backgroundView.backgroundColor = hg999_settingsCardColor();
        entry.backgroundView.layer.cornerRadius = 9.0;
        entry.backgroundView.layer.masksToBounds = YES;
        entry.backgroundView.layer.maskedCorners = indexPath.row == 0
            ? kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner
            : (indexPath.row == 2 ? kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner : 0);
        entry.accessoryView = nil;
        entry.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
        return entry;
    }
    if (indexPath.section != 0 || indexPath.row < 0 || indexPath.row >= HG999BooleanOptionCount) {
        return [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                      reuseIdentifier:nil];
    }

    static NSString * const reuseIdentifier = @"HG999.booleanOption";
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
    cardBackground.backgroundColor = hg999_settingsCardColor();
    cardBackground.layer.cornerRadius = 9.0;
    cardBackground.layer.masksToBounds = YES;
    if (indexPath.row == 0) {
        cardBackground.layer.maskedCorners = kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    } else if (indexPath.row == HG999BooleanOptionCount - 1) {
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
    // 红果原生设置采用从原生 UISwitch 取样得到的橙色强调色。
    toggle.onTintColor = [UIColor colorWithRed:(233.0 / 255.0)
                                         green:(126.0 / 255.0)
                                          blue:(49.0 / 255.0)
                                         alpha:1.0];
    if (indexPath.row == 0) {
        cell.textLabel.text = @"视频全屏播放";
        [toggle setOn:hg999_isVideoFullscreenEnabled() animated:NO];
    } else if (indexPath.row == 1) {
        cell.textLabel.text = @"底栏背景透明";
        [toggle setOn:hg999_isTabBarBackgroundTransparent() animated:NO];
    } else if (indexPath.row == 2) {
        cell.textLabel.text = @"过滤短视频广告";
        [toggle setOn:hg999_isShortVideoAdFilterEnabled() animated:NO];
    } else if (indexPath.row == 3) {
        cell.textLabel.text = @"过滤直播";
        [toggle setOn:hg999_isLiveFilterEnabled() animated:NO];
    } else if (indexPath.row == HG999DynamicIslandOptionRow) {
        cell.textLabel.text = @"屏蔽上灵动岛";
        [toggle setOn:hg999_isDynamicIslandBlocked() animated:NO];
    } else if (indexPath.row == HG999WelfarePendantOptionRow) {
        cell.textLabel.text = @"屏蔽福利挂件";
        [toggle setOn:hg999_isWelfarePendantBlocked() animated:NO];
    } else if (indexPath.row == 4) {
        cell.textLabel.text = @"启动静音";
        [toggle setOn:hg999_isStartupMuteEnabled() animated:NO];
    } else {
        cell.textLabel.text = @"隐藏系统状态栏";
        [toggle setOn:hg999_isSystemStatusBarHidden() animated:NO];
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.navigationController.topViewController != self) return;
    if (indexPath.section == HG999AboutSection &&
        (indexPath.row == HG999AboutRow || indexPath.row == HG999LicenseRow)) {
        hg999_showAboutDialog(self, indexPath.row == HG999LicenseRow);
        return;
    }
    if (indexPath.section != 1 || indexPath.row < 0 || indexPath.row >= 3) return;
    HG999SettingsViewController *page;
    if (indexPath.row == 0) {
        page = [[HG999TabBarSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    } else if (indexPath.row == 1) {
        page = [[HG999TopBarSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    } else {
        page = [[HG999HomeSettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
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
