#import <UIKit/UIKit.h>

#import "HG999Private.h"

// 只处理红果原生设置主表，不改动其他表格或系统设置界面。
static BOOL hg999_shouldInject(SSSettingViewController *controller,
                                    UITableView *tableView) {
    return tableView == controller.tableView &&
           [[HG999Config hg999_shared] hg999_isEnabled];
}

// 只在红果原生设置表的第一组第一行前插入普通 HG999 行，不改变组顺序或放入悬浮 header。
// 标记当前线程正在执行红果原生回调，避免 cell 内部 self 重入时重复转换行号。
static NSString * const hg999_forwardingNativeCallbackKey =
    @"com.ygxmm.hg999.forwarding-native-settings-callback";

static BOOL hg999_isForwardingNativeCallback(void) {
    return [NSThread.currentThread.threadDictionary[
        hg999_forwardingNativeCallbackKey] unsignedIntegerValue] > 0;
}

static void hg999_beginNativeCallback(void) {
    NSMutableDictionary *threadDictionary = NSThread.currentThread.threadDictionary;
    NSUInteger depth = [threadDictionary[hg999_forwardingNativeCallbackKey]
                        unsignedIntegerValue];
    threadDictionary[hg999_forwardingNativeCallbackKey] = @(depth + 1);
}

static void hg999_endNativeCallback(void) {
    NSMutableDictionary *threadDictionary = NSThread.currentThread.threadDictionary;
    NSUInteger depth = [threadDictionary[hg999_forwardingNativeCallbackKey]
                        unsignedIntegerValue];
    if (depth <= 1) {
        [threadDictionary removeObjectForKey:hg999_forwardingNativeCallbackKey];
    } else {
        threadDictionary[hg999_forwardingNativeCallbackKey] = @(depth - 1);
    }
}

%hook SSSettingViewController

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    if (hg999_isForwardingNativeCallback()) {
        return %orig;
    }

    if (!hg999_shouldInject(self, tableView)) {
        hg999_beginNativeCallback();
        NSInteger result = 0;
        @try { result = %orig; }
        @finally { hg999_endNativeCallback(); }
        return result;
    }

    hg999_beginNativeCallback();
    NSInteger originalRows = 0;
    @try { originalRows = %orig; }
    @finally { hg999_endNativeCallback(); }
    return originalRows + (section == 0 ? 1 : 0);
}

- (UITableViewCell *)tableView:(UITableView *)tableView
         cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (hg999_isForwardingNativeCallback()) {
        return %orig;
    }
    if (!hg999_shouldInject(self, tableView)) {
        hg999_beginNativeCallback();
        UITableViewCell *result = nil;
        @try { result = %orig; }
        @finally { hg999_endNativeCallback(); }
        return result;
    }
    if (indexPath.section == 0 && indexPath.row == 0) {
        return hg999_createSettingsEntryCell(self, tableView);
    }

    NSInteger originalRow = indexPath.section == 0 ? indexPath.row - 1 : indexPath.row;
    if (originalRow < 0) {
        return [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault
                                     reuseIdentifier:nil];
    }
    NSIndexPath *originalIndexPath = [NSIndexPath indexPathForRow:originalRow
                                                        inSection:indexPath.section];
    hg999_beginNativeCallback();
    UITableViewCell *result = nil;
    @try { result = %orig(tableView, originalIndexPath); }
    @finally { hg999_endNativeCallback(); }
    if (indexPath.section == 0 &&
        [result isKindOfClass:NSClassFromString(@"SSSettingTableViewCell")]) {
        NSInteger rows = [tableView numberOfRowsInSection:0];
        SSSettingTableViewCell *nativeCell = (SSSettingTableViewCell *)result;
        nativeCell.shouldShowTopCorner = NO;
        nativeCell.shouldShowBottomCorner = indexPath.row == rows - 1;
    }
    return result;
}

- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath {
    if (hg999_isForwardingNativeCallback()) {
        return %orig;
    }
    if (!hg999_shouldInject(self, tableView)) {
        hg999_beginNativeCallback();
        CGFloat result = 0.0;
        @try { result = %orig; }
        @finally { hg999_endNativeCallback(); }
        return result;
    }
    if (indexPath.section == 0 && indexPath.row == 0) {
        // 插在首组第一行：沿用原生首行高度，保证与原生行等高、合并后卡片不出现断层。
        NSIndexPath *firstNativeIndexPath = [NSIndexPath indexPathForRow:0 inSection:0];
        hg999_beginNativeCallback();
        CGFloat nativeHeight = tableView.rowHeight;
        @try { nativeHeight = %orig(tableView, firstNativeIndexPath); }
        @finally { hg999_endNativeCallback(); }
        return nativeHeight;
    }

    NSInteger originalRow = indexPath.section == 0 ? indexPath.row - 1 : indexPath.row;
    if (originalRow < 0) {
        return tableView.rowHeight;
    }
    NSIndexPath *originalIndexPath = [NSIndexPath indexPathForRow:originalRow
                                                        inSection:indexPath.section];
    hg999_beginNativeCallback();
    CGFloat result = 0.0;
    @try { result = %orig(tableView, originalIndexPath); }
    @finally { hg999_endNativeCallback(); }
    return result;
}

%end
