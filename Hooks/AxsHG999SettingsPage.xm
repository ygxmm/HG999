#import "AxsHG999Private.h"

@implementation AxsHG999SettingsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    [self.navigationItem setTitle:@"HG999"];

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
    return 1;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? 5 : 0;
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
    }
    if (!saved) {
        [sender setOn:!sender.isOn animated:YES];
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section != 0 || indexPath.row < 0 || indexPath.row > 4) {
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
    } else {
        cell.textLabel.text = @"启动静音";
        [toggle setOn:axs_hg999_isStartupMuteEnabled() animated:NO];
    }
    return cell;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    return section == 0 ? 36.0 : 0.01;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section == 0 ? @"启动静音仅在开启后下次冷启动生效；当前运行不变。" : nil;
}

@end
