#import "HG999Private.h"

static const NSInteger HG999HomeAuthorDeclarationOptionRow = 0;
static const NSInteger HG999HomeRankBannerOptionRow = 1;
static const NSInteger HG999HomeSeriesBannerOptionRow = 2;
static const NSInteger HG999HomeCircleEntryOptionRow = 3;
static const NSInteger HG999HomeOptionCount = HG999HomeCircleEntryOptionRow + 1;

@implementation HG999HomeSettingsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = @"隐藏首页";
    self.tableView.sectionFooterHeight = UITableViewAutomaticDimension;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // 继承 HG999 的导航、行高与动态外观；重新进入时回读独立配置。
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? HG999HomeOptionCount : 0;
}

- (void)hg999_homeSettingSwitchChanged:(UISwitch *)sender {
    BOOL saved = NO;
    if (sender.tag == HG999HomeAuthorDeclarationOptionRow) {
        saved = hg999_setHideHomeAuthorDeclarationEnabled(sender.isOn);
    } else if (sender.tag == HG999HomeRankBannerOptionRow) {
        saved = hg999_setHideHomeRankBannerEnabled(sender.isOn);
    } else if (sender.tag == HG999HomeSeriesBannerOptionRow) {
        saved = hg999_setHideHomeSeriesBannerEnabled(sender.isOn);
    } else if (sender.tag == HG999HomeCircleEntryOptionRow) {
        saved = hg999_setHideHomeCircleEntryEnabled(sender.isOn);
    } else {
        [self.tableView reloadData];
        return;
    }
    if (!saved) {
        // 用实际保存值回滚，不用含主开关的有效值覆盖用户的独立配置。
        BOOL enabled = NO;
        if (sender.tag == HG999HomeAuthorDeclarationOptionRow) {
            enabled = hg999_isHideHomeAuthorDeclarationEnabled();
        } else if (sender.tag == HG999HomeRankBannerOptionRow) {
            enabled = hg999_isHideHomeRankBannerEnabled();
        } else if (sender.tag == HG999HomeSeriesBannerOptionRow) {
            enabled = hg999_isHideHomeSeriesBannerEnabled();
        } else {
            enabled = hg999_isHideHomeCircleEntryEnabled();
        }
        [sender setOn:enabled animated:YES];
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section != 0 || indexPath.row < 0 || indexPath.row >= HG999HomeOptionCount) {
        return [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                      reuseIdentifier:nil];
    }
    static NSString * const reuseID = @"HG999.homeHiddenOption";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuseID];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                           reuseIdentifier:reuseID];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.backgroundColor = UIColor.clearColor;
    cell.contentView.backgroundColor = UIColor.clearColor;
    if (!cell.backgroundView) cell.backgroundView = [[UIView alloc] initWithFrame:CGRectZero];
    UIView *card = cell.backgroundView;
    card.backgroundColor = hg999_settingsCardColor();
    card.layer.cornerRadius = 9.0;
    card.layer.masksToBounds = YES;
    card.layer.maskedCorners = indexPath.row == HG999HomeAuthorDeclarationOptionRow
        ? kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner
        : (indexPath.row == HG999HomeOptionCount - 1
            ? kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner : 0);
    cell.textLabel.textColor = UIColor.labelColor;
    if (indexPath.row == HG999HomeAuthorDeclarationOptionRow) {
        cell.textLabel.text = @"隐藏作者声明";
    } else if (indexPath.row == HG999HomeRankBannerOptionRow) {
        cell.textLabel.text = @"隐藏榜单横条";
    } else if (indexPath.row == HG999HomeSeriesBannerOptionRow) {
        cell.textLabel.text = @"隐藏系列剧横条";
    } else {
        cell.textLabel.text = @"隐藏红果圈入口";
    }

    UISwitch *toggle = [cell.accessoryView isKindOfClass:UISwitch.class]
        ? (UISwitch *)cell.accessoryView : nil;
    if (!toggle) {
        toggle = [[UISwitch alloc] initWithFrame:CGRectZero];
        [toggle addTarget:self action:@selector(hg999_homeSettingSwitchChanged:)
        forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    }
    toggle.tag = indexPath.row;
    toggle.accessibilityLabel = cell.textLabel.text;
    toggle.onTintColor = [UIColor colorWithRed:(233.0 / 255.0) green:(126.0 / 255.0)
                                        blue:(49.0 / 255.0) alpha:1.0];
    BOOL enabled = NO;
    if (indexPath.row == HG999HomeAuthorDeclarationOptionRow) {
        enabled = hg999_isHideHomeAuthorDeclarationEnabled();
    } else if (indexPath.row == HG999HomeRankBannerOptionRow) {
        enabled = hg999_isHideHomeRankBannerEnabled();
    } else if (indexPath.row == HG999HomeSeriesBannerOptionRow) {
        enabled = hg999_isHideHomeSeriesBannerEnabled();
    } else {
        enabled = hg999_isHideHomeCircleEntryEnabled();
    }
    [toggle setOn:enabled animated:NO];
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    return section == 0 ? UITableViewAutomaticDimension : 0.01;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section == 0 ? @"四个开关独立保存，默认关闭。开启作者声明项会隐藏当前选中首页列表中所有视频卡片的 AI 声明，不限当前播放作品或提示文案；榜单横条、系列剧横条及红果圈入口各自独立。关闭后按原生状态恢复；插件主开关关闭时均不生效。" : nil;
}

@end
