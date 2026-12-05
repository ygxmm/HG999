# HG999

红果短剧独立 Theos 插件工程。源码仓库：<https://github.com/ygxmm/HG999>。

- **目标应用：** `com.phoenix.video`。用户提供的新 Debug class-dump 已存于 `Research/Headers/tz-红果短剧-Debug-all-classes-1796084075.zip`；动态验证设备上 Eggplant 版本为 7.4.7.32。涉及 TabBar 的运行时 selector 按该版本确认；新广告插页字段按新版头文件和本次运行时对象共同核对。
- **软件包标识：** `com.axs.hg999`。
- **代码命名空间：** `AxsHG999`。
- **设置入口：** 红果原生设置第一组首行的普通可滚动项。HG999 子页提供六个独立开关和「底栏隐藏」「顶栏隐藏」「隐藏首页」入口。

| 开关 | 范围 |
|---|---|
| 视频全屏播放 | 首页当前分类及完整短剧的竖屏分集页沿用原有画幅调整规则；横屏或方向未知保留原生画幅。所有页面出现的同款「短剧 · 剧名 · 集数」条透明化专属背景，关掉开关即恢复。 |
| 底栏背景透明 | 只处理红果根 TabBar 的背景，不把无底栏的分集页当作首页处理。 |
| 过滤短视频广告 | 默认关闭。过滤已识别的 BDAD 广告插页和首页短视频上的「红果圈」推广横条。 |
| 过滤直播 | 默认关闭。处理有明确房间或在播模型的展示入口；保留回放、预约、普通视频和未知项。部分列表在下次原生刷新或重建时体现开关变化。 |
| 启动静音 | 默认关闭。开启后在下次冷启动时先静音。 |
| 屏蔽上灵动岛 | 默认关闭。开启时屏蔽红果实时活动和系统播放卡片，覆盖灵动岛、锁屏和控制中心。关闭后按红果原生播放和活动条件显示。 |

- **隐藏首页：** 分类内第一项「隐藏作者声明」、第二项「隐藏榜单横条」、第三项「隐藏系列剧横条」，均默认关闭并分别保存为 `hide_home_author_declaration`、`hide_home_rank_banner`、`hide_home_series_follow_banner`，不继承旧全屏合并键。设置页回显各自原始值；实际显隐条件受插件主开关控制，关闭主开关不清除选择。AI 声明仍归「隐藏作者声明」项，不另设开关；`SSShortVideoAiUsageView` 专用 gate 按 view 而非文案判断，可覆盖不同 AI 提示文字；各变体的实际映射尚未动态验证。
- **设置外观：** HG999 入口和子页跟随红果原生浅色、深色外观，不单独保存主题。
- **注入范围：** `AxsHG999.plist` 仅匹配 `com.phoenix.video`。设置列表由单一 `%hook SSSettingViewController` 扩展；视频底栏外观通过独立 Hook 模块处理。

## 模块结构

- `Headers/AxsHG999NativeInterfaces.h`：集中声明本插件使用的红果 7.4.7.32 私有接口，共用同一根标签控制器入口。
- `Headers/AxsHG999Private.h`：插件自身类、配置和模块入口；导入集中原生声明，不另行声明红果类。
- `Hooks/AxsHG999Main.xm`：初始化配置模块。
- `Hooks/AxsHG999SettingsEntry.xm`：只把入口插到第一组首行，并且按原生分组身份、section 和 row 正常参与排序与滚动；不增加 section、不作为 tableHeader。
- `Hooks/AxsHG999SettingsPage.xm`：六个标准 `UISwitch` 和「底栏隐藏」「顶栏隐藏」「隐藏首页」入口。保存失败时回退开关。
- `Sources/AxsHG999HomeSettings.m`：「隐藏首页」子页，沿用 HG999 导航和原生橙色开关、动态圆角卡片；三项分别保存，失败时回读对应原始配置恢复，不影响其他开关。AI 声明仍归作者声明项，由 `SSShortVideoAiUsageView` 专用 gate 按 view 而非文案判断；各变体的实际映射尚未动态验证。Makefile 的 `Sources/*.m` wildcard 自动编入，无需新增构建项。
- `Hooks/AxsHG999HomeElements.xm`：作者声明、榜单及系列剧条分别在各自原生业务 gate 上追加否决，保留原生 `NO`。系列横条对应的静态候选为 `SSShortVideoSubscribeCardManager.appointmentBar`（含图标、标题、预约文字和竖分隔线），使用 above-left `subscribeCardIsShowing` gate、校验当前视频绑定，并经 `updateLayoutForContainerView` 加 owner 协调刷新。由于探针时目标窗口无可见首页，截图文案与 appointmentBar 的实际运行时映射、native gate 覆盖及是否无占位仍待真机验证。榜单只识别 `(9,1)` 和 `sslocal://mainRank`。在选中首页，若榜单带有视频 ID，必须与当前卡片一致。现场的「真人剧·收藏月榜 No.4」缺少该 ID，此时用当前卡片 `rcmdReasonModel` 与横条模型的对象身份确认归属，再由 `shouldDisplayRcmdReasonView` 返回 `NO`。首页的「红果圈」推广与榜单共用 `shouldDisplayRcmdReasonView`。圈子推广由「过滤短视频广告」控制，匹配当前卡片的 `(53,1)` 模型及 `sslocal://guest_profile` 的 `hightlight_tab_type=7` 参数，不匹配通用演员主页入口。首页横条共用弱 owner 注册表和原生布局刷新。
- `Headers/AxsHG999HomeElementPolicy.h`：实际生产使用的纯 C 否决、榜单类型白名单与逐项恢复记账策略，供主机直接编译测试。
- `Hooks/AxsHG999DynamicIsland.xm`：在红果进程屏蔽 Now Playing 信息和原生活动请求。开启时清理红果已显示的卡片，关闭后由当前播放源和原生活动流程恢复发布。
- `Hooks/AxsHG999VideoFullscreen.xm`：按根 `customTabBar` 实例处理透明背景。根标签完成原生外观更新后，通知直播预览重新核对位置。
- `Hooks/AxsHG999DistributionBackground.xm`：仅对 `SSShortVideoBottomDistributionView` 及其自有背景做可逆处理，不限定页面、素材方向或当前模型。文字、箭头、进度和交互保持原状。
- `Hooks/AxsHG999LiveFilter.xm`：竖滑插页/混合流、双列推荐、明确的商城直播区块、独立直播列表、我的和演员搜索。沿用原生展示入口，不生成零项直播分页或强退已进入的直播间。
- `Hooks/AxsHG999LivePreviewLayout.xm`：只处理能确认归属的直播预览互动容器。与同窗可见底栏重叠时保留原生底边距上移；不移动直播画面。未知样式或没有底栏时不应用。
- `Hooks/AxsHG999FullscreenLayout.xm`：按 CategoryListContainer 当前选中的首页内层列表定位；只依据素材模型宽高扩展竖屏 section/cell/player，横屏与尺寸未知保持原生比例；首页短视频 list 的 `viewDidAppear:` 在回切时刷新活动列表和可见 renderer。另在 `FQVShortVideoListPageSectionController.numberOfItems` 单一入口识别显式 BDAD 插页模型；过滤开关适用于所有 `FQVShortVideoListViewController` 列表，通过 section 返回 0 项而不删除或重排 ViewModel 数据。
- `Sources/AxsHG999FullscreenSetting.m`：独立保存功能开关和底栏项目隐藏设置。全屏、透明沿用兼容逻辑，底栏隐藏键按原生 `SSTabBarButtonItem.type` 区分。首页三项提供原始 getter、含主开关的有效函数及独立 setter；保存成功后调用 `axs_hg999_refreshHomeElementVisibility()`，配置重载（含主开关变更）也在主队列调用同一入口，显隐 Hook 负责该函数的唯一实现。
- `Sources/AxsHG999TabBarSettings.m`：「底栏隐藏」子页，按当前原生项目列出独立开关，标题只用于显示；通常对应首页、剧场、商城、我的，原生增减/重排后仍按 type 保存。
- `Sources/AxsHG999TabBarItems.m`：只调整根栏登记按钮的显隐及横向槽位，剩余项目均分居中。保留纵向位置、原生缩放、点击 block、模型数组及选页关系；隐藏当前项不切页、全隐藏不改变栏高，关闭时条件恢复本模块改动。接入现有唯一底栏事务，重建前撤回旧状态，不叠第二个布局 Hook。
- `Headers/AxsHG999TabBarItemPolicy.h`：生产使用的纯 C 显隐/居中策略，由 `Tests/check_tabbar_items.py` 编译并穷举验证。
- `Sources/AxsHG999NativeSettings.m`：运行时查找红果私有单元格并创建，不让私有类产生静态链接依赖。
- `Sources/AxsHG999SettingsEntry.m`：构造 HG999 原生入口行并负责页面跳转。
- `Sources/AxsHG999Config.m`、`AxsHG999Preferences.m`、`AxsHG999Paths.m`：分别管理配置快照、容器内偏好文件读写和越狱资源路径适配。开关配置保存在 Eggplant 沙盒的 `Library/Application Support/HG999/preferences.plist`；不用越狱全局偏好目录。
- `Sources/AxsHG999Config.h`、`AxsHG999Preferences.h`、`AxsHG999Paths.h`：仅为工程模板兼容转发头。

源码中的说明性代码注释统一使用中文；系统/应用要求实现的原生 selector 保持原名。

每个 Hook 只在一个模块注册。通过已核实的原生 getter 和对象归属定位；没有可靠接口的未知对象不改写。商城广告即时刷新只接受当前容器内唯一同窗可见短视频列表；商城直播区块无法确认 ID 唯一时保留原样。

## 头文件来源

使用 `Research/Headers/tz-红果短剧-Debug-all-classes-1796084075.zip`，81,119 个 ZIP 条目，CRC 通过，SHA-256 `ee8825038304704e9cec23073a60cf34297ca3f8c4f891ca180c2480350bf6df`。旧 7.4.5 归档已移出项目。研究归档不随仓库上传，也不加入编译搜索路径。

## 取证与验收

原版本分集页现场：720×1280 素材；页面、cell、媒体外层和 `FQVPlayer` 为 393×852，`TTPlayerView` 与 Metal 面只到 y=763。选集按钮窗口坐标 [16,778,313,40]，进度 [0,748,393,30]；底部控件根没有不透明背景，首页 TabBar 不在窗口。该层级无须清空选集按钮的半透明底色。上述尺寸是观测值，不是布局常量。

分集、首页和直播预览分别按当前页面归属处理。分集画面沿用已有 cell/player 绑定；恢复时核对目标、父层及最后一次写入的值。直播预览只对照同窗真实底栏，不依赖 `isBottomFeedTab` 或固定留白。

v24 截图中的黑角止于 y=763。分集只通过两个原生底角 getter 找角图，只给原生底渐变安装可撤销的淡出遮罩；若已有原生遮罩则跳过。不篡改颜色数据、进度或选集触控。该分界不是首页 TabBar 黑闪。

首页设置专项可运行 `python3 -B Tests/check_home_settings.py`，覆盖分类/行序、独立默认键、主开关真值表、重进回读、写入失败回滚与统一刷新接线。该测试为源码契约及串行主机事件模型，不执行 Objective-C 或 UIKit。

首页元素专项可运行 `python3 -B Tests/check_home_elements.py`，覆盖开关组合、榜单和圈子推广分类及各横条的恢复标记。红果 7.4.7.32 的收藏月榜和红果圈推广各有一例临时 Hook 实测。`shouldDisplayRcmdReasonView` 返回 `NO` 后，横条从原生布局中消失，撤回后原位恢复。新包的连续换卡及其他样式仍需安装后验收。

运行 `Tests/check_*.py` 检查源码接线与主机行为模型。主机回归和语法检查不等同于真机效果验证。新版实机验收：

1. 首页「推荐」进入完整短剧，检查竖屏画面延伸至页底。换集、展开/收起选集、返回首页、关闭全屏，比较选集、进度和侧边按钮的窗口坐标及实际点击。
2. 对照横屏或未知素材应保持的原生画幅；检查商城等其他标签和设置页返回时不会选错缓存列表。
3. 直播分别对照有栏、无栏、原来重叠、原来不重叠；检查实际头像/关注等点击仍有效，直播画面不动。独立直播间和未确认的样式不视为已验证。
4. 广告/直播过滤四种组合分别检查原生进入项、分页和开关关闭后的刷新；保留回放、预约和普通内容，不宣称全站实测无遗漏。
5. 开启视频全屏，在不同入口比较同款短剧信息条，检查切换页面、连续滑动、重新渲染和关闭开关时仅背景变化；与使用不同控件的选集栏区分。
6. 在红果原生设置来回切换浅色和深色，尤其检查红果与 iOS 外观不同时的 HG999 入口和子页。选「跟随系统」并保持 HG999 子页打开，再用系统切换深浅色，检查背景、卡片、文字和返回键是否一起变化。
