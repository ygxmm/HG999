#import "HG999Private.h"

// 设置行模块：创建原生入口单元格，并将点击操作路由到 HG999 页面。
// 入口行并入红果原生分组卡片：本行是首组第一行，只保留上圆角；
// 勾子把首组原生行改成下圆角，两行拼成同一张原生卡片，不再自绘背景、也不再留 8pt 缝。
UITableViewCell *hg999_createSettingsEntryCell(SSSettingViewController *controller,
                                                   UITableView *tableView) {
    static NSString * const reuseIdentifier = @"HG999.settings.entry";
    SSSettingTableViewCell *cell = (SSSettingTableViewCell *)
        hg999_dequeueNativeSettingCell(tableView, reuseIdentifier);
    if (!cell) {
        return [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                     reuseIdentifier:reuseIdentifier];
    }

    cell.titleStr = @"HG999";
    cell.shouldShowRightArrow = YES;
    cell.shouldShowTopCorner = YES;
    cell.shouldShowBottomCorner = NO;

    __weak SSSettingViewController *weakController = controller;
    cell.callback = [^{
        __strong SSSettingViewController *strongController = weakController;
        UINavigationController *navigationController = strongController.navigationController;
        if (!strongController || !navigationController) {
            return;
        }

        HG999SettingsViewController *page =
            [[HG999SettingsViewController alloc] initWithStyle:UITableViewStyleInsetGrouped];
        [navigationController pushViewController:page animated:YES];
    } copy];
    return cell;
}