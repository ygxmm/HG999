# HG999

红果短剧独立 Theos 插件工程。源码仓库：<https://github.com/ygxmm/HG999>。

- **目标应用：** `com.phoenix.video`。上传的声明包来自 Eggplant 7.4.5 / build 7.4.5.33；本轮只读真机探针确认当前安装运行版本为 7.4.7。涉及 TabBar 的运行时 selector 已以当前运行时信息校准，旧版本声明仅作结构参考。
- **软件包标识：** `com.axs.hg999`。
- **代码命名空间：** `AxsHG999`。
- **功能：** 在红果原生设置列表原生第一组首行插入普通 HG999 项，随原生列表滚动；不新增 section、不作悬浮 header、不固定吸顶，其他设置顺序保持不变。进入后有紧凑的两条标准 `UISwitch`：“视频全屏播放”只扩展首页当前选中的短视频分类中、模型宽高确认的竖屏素材；横屏或尺寸未知的素材保持红果原生分页与画幅，不强行拉伸。“底栏背景透明”只透明化所有页面的 TabBar 背景。两键独立保存，旧合并键只在相应新键缺失时回退。子设置页使用标准 `UITableViewController + UISwitch`，不复用红果私有 setting cell。
- **注入范围：** `AxsHG999.plist` 仅匹配 `com.phoenix.video`。设置列表由单一 `%hook SSSettingViewController` 扩展；视频底栏外观通过独立 Hook 模块处理。

## 模块结构

- `Headers/AxsHG999Private.h`：唯一声明文件，集中放置用到的红果私有接口、本插件页面类声明和模块函数声明。
- `Hooks/AxsHG999Main.xm`：初始化配置模块。
- `Hooks/AxsHG999SettingsEntry.xm`：只把入口插到第一组首行，并且按原生分组身份、section 和 row 正常参与排序与滚动；不增加 section、不作为 tableHeader。
- `Hooks/AxsHG999SettingsPage.xm`：紧凑标准开关页，用两个独立 `UISwitch` 分别绑定全屏和底栏透明设置；不在子页中复用红果私有设置 cell。
- `Hooks/AxsHG999VideoFullscreen.xm`：只按根 `SSTabBarController` 和其 `customTabBar` 实例身份门控底栏透明；首页视频 Feed 的内容扩高仍由独立布局模块按首页竖屏短视频条件处理。
- `Hooks/AxsHG999FullscreenLayout.xm`：按 CategoryListContainer 当前选中的首页内层列表定位，不用 DFS 取第一个缓存列表；只依据每条素材模型的 videoWidth/videoHeight 扩展竖屏 section/cell/player，横屏与尺寸未知的素材保留原生项高度和比例。首页短视频 list 的 `viewDidAppear:`（实测的回切入口）在活动分类上触发 viewport 与可见 renderer 协调；互动控件调用红果原生 `setContentInsetBottom:` 保持在 TabBar 上沿。
- `Sources/AxsHG999FullscreenSetting.m`：按 DYYY 的独立 identifier/偏好键组织方式，把“视频全屏播放”和“底栏背景透明”做成两个独立状态；UI 仍使用红果原生 `switchChangedCallback`，全屏只刷新列表布局，透明只刷新 TabBar 外观。旧合并键仅作为缺失新键时的兼容回退。
- `Sources/AxsHG999NativeSettings.m`：运行时查找红果私有单元格并创建，不让私有类产生静态链接依赖。
- `Sources/AxsHG999SettingsEntry.m`：构造 HG999 原生入口行并负责页面跳转。
- `Sources/AxsHG999Config.m`、`AxsHG999Preferences.m`、`AxsHG999Paths.m`：分别管理配置快照、容器内偏好文件读写和越狱资源路径适配。开关配置保存在 Eggplant 沙盒的 `Library/Application Support/HG999/preferences.plist`；不用越狱全局偏好目录。
- `Sources/AxsHG999Config.h`、`AxsHG999Preferences.h`、`AxsHG999Paths.h`：仅为工程模板兼容转发头；实际声明都集中在 `Headers/AxsHG999Private.h`。

源码中的说明性代码注释统一使用中文；系统/应用要求实现的原生 selector 保持原名。

## 头文件来源

原始头文件包保留在本机 `Research/Headers/RedFruit-7.4.5-all-classes.zip`，共 80,432 个 `.h` 条目。该压缩包约 145.5 MiB，超过 GitHub 单文件限制，因此通过 `.gitignore` 排除，不会上传到公开仓库；目录中的归档说明会随源码上传。HG999 仅在唯一声明文件中保留当前实际使用的接口，不把整包头文件加入编译路径。原包 manifest 标记为 `complete-with-recoverable-errors`，记录 14 个超长 Swift 类型名文件写入错误，因此不是无遗漏的转储。

## 视频铺屏现状与修复设计

用户补充的 7.4.7.32 页面运行时 ZIP 显示：Feed 根容器高 852pt；短视频 `FQVCollectionView`、IGList 视频页 `FQVShortVideoSectionController -sizeForItemAt:`、cell、`FQVPlayer` 和 `TTPlayerView` 都只有 762pt；底部 `SSTabBar` 从 y=768 开始，形成 90pt 保留区。旧 5.2.0-5 只处理底栏样式，不修改这些尺寸，因此不能将画面铺到屏幕底部。

当前本地源码已将两个开关拆开：`video_fullscreen_enabled` 只驱动首页竖屏 Feed viewport / IGList 视频分页 / 播放器几何，关闭时恢复记录的原生列表高度；`tab_bar_background_transparent` 只驱动所有根标签页的 SSTabBar 背景层。为兼容升级，任一新键缺失时暂时回退读取旧合并键 `video_fullscreen_tab_bar_transparent`，用户分别改动新开关后即各自独立。横屏与其他页面内容几何不处理；本地源码和静态测试已更新，尚未 CI 编译或安装验收。

## 设置入口与全屏开关即时刷新

HG999 入口作为原生第一组的首行参与 UITableView 正常滚动，不另增 section，也不放入悬浮 header；首组原生数据的行号只在 HG999 行后减一映射，其余 section 原样透传。子设置页使用标准 UITableViewController / UISwitch，避免在自建页面复用红果私有 SSSettingTableViewCell。全屏开关回调会从根 TabBar 控制器子树定位已加载的首页 Feed，而不要求它必须是导航栈顶控制器，从而允许 HG999 设置页覆盖首页时立即刷新视频布局；播放器控制 inset 仍以原生底栏上沿为锚点，不随视频画面扩高改变。

以上整改目前仅本地源码和静态行为模型检查，尚未编译、安装或真机验证。闪退堆栈尚未提供，因此记录的是已排除的具体实现风险，不宣称崩溃根因已经由崩溃报告证明。


## 验证与工作流

已完成的 `5.2.0-7` 仅作为此前版本；当前索引重入候选修正尚未编译或安装。本地 26 项功能断言、14 项布局契约和设置索引重入行为模型检查通过；Theos 工程结构检查通过。静态测试不等同于 RedFruit 7.4.7 真机验收。
