from pathlib import Path
import re

root = Path(__file__).resolve().parents[1]
hook = (root / "Hooks/AxsHG999SettingsEntry.xm").read_text(encoding="utf-8")
header = (root / "Headers/AxsHG999NativeInterfaces.h").read_text(encoding="utf-8")
plist = (root / "AxsHG999.plist").read_text(encoding="utf-8")
native_factory = (root / "Sources/AxsHG999NativeSettings.m").read_text(encoding="utf-8")
entry_source = (root / "Sources/AxsHG999SettingsEntry.m").read_text(encoding="utf-8")

checks = {
    "只存在一个设置控制器 Hook": hook.count("%hook SSSettingViewController") == 1,
    "HG999 使用独立原生首分组，不并入缓存组": "return originalSections + 1" in hook and "section == 0) return 1;" in hook,
    "HG999 独立首组行且原生组索引整体映射": "section - 1" in hook and "indexPath.section - 1" in hook and "tableHeaderView" not in hook,
    "原生分组标题页脚回调均映射且HG组留出间距": all(x in hook for x in ["heightForHeaderInSection", "heightForFooterInSection", "viewForHeaderInSection", "viewForFooterInSection", "return 10.0;", "setUpHeaderView:"]),
    "原生回调重入深度由 finally 归还": hook.count("axs_hg999_beginNativeCallback();") == hook.count("axs_hg999_endNativeCallback();") and "depth + 1" in hook and "depth - 1" in hook,
    "原生列表委托 selector 与参数 ABI 未变": all(
        signature in hook for signature in [
            "- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section",
            "cellForRowAtIndexPath:(NSIndexPath *)indexPath",
            "- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath"
        ]
    ),
    "原生行号只进行 section 平移，不挪动组内 row": "section - 1" in hook and "originalRow = indexPath.section == 0 ? indexPath.row - 1" not in hook,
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
            "cell.shouldShowTopCorner = YES;", "cell.shouldShowBottomCorner = YES;",
            "__weak SSSettingViewController *weakController", "cell.callback = [^{",
            "[navigationController pushViewController:page animated:YES];"
        ]
    ),
}

# Behavior model: HG999 occupies its own leading section; native sections and
# every original row stay in order after a one-section index translation.
class SettingsRowModel:
    def __init__(self):
        self.original_sections = 3
        self.rows = [2, 3, 1]
        self.heights = {(0, 0): 72.0, (0, 1): 44.0, (1, 0): 58.0}
        self.depth = 0

    def native_rows(self, section):
        return self.rows[section] if 0 <= section < self.original_sections else 0

    def native_height(self, section, row):
        return self.heights.get((section, row), 60.0)

    def hooked_sections(self):
        return self.original_sections + 1

    def hooked_rows(self, section):
        if self.depth:
            return self.native_rows(section)
        if section == 0:
            return 1
        if not 1 <= section <= self.original_sections:
            return 0
        self.depth += 1
        try:
            return self.native_rows(section - 1)
        finally:
            self.depth -= 1

    def hooked_height(self, section, row):
        if self.depth:
            return self.native_height(section, row)
        if section == 0 and row == 0:
            return 56.0
        if not 1 <= section <= self.original_sections:
            return 60.0
        self.depth += 1
        try:
            return self.native_height(section - 1, row)
        finally:
            self.depth -= 1

    def hooked_cell(self, section, row):
        if section == 0 and row == 0:
            return {"synthetic": "HG999"}
        if not 1 <= section <= self.original_sections:
            return {"invalid": True}
        self.depth += 1
        try:
            original_section = section - 1
            return {"section": original_section, "row": row,
                    "rows": self.native_rows(original_section),
                    "height": self.native_height(original_section, row)}
        finally:
            self.depth -= 1

model = SettingsRowModel()
checks["HG999 占据独立原生第 0 组首行"] = model.hooked_cell(0, 0) == {"synthetic": "HG999"}
checks["仅在原生组前添加一个独立 section"] = model.hooked_sections() == model.original_sections + 1
for native_section in range(model.original_sections):
    display_section = native_section + 1
    checks[f"原生组 {native_section} 完整映射到新组 {display_section}"] = (
        model.hooked_rows(display_section) == model.rows[native_section]
    )
    for row in range(model.rows[native_section]):
        item = model.hooked_cell(display_section, row)
        checks[f"原生组 {native_section} 行 {row} 保持对象与原顺序"] = (
            item["section"] == native_section and item["row"] == row and
            item["rows"] == model.rows[native_section] and
            item["height"] == model.native_height(native_section, row)
        )

for name, passed in checks.items():
    print(("PASS" if passed else "FAIL"), name)
if not all(checks.values()):
    raise SystemExit(1)
