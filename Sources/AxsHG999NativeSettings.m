#import <objc/runtime.h>

#import "AxsHG999Private.h"

UIColor *axs_hg999_settingsCardColor(void) {
    static UIColor *color;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        const CGFloat gray = 28.0 / 255.0;
        UIColor *dark = [UIColor colorWithRed:gray green:gray blue:gray alpha:1.0];
        // 红果原生外观下发到窗口；保留动态颜色，让各视图按自己的 trait 刷新。
        color = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
            return traits.userInterfaceStyle == UIUserInterfaceStyleDark ? dark : UIColor.whiteColor;
        }];
    });
    return color;
}

// 通过运行时名称查找原生单元格，避免把红果私有类链接到插件二进制。
UITableViewCell *axs_hg999_dequeueNativeSettingCell(UITableView *tableView,
                                                     NSString *reuseIdentifier) {
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:reuseIdentifier];
    if (cell) {
        return cell;
    }

    Class cellClass = objc_getClass("SSSettingTableViewCell");
    if (!cellClass) {
        return [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                     reuseIdentifier:reuseIdentifier];
    }

    // selector/initializer 由同版头文件证实；明确的 alloc/init 返回类型使 ARC 保持对象返回时的所有权语义。
    UITableViewCell *allocated = [cellClass alloc];
    UITableViewCell *initialized = [allocated
        initWithStyle:UITableViewCellStyleDefault reuseIdentifier:reuseIdentifier];
    return [initialized isKindOfClass:UITableViewCell.class] ? initialized : nil;
}
