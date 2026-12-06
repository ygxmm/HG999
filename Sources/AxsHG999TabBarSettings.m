#import "AxsHG999Private.h"

@interface AxsHG999TabItemSwitch : UISwitch
@property (nonatomic, strong) NSNumber *axs_hg999_itemType;
@end
@implementation AxsHG999TabItemSwitch
@end

@interface AxsHG999TabBarSettingsViewController ()
@property (nonatomic, copy) NSArray<NSDictionary *> *axs_hg999_options;
- (NSString *)axs_hg999_barSettingsTitle;
- (NSArray<NSDictionary *> *)axs_hg999_barOptions;
- (BOOL)axs_hg999_barItemHidden:(NSInteger)type;
- (BOOL)axs_hg999_canChangeBarItem:(NSInteger)type;
- (BOOL)axs_hg999_writeBarItem:(NSInteger)type hidden:(BOOL)hidden;
@end

@implementation AxsHG999TabBarSettingsViewController

- (NSString *)axs_hg999_barSettingsTitle { return @"底栏隐藏"; }
- (NSArray<NSDictionary *> *)axs_hg999_barOptions { return axs_hg999_tabBarItemOptions(); }
- (BOOL)axs_hg999_barItemHidden:(NSInteger)type { return axs_hg999_isTabBarItemHidden(type); }
- (BOOL)axs_hg999_canChangeBarItem:(NSInteger)type { return YES; }
- (BOOL)axs_hg999_writeBarItem:(NSInteger)type hidden:(BOOL)hidden {
    return axs_hg999_setTabBarItemHidden(type, hidden);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = [self axs_hg999_barSettingsTitle];
    self.tableView.backgroundColor = UIColor.systemGroupedBackgroundColor;
    self.tableView.separatorStyle = UITableViewCellSeparatorStyleNone;
    self.tableView.rowHeight = 48.0;
    self.tableView.sectionHeaderHeight = 0.01;
    self.tableView.sectionFooterHeight = UITableViewAutomaticDimension;
    if (@available(iOS 15.0, *)) self.tableView.sectionHeaderTopPadding = 0.0;
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // 导航显示和返回直接继承 HG999 设置页，不另写一套恢复逻辑。
    self.axs_hg999_options = [self axs_hg999_barOptions];
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? self.axs_hg999_options.count : 0;
}

- (void)axs_hg999_hiddenItemChanged:(AxsHG999TabItemSwitch *)sender {
    NSNumber *type = sender.axs_hg999_itemType;
    // 列表顺序或标题在原生重建后可能变化，只用同一个真实 type 继续设置。
    BOOL currentTypeExists = NO;
    NSArray<NSDictionary *> *options = [self axs_hg999_barOptions];
    for (NSDictionary *option in options) {
        if ([option[@"type"] isEqual:type]) { currentTypeExists = YES; break; }
    }
    if (!type || !currentTypeExists ||
        ![self axs_hg999_writeBarItem:type.integerValue hidden:sender.isOn]) {
        [sender setOn:type ? [self axs_hg999_barItemHidden:type.integerValue] : NO
              animated:YES];
        if (!currentTypeExists) {
            self.axs_hg999_options = options;
            [self.tableView reloadData];
        }
    }
    for (UITableViewCell *cell in self.tableView.visibleCells) {
        if (![cell.accessoryView isKindOfClass:AxsHG999TabItemSwitch.class]) continue;
        AxsHG999TabItemSwitch *toggle = (AxsHG999TabItemSwitch *)cell.accessoryView;
        toggle.enabled = [self axs_hg999_canChangeBarItem:toggle.axs_hg999_itemType.integerValue];
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section != 0 || indexPath.row < 0 ||
        (NSUInteger)indexPath.row >= self.axs_hg999_options.count)
        return [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                      reuseIdentifier:nil];
    static NSString * const reuseID = @"AxsHG999.tabItemHidden";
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
    CACornerMask corners = 0;
    if (indexPath.row == 0) corners |= kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    if ((NSUInteger)indexPath.row + 1 == self.axs_hg999_options.count)
        corners |= kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner;
    card.layer.maskedCorners = corners;
    NSDictionary *option = self.axs_hg999_options[indexPath.row];
    NSNumber *type = option[@"type"];
    NSString *title = [@"隐藏" stringByAppendingString:option[@"title"]];
    cell.textLabel.text = [option[@"preset"] boolValue] ? [title stringByAppendingString:@"（预设）"] : title;
    cell.textLabel.textColor = UIColor.labelColor;
    AxsHG999TabItemSwitch *toggle = [cell.accessoryView isKindOfClass:AxsHG999TabItemSwitch.class]
        ? (AxsHG999TabItemSwitch *)cell.accessoryView : nil;
    if (!toggle) {
        toggle = [[AxsHG999TabItemSwitch alloc] initWithFrame:CGRectZero];
        [toggle addTarget:self action:@selector(axs_hg999_hiddenItemChanged:)
        forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    }
    toggle.axs_hg999_itemType = type;
    toggle.accessibilityLabel = cell.textLabel.text;
    toggle.onTintColor = [UIColor colorWithRed:(233.0 / 255.0) green:(126.0 / 255.0)
                                        blue:(49.0 / 255.0) alpha:1.0];
    [toggle setOn:[self axs_hg999_barItemHidden:type.integerValue] animated:NO];
    toggle.enabled = [self axs_hg999_canChangeBarItem:type.integerValue];
    return cell;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    return section == 0 ? UITableViewAutomaticDimension : 0.01;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section == 0
        ? @"预设在红果显示该入口时生效。已显示的栏目会随开关隐藏或恢复，其余栏目自动均分。全部隐藏后可在此页重新打开。"
        : nil;
}

@end

@implementation AxsHG999TopBarSettingsViewController

- (NSString *)axs_hg999_barSettingsTitle { return @"顶栏隐藏"; }
- (NSArray<NSDictionary *> *)axs_hg999_barOptions { return axs_hg999_topBarItemOptions(); }
- (BOOL)axs_hg999_barItemHidden:(NSInteger)type { return axs_hg999_isTopBarItemHidden(type); }
- (BOOL)axs_hg999_canChangeBarItem:(NSInteger)type { return axs_hg999_canChangeTopBarItem(type); }
- (BOOL)axs_hg999_writeBarItem:(NSInteger)type hidden:(BOOL)hidden {
    return axs_hg999_setTopBarItemHidden(type, hidden);
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section { return nil; }

@end
