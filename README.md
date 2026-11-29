# HG999

红果短剧独立 Theos 插件工程。源码仓库：<https://github.com/ygxmm/HG999>。

- **目标应用：** `com.phoenix.video`。上传的声明包来自 Eggplant 7.4.5 / build 7.4.5.33；本轮只读真机探针确认当前安装运行版本为 7.4.7。涉及 TabBar 的运行时 selector 已以当前运行时信息校准，旧版本声明仅作结构参考。
- **软件包标识：** `com.axs.hg999`。
- **代码命名空间：** `AxsHG999`。
- **功能：** 在红果原生设置列表最前方新增独立分组“HG999”；原有设置分组保持原顺序，不倒序、不重排。点击后打开标题为“HG999”的一级设置页。页面采用 iOS 分组列表和系统导航栏风格，包含两个相邻但互不联动的开关：“视频全屏播放”只控制首页竖屏短视频 viewport / cell / 播放器扩至宿主整屏；“底栏背景透明”只控制根标签控制器下所有页面的 TabBar 背景层，按钮和文字保持原位。两项分别用独立容器内偏好键保存，首次安装默认关闭；旧版单开关用户在对应新键缺失时继承旧值。关闭视频全屏会恢复首页视频原生高度，其他页面内容几何、横屏和播放器布局不受底栏透明设置影响。
- **注入范围：** `AxsHG999.plist` 仅匹配 `com.phoenix.video`。设置列表由单一 `%hook SSSettingViewController` 扩展；视频底栏外观通过独立 Hook 模块处理。

## 模块结构

- `Headers/AxsHG999Private.h`：唯一声明文件，集中放置用到的红果私有接口、本插件页面类声明和模块函数声明。
- `Hooks/AxsHG999Main.xm`：初始化配置模块。
- `Hooks/AxsHG999SettingsEntry.xm`：只负责向原生设置列表注入入口分组。
- `Hooks/AxsHG999SettingsPage.xm`：实现 HG999 首层页面与功能列表。
- `Hooks/AxsHG999VideoFullscreen.xm`：只按根 `SSTabBarController` 和其 `customTabBar` 实例身份门控底栏透明；首页视频 Feed 的内容扩高仍由独立布局模块按首页竖屏短视频条件处理。
- `Hooks/AxsHG999FullscreenLayout.xm`：开启时把首页竖屏短视频列表与 IGList 视频分页扩到宿主全高；播放器画面跟随 cell 延伸到 TabBar 后方；互动控件调用红果原生 `setContentInsetBottom:` 保持在 TabBar 上沿。关闭时按方向恢复记录的原生 viewport 高度，跨到底栏其他标签关闭也会恢复，并重新对齐当前作品。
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

## 设置置顶闪退候选修正

由于尚未获得本次 `.ips` 崩溃报告，不能把原因定案。代码审计发现置顶实现把显示组索引映射成原生索引后调用 `%orig`；若红果原生回调内部通过 `self` 重入同一表格委托，旧 hook 会再次转换原生索引。现加线程本地、可嵌套的原生回调深度保护：进入原生 `%orig` 期间，所有相关表格委托都透传原生索引和分组数，离开后在 `@finally` 恢复保护状态。新增纯模型测试覆盖 cell 内重入的组数、行数、行高和索引保持。它验证了候选修复的逻辑，不证明红果原生实现实际重入，也不替代 crash 堆栈确认。

## 验证与工作流

已完成的 `5.2.0-7` 仅作为此前版本；当前索引重入候选修正尚未编译或安装。本地 26 项功能断言、14 项布局契约和设置索引重入行为模型检查通过；Theos 工程结构检查通过。静态测试不等同于 RedFruit 7.4.7 真机验收。
