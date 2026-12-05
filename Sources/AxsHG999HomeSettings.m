#import "AxsHG999Private.h"

static const NSInteger AxsHG999HomeAuthorDeclarationOptionRow = 0;
static const NSInteger AxsHG999HomeRankBannerOptionRow = 1;
static const NSInteger AxsHG999HomeSeriesBannerOptionRow = 2;
static const NSInteger AxsHG999HomeOptionCount = AxsHG999HomeSeriesBannerOptionRow + 1;

@implementation AxsHG999HomeSettingsViewController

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
    return section == 0 ? AxsHG999HomeOptionCount : 0;
}

- (void)axs_hg999_homeSettingSwitchChanged:(UISwitch *)sender {
    BOOL saved = NO;
    if (sender.tag == AxsHG999HomeAuthorDeclarationOptionRow) {
        saved = axs_hg999_setHideHomeAuthorDeclarationEnabled(sender.isOn);
    } else if (sender.tag == AxsHG999HomeRankBannerOptionRow) {
        saved = axs_hg999_setHideHomeRankBannerEnabled(sender.isOn);
    } else if (sender.tag == AxsHG999HomeSeriesBannerOptionRow) {
        saved = axs_hg999_setHideHomeSeriesBannerEnabled(sender.isOn);
    } else {
        [self.tableView reloadData];
        return;
    }
    if (!saved) {
        // 用实际保存值回滚，不用含主开关的有效值覆盖用户的独立配置。
        BOOL enabled = NO;
        if (sender.tag == AxsHG999HomeAuthorDeclarationOptionRow) {
            enabled = axs_hg999_isHideHomeAuthorDeclarationEnabled();
        } else if (sender.tag == AxsHG999HomeRankBannerOptionRow) {
            enabled = axs_hg999_isHideHomeRankBannerEnabled();
        } else {
            enabled = axs_hg999_isHideHomeSeriesBannerEnabled();
        }
        [sender setOn:enabled animated:YES];
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section != 0 || indexPath.row < 0 || indexPath.row >= AxsHG999HomeOptionCount) {
        return [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                      reuseIdentifier:nil];
    }
    static NSString * const reuseID = @"AxsHG999.homeHiddenOption";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuseID];
    if (!cell) cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                           reuseIdentifier:reuseID];
    cell.selectionStyle = UITableViewCellSelectionStyleNone;
    cell.backgroundColor = UIColor.clearColor;
    cell.contentView.backgroundColor = UIColor.clearColor;
    if (!cell.backgroundView) cell.backgroundView = [[UIView alloc] initWithFrame:CGRectZero];
    UIView *card = cell.backgroundView;
    card.backgroundColor = axs_hg999_settingsCardColor();
    card.layer.cornerRadius = 9.0;
    card.layer.masksToBounds = YES;
    card.layer.maskedCorners = indexPath.row == AxsHG999HomeAuthorDeclarationOptionRow
        ? kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner
        : (indexPath.row == AxsHG999HomeOptionCount - 1
            ? kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner : 0);
    cell.textLabel.textColor = UIColor.labelColor;
    if (indexPath.row == AxsHG999HomeAuthorDeclarationOptionRow) {
        cell.textLabel.text = @"隐藏作者声明";
    } else if (indexPath.row == AxsHG999HomeRankBannerOptionRow) {
        cell.textLabel.text = @"隐藏榜单横条";
    } else {
        cell.textLabel.text = @"隐藏系列剧横条";
    }

    UISwitch *toggle = [cell.accessoryView isKindOfClass:UISwitch.class]
        ? (UISwitch *)cell.accessoryView : nil;
    if (!toggle) {
        toggle = [[UISwitch alloc] initWithFrame:CGRectZero];
        [toggle addTarget:self action:@selector(axs_hg999_homeSettingSwitchChanged:)
        forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    }
    toggle.tag = indexPath.row;
    toggle.accessibilityLabel = cell.textLabel.text;
    toggle.onTintColor = [UIColor colorWithRed:(233.0 / 255.0) green:(126.0 / 255.0)
                                        blue:(49.0 / 255.0) alpha:1.0];
    BOOL enabled = NO;
    if (indexPath.row == AxsHG999HomeAuthorDeclarationOptionRow) {
        enabled = axs_hg999_isHideHomeAuthorDeclarationEnabled();
    } else if (indexPath.row == AxsHG999HomeRankBannerOptionRow) {
        enabled = axs_hg999_isHideHomeRankBannerEnabled();
    } else {
        enabled = axs_hg999_isHideHomeSeriesBannerEnabled();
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
    return section == 0 ? @"三个开关独立保存，默认关闭。打开即隐藏对应首页元素，关闭即恢复；插件主开关关闭时均不生效。AI 声明仍归「隐藏作者声明」项：SSShortVideoAiUsageView 专用 gate 按 view 而非文案处理，不同 AI 提示文字沿用该项；各变体的实际映射尚未动态验证。" : nil;
}

@end
