from pathlib import Path
import re
import plistlib

root = Path(__file__).resolve().parents[1]
layout = (root / "Hooks/AxsHG999FullscreenLayout.xm").read_text(encoding="utf-8")
style = (root / "Hooks/AxsHG999VideoFullscreen.xm").read_text(encoding="utf-8")
setting = (root / "Sources/AxsHG999FullscreenSetting.m").read_text(encoding="utf-8")
page = (root / "Hooks/AxsHG999SettingsPage.xm").read_text(encoding="utf-8")
private = (root / "Headers/AxsHG999Private.h").read_text(encoding="utf-8")
filter_plist = plistlib.loads((root / "AxsHG999.plist").read_bytes())

checks = {
    "插件只注入红果": filter_plist["Filter"]["Bundles"] == ["com.phoenix.video"],
    "首页竖屏短视频的内容视口扩展": all(x in layout for x in ["isBottomFeedTab", "SSVideoSeriesFeedViewController", "size.height > size.width"]),
    "底栏透明范围覆盖所有根标签页": all(x in style for x in ["axs_hg999_shouldClearRootTabBar", "controller.customTabBar == tabBar"]) and all(x not in style[style.find("static BOOL axs_hg999_shouldClearRootTabBar"):style.find("static id axs_hg999_backgroundValueForKey")] for x in ["isBottomFeedTab", "SSVideoSeriesFeedViewController"]),
    "底栏 settle 回调不按页面类型过滤": "axs_hg999_isHomeVideoFeedTab" not in style and "settledBottomTabBarAppearanceUseVideoFeedStyle" not in style,
    "唯一 SSTabBar 样式 hook": len(re.findall(r"(?m)^%hook SSTabBar$", style)) == 1 and len(re.findall(r"applyTabBarAppearanceStyle:\(SSTabBarAppearanceStyle \*\)style", style)) == 1,
    "TabBar 样式和布局经原生生命周期可逆处理": all(x in style for x in ["axs_hg999_beginNativeTabBarUpdate(self);", "axs_hg999_endNativeTabBarUpdate(self);", "%orig([UIColor clearColor]);"]) and "- (void)layoutSubviews" in style,
    "settle 生命周期只包围原生调用且不重复 apply": "axs_hg999_beginNativeTabBarUpdate(tabBar);" in style and "axs_hg999_endNativeTabBarUpdate(tabBar);" in style and "applyTabBarAppearanceStyle:transparentStyle" not in style,
    "回首页 list viewDidAppear 后刷新 portrait renderer": all(x in layout for x in ["- (void)viewDidAppear:(BOOL)animated", "activeListController == listController", "axs_hg999_refreshVideoFeedLayout();"]) and "axs_hg999_refreshVideoFeedLayout()" not in style,
    "只按真实竖屏素材扩大分页尺寸": all(x in layout for x in ["axs_hg999_videoModelIsPortrait", "videoWidth", "videoHeight", "originalSize.height = fullScreenSize.height"]),
    "透明 helper 只改直接背景及按钮 alpha 并可恢复": all(x in style for x in ["lightEffectView", "darkEffectView", "lineView", "view.alpha = 0.0", "view.hidden = YES", "button.alpha = 1.0;", "@\"alphaOnly\": @YES", "if (!snapshot[@\"alphaOnly\"])" ]) and all(x not in style for x in ["button.hidden =", "button.frame =", "button.isUserInteractionEnabled"]),
    "背景图仅在 direct imageView 有内容时进入可逆快照": all(x in style for x in ["backgroundImageView", "[imageValue superview] == tabBar", "backgroundImage.image || backgroundImage.layer.contents", "@\"hidden\": @(view.hidden)", "view.hidden = [snapshot[@\"hidden\"] boolValue]"]),
    "列表视口随开关扩展并可恢复": all(x in layout for x in ["boundsSize.height", "originalHeight", "collectionView.frame = frame", "invalidateLayout"]),
    "分页尺寸适配全屏 viewport": "originalSize.height = fullScreenSize.height" in layout,
    "播放器画面填满 cell 且原生控制 inset 补偿": "mediaContainer.frame = cellView.bounds" in layout and "playerView.frame = mediaContainer.bounds" in layout and "setContentInsetBottom:" in layout and "bottomInset = enabled" in layout,
    "分页后回到当前同一作品": "scrollToItemAtIndexPath:currentIndexPath" in layout,
    "关闭开关时能跨标签恢复原始分页": "activeFeedController ?:" in layout and "axs_hg999_findVideoFeedController(tabController, 0)" in layout and "CGFloat targetHeight = enabled ? boundsSize.height : originalHeight;" in layout,
    "开关分别刷新外观与内容布局": "axs_hg999_refreshVideoFeedLayout()" in setting and "axs_hg999_refreshVideoTabBarAppearance()" in setting,
    "底栏原生外观不复制伪样式": "axs_hg999_transparentTabBarStyle" not in style and "style.backgroundColor =" not in style and "SSTabBarAppearanceStyle *style =" not in style and "%orig;" in style,
    "全屏 renderer 保持全高且 UI overlay 根限在原生 viewport": all(
        token in layout for token in ["axs_hg999_fullscreenRenderRect", "axs_hg999_applyPlayerControlGeometry",
                                     "target.size.height = MIN(native.size.height, originalHeight)",
                                     "controlView.frame = target", "bottomInset = 0.0;",
                                     "renderView.frame = targetFrame"])
        and "axs_hg999_coordinateCellPlayerRender" in layout
        and "axs_hg999_applyBoundPlayerRenderGeometry(binding, playerLayoutCompleted)" in layout
        and "axs_hg999_applyPlayerControlGeometry(cellView, controlView, originalHeight);\n            // The root is now clamped" in layout,
    "首页全屏 setter 能在设置页压栈时找到当前首页 Feed": "static UIViewController *axs_hg999_homePortraitFeedController(void)" in layout and "tabController.isBottomFeedTab" in layout and "axs_hg999_findVideoFeedController(tabController, 0)" in layout and "tabController.selectedViewController" not in layout[layout.find("static UIViewController *axs_hg999_homePortraitFeedController"):layout.find("// 搜索已加载的首页视频流")],
    "HG999 子页面不复用红果私有设置 cell": "UISwitch" in page and "SSSettingTableViewCell" not in page and "self.tableView.rowHeight = 48.0" in page,
    "唯一声明头含布局刷新函数": private.count("axs_hg999_refreshVideoFeedLayout") == 1,
    "设置页包含两个独立标准开关": all(x in page for x in ["视频全屏播放", "底栏背景透明", "UISwitch", "settingSwitchChanged:", "axs_hg999_isVideoFullscreenEnabled()", "axs_hg999_isTabBarBackgroundTransparent()", "axs_hg999_setVideoFullscreenEnabled(sender.isOn)", "axs_hg999_setTabBarBackgroundTransparent(sender.isOn)"]) and "SSSettingTableViewCell" not in page,
    "没有全局视图几何 hook": not re.search(r"%hook\s+(UIView|UICollectionView|UITableView|UIViewController)\b", layout),
    "分页 Hook selector 唯一": len(re.findall(r"(?m)^%hook FQVShortVideoListViewController$", layout)) == 1 and len(re.findall(r"(?m)^%hook FQVShortVideoSectionController$", layout)) == 1 and len(re.findall(r"(?m)^%hook FQVShortVideoPlayerCellView$", layout)) == 1,
}
for name, ok in checks.items():
    print(("PASS" if ok else "FAIL"), name)
if not all(checks.values()):
    raise SystemExit(1)
