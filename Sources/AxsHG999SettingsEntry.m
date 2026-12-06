#import "AxsHG999Private.h"

// 根设置列表每个分区使用一个连续的原生分组。保留原有分区映射，仅将这个自定义卡片背景上移，使其与单元格底部之间留出间距，从而与下一原生行形成可见的 8pt 间隙。
@interface AxsHG999SettingsEntryCardBackgroundView : UIView
@property (nonatomic, strong) UIView *cardView;
@end

@implementation AxsHG999SettingsEntryCardBackgroundView

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (!self) return nil;
    self.backgroundColor = UIColor.clearColor;
    _cardView = [[UIView alloc] initWithFrame:CGRectZero];
    _cardView.backgroundColor = axs_hg999_settingsCardColor();
    _cardView.layer.cornerRadius = 9.0;
    _cardView.layer.masksToBounds = YES;
    [self addSubview:_cardView];
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    const CGFloat bottomGap = 8.0;
    self.cardView.frame = CGRectMake(CGRectGetMinX(self.bounds), CGRectGetMinY(self.bounds),
                                     CGRectGetWidth(self.bounds),
                                     MAX(0.0, CGRectGetHeight(self.bounds) - bottomGap));
}

@end

// 设置行模块：创建原生入口单元格，并将点击操作路由到 HG999 页面。
UITableViewCell *axs_hg999_createSettingsEntryCell(SSSettingViewController *controller,
                                                   UITableView *tableView) {
    static NSString * const reuseIdentifier = @"AxsHG999.settings.entry";
    SSSettingTableViewCell *cell = (SSSettingTableViewCell *)
        axs_hg999_dequeueNativeSettingCell(tableView, reuseIdentifier);
    if (!cell) {
        return [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                     reuseIdentifier:reuseIdentifier];
    }

    cell.titleStr = @"HG999";
    cell.shouldShowRightArrow = YES;
    cell.shouldShowTopCorner = YES;
    cell.shouldShowBottomCorner = YES;
    cell.backgroundColor = UIColor.clearColor;
    cell.contentView.backgroundColor = UIColor.clearColor;
    if (![cell.backgroundView isKindOfClass:AxsHG999SettingsEntryCardBackgroundView.class]) {
        cell.backgroundView = [[AxsHG999SettingsEntryCardBackgroundView alloc] initWithFrame:cell.bounds];
    }

    __weak SSSettingViewController *weakController = controller;
    cell.callback = [^{
        __strong SSSettingViewController *strongController = weakController;
        UINavigationController *navigationController = strongController.navigationController;
        if (!strongController || !navigationController) {
            return;
        }

        AxsHG999SettingsViewController *page =
            [[AxsHG999SettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
        [navigationController pushViewController:page animated:YES];
    } copy];
    return cell;
}
