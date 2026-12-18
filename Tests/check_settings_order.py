from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
hook = (root / "Hooks/HG999SettingsEntry.xm").read_text(encoding="utf-8")
header = (root / "Headers/HG999NativeInterfaces.h").read_text(encoding="utf-8")
plist = (root / "HG999.plist").read_text(encoding="utf-8")
native_factory = (root / "Sources/HG999NativeSettings.m").read_text(encoding="utf-8")
entry_source = (root / "Sources/HG999SettingsEntry.m").read_text(encoding="utf-8")

checks = {
    "只存在一个设置控制器 Hook": hook.count("%hook SSSettingViewController") == 1,
    "section 数量沿用红果原生值": "numberOfSectionsInTableView" not in hook and "originalCount + 1" not in hook,
    "HG999 是首组首行而非 tableHeader": "indexPath.section == 0 && indexPath.row == 0" in hook and "tableHeaderView" not in hook,
    "行数仅首组增加一行": "return originalRows + (section == 0 ? 1 : 0);" in hook,
    "只有列表行委托安装映射": hook.count("%hook SSSettingViewController") == 1 and all(x not in hook for x in ["heightForHeaderInSection", "heightForFooterInSection", "viewForHeaderInSection", "viewForFooterInSection"]),
    "原生回调重入深度由 finally 归还": hook.count("hg999_beginNativeCallback();") == hook.count("hg999_endNativeCallback();") and "depth + 1" in hook and "depth - 1" in hook,
    "原生列表委托 selector 与参数 ABI 未变": all(
        signature in hook for signature in [
            "- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section",
            "cellForRowAtIndexPath:(NSIndexPath *)indexPath",
            "- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath"
        ]
    ),
    "原生首组行号映射入口唯一": hook.count("originalRow = indexPath.section == 0 ? indexPath.row - 1 : indexPath.row") == 2,
    "没有反向排序或改写原数据数组": not re.search(r"reverseObjectEnumerator|sortedArray|sortUsing|cellItemsArrs\\s*=", hook),
    "菜单仍只注入红果 bundle": "com.phoenix.video" in plist,
    "唯一头文件声明行高委托": "heightForRowAtIndexPath:(NSIndexPath *)indexPath" in header,
    "原生设置 cell 用动态类名与 ARC typed alloc/init，无 objc_msgSend 分配": (
        'objc_getClass("SSSettingTableViewCell")' in native_factory and
        "UITableViewCell *allocated = [cellClass alloc];" in native_factory and
        "UITableViewCell *initialized = [allocated" in native_factory and
        "initWithStyle:UITableViewCellStyleDefault reuseIdentifier:reuseIdentifier" in native_factory and
        "objc_msgSend" not in native_factory and "@selector(alloc)" not in native_factory and
        "SSSettingTableViewCell.class" not in native_factory
    ),
    "原生 HG999 行标题、箭头、圆角及弱引用导航回调保持": all(
        token in entry_source for token in [
            'cell.titleStr = @"HG999";', "cell.shouldShowRightArrow = YES;",
            "cell.shouldShowTopCorner = YES;", "cell.shouldShowBottomCorner = NO;",
            "__weak SSSettingViewController *weakController", "cell.callback = [^{",
            "[navigationController pushViewController:page animated:YES];"
        ]
    ),
    "HG999 入口行并入原生卡片，不再自绘背景或留缝": (
        "HG999SettingsEntryCardBackgroundView" not in entry_source and
        "backgroundView" not in entry_source and
        "bottomGap" not in entry_source
    ),
    "首组原生行改为下圆角、入口行沿用原生行高": (
        "nativeCell.shouldShowTopCorner = NO;" in hook and
        "nativeCell.shouldShowBottomCorner = indexPath.row == rows - 1;" in hook and
        "56.0" not in hook and
        "nativeHeight = %orig(tableView, firstNativeIndexPath);" in hook
    ),
}

# 行为模型：只在原生第一组前插一行，不增 section、不固定悬浮；self 重入保持原始坐标。
class SettingsRowModel:
    def __init__(self):
        self.sections = 3
        self.rows = [2, 3, 1]
        self.heights = {(0, 0): 72.0, (0, 1): 44.0, (1, 0): 58.0}
        self.depth = 0

    def native_rows(self, section):
        return self.rows[section] if 0 <= section < self.sections else 0

    def native_height(self, section, row):
        return self.heights.get((section, row), 60.0)

    def hooked_rows(self, section):
        if self.depth:
            return self.native_rows(section)
        self.depth += 1
        try:
            native = self.native_rows(section)
        finally:
            self.depth -= 1
        return native + (1 if section == 0 else 0)

    def hooked_height(self, section, row):
        if self.depth:
            return self.native_height(section, row)
        if section == 0 and row == 0:
            return self.native_height(0, 0)
        original_row = row - 1 if section == 0 else row
        self.depth += 1
        try:
            return self.native_height(section, original_row)
        finally:
            self.depth -= 1

    def native_cell(self, section, row):
        return {
            "section": section,
            "row": row,
            "rows": self.hooked_rows(section),
            "height": self.hooked_height(section, row),
        }

    def hooked_cell(self, section, row):
        if section == 0 and row == 0:
            return {"synthetic": "HG999"}
        original_row = row - 1 if section == 0 else row
        self.depth += 1
        try:
            return self.native_cell(section, original_row)
        finally:
            self.depth -= 1

model = SettingsRowModel()
checks["HG999 放在原生首组第 0 行"] = model.hooked_cell(0, 0) == {"synthetic": "HG999"}
checks["原生 section 数量和顺序完全不变"] = model.sections == 3
for section in range(model.sections):
    expected_rows = model.rows[section] + (1 if section == 0 else 0)
    checks[f"原生组 {section} 行数按需增加"] = model.hooked_rows(section) == expected_rows
    offset = 1 if section == 0 else 0
    for row in range(model.rows[section]):
        display_row = row + offset
        item = model.hooked_cell(section, display_row)
        checks[f"原生组 {section} 行 {row} 仍映射原对象"] = (
            item["section"] == section and item["row"] == row and
            item["rows"] == model.rows[section] and
            item["height"] == model.native_height(section, row)
        )

for name, passed in checks.items():
    print(("PASS" if passed else "FAIL"), name)
if not all(checks.values()):
    raise SystemExit(1)
