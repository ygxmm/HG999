#import "HG999Private.h"

@interface HG999TabItemSwitch : UISwitch
@property (nonatomic, strong) NSNumber *hg999_itemType;
@end
@implementation HG999TabItemSwitch
@end

@interface HG999TabBarSettingsViewController ()
@property (nonatomic, copy) NSArray<NSDictionary *> *hg999_options;
- (NSString *)hg999_barSettingsTitle;
- (NSArray<NSDictionary *> *)hg999_barOptions;
- (BOOL)hg999_barItemHidden:(NSInteger)type;
- (BOOL)hg999_canChangeBarItem:(NSInteger)type;
- (BOOL)hg999_writeBarItem:(NSInteger)type hidden:(BOOL)hidden;
@end

@implementation HG999TabBarSettingsViewController

- (NSString *)hg999_barSettingsTitle { return @"底栏隐藏"; }
- (NSArray<NSDictionary *> *)hg999_barOptions { return hg999_tabBarItemOptions(); }
- (BOOL)hg999_barItemHidden:(NSInteger)type { return hg999_isTabBarItemHidden(type); }
- (BOOL)hg999_canChangeBarItem:(NSInteger)type { return YES; }
- (BOOL)hg999_writeBarItem:(NSInteger)type hidden:(BOOL)hidden {
    return hg999_setTabBarItemHidden(type, hidden);
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.navigationItem.title = [self hg999_barSettingsTitle];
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
    self.hg999_options = [self hg999_barOptions];
    [self.tableView reloadData];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return 1; }

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return section == 0 ? self.hg999_options.count : 0;
}

- (void)hg999_hiddenItemChanged:(HG999TabItemSwitch *)sender {
    NSNumber *type = sender.hg999_itemType;
    // 列表顺序或标题在原生重建后可能变化，只用同一个真实 type 继续设置。
    BOOL currentTypeExists = NO;
    NSArray<NSDictionary *> *options = [self hg999_barOptions];
    for (NSDictionary *option in options) {
        if ([option[@"type"] isEqual:type]) { currentTypeExists = YES; break; }
    }
    if (!type || !currentTypeExists ||
        ![self hg999_writeBarItem:type.integerValue hidden:sender.isOn]) {
        [sender setOn:type ? [self hg999_barItemHidden:type.integerValue] : NO
              animated:YES];
        if (!currentTypeExists) {
            self.hg999_options = options;
            [self.tableView reloadData];
        }
    }
    for (UITableViewCell *cell in self.tableView.visibleCells) {
        if (![cell.accessoryView isKindOfClass:HG999TabItemSwitch.class]) continue;
        HG999TabItemSwitch *toggle = (HG999TabItemSwitch *)cell.accessoryView;
        toggle.enabled = [self hg999_canChangeBarItem:toggle.hg999_itemType.integerValue];
    }
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (indexPath.section != 0 || indexPath.row < 0 ||
        (NSUInteger)indexPath.row >= self.hg999_options.count)
        return [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                      reuseIdentifier:nil];
    static NSString * const reuseID = @"HG999.tabItemHidden";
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
    CACornerMask corners = 0;
    if (indexPath.row == 0) corners |= kCALayerMinXMinYCorner | kCALayerMaxXMinYCorner;
    if ((NSUInteger)indexPath.row + 1 == self.hg999_options.count)
        corners |= kCALayerMinXMaxYCorner | kCALayerMaxXMaxYCorner;
    card.layer.maskedCorners = corners;
    NSDictionary *option = self.hg999_options[indexPath.row];
    NSNumber *type = option[@"type"];
    cell.textLabel.text = [@"隐藏" stringByAppendingString:option[@"title"]];
    cell.textLabel.textColor = UIColor.labelColor;
    HG999TabItemSwitch *toggle = [cell.accessoryView isKindOfClass:HG999TabItemSwitch.class]
        ? (HG999TabItemSwitch *)cell.accessoryView : nil;
    if (!toggle) {
        toggle = [[HG999TabItemSwitch alloc] initWithFrame:CGRectZero];
        [toggle addTarget:self action:@selector(hg999_hiddenItemChanged:)
        forControlEvents:UIControlEventValueChanged];
        cell.accessoryView = toggle;
    }
    toggle.hg999_itemType = type;
    toggle.accessibilityLabel = cell.textLabel.text;
    toggle.onTintColor = [UIColor colorWithRed:(233.0 / 255.0) green:(126.0 / 255.0)
                                        blue:(49.0 / 255.0) alpha:1.0];
    [toggle setOn:[self hg999_barItemHidden:type.integerValue] animated:NO];
    toggle.enabled = [self hg999_canChangeBarItem:type.integerValue];
    return cell;
}

- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    return section == 0 ? UITableViewAutomaticDimension : 0.01;
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section == 0
        ? @"开关在对应栏目出现时生效。隐藏后，其余栏目自动均分。全部隐藏后可在此页恢复。"
        : nil;
}

@end

@implementation HG999TopBarSettingsViewController

- (NSString *)hg999_barSettingsTitle { return @"顶栏隐藏"; }
- (NSArray<NSDictionary *> *)hg999_barOptions { return hg999_topBarItemOptions(); }
- (BOOL)hg999_barItemHidden:(NSInteger)type { return hg999_isTopBarItemHidden(type); }
- (BOOL)hg999_canChangeBarItem:(NSInteger)type { return hg999_canChangeTopBarItem(type); }
- (BOOL)hg999_writeBarItem:(NSInteger)type hidden:(BOOL)hidden {
    return hg999_setTopBarItemHidden(type, hidden);
}
- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return section == 0
        ? @"未出现的栏目可提前设置，原生加载后生效。隐藏后其余栏目整组居中；当前至少保留一个栏目。"
        : nil;
}

@end
