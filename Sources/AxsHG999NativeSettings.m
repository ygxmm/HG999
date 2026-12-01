#import <objc/runtime.h>

#import "AxsHG999Private.h"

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

    // selector/initializer 由同版头文件证实；typed alloc/init 让 ARC 保持对象返回所有权。
    UITableViewCell *allocated = [cellClass alloc];
    UITableViewCell *initialized = [allocated
        initWithStyle:UITableViewCellStyleDefault reuseIdentifier:reuseIdentifier];
    return [initialized isKindOfClass:UITableViewCell.class] ? initialized : nil;
}
