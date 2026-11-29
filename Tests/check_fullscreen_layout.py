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
    "底栏透明范围覆盖所有根标签页": all(x in style for x in ["axs_hg999_shouldClearRootTabBar", "controller.customTabBar == tabBar"]) and all(x not in style for x in ["axs_hg999_isHomeVideoFeedTab", "isBottomFeedTab", "SSVideoSeriesFeedViewController"]),
    "底栏 settle 回调不按页面类型过滤": "axs_hg999_isHomeVideoFeedTab" not in style and "settledBottomTabBarAppearanceUseVideoFeedStyle" not in style,
    "唯一 SSTabBar 样式 hook": len(re.findall(r"(?m)^%hook SSTabBar$", style)) == 1 and len(re.findall(r"applyTabBarAppearanceStyle:\(SSTabBarAppearanceStyle \*\)style", style)) == 1,
    "TabBar 样式和布局都重应用透明背景": "axs_hg999_enforceRootTabBarTransparency(self)" in style and "- (void)layoutSubviews" in style,
    "settle 生命周期调用统一透明入口": style.count("axs_hg999_enforceRootTabBarTransparency(") >= 4,
    "透明 helper 不改按钮位置/交互": all(x in style for x in ["@\"contentView\"", "SSTabBarTextButton", "button.alpha <= 0.01", "button.alpha = 1.0"]) and all(x not in style for x in ["button.hidden =", "button.frame =", "button.isUserInteractionEnabled"]),
    "背景图仅在实际包含图像时清除": "backgroundImage.image" in style and "backgroundImage.layer.contents" in style,
    "列表视口随开关扩展并可恢复": all(x in layout for x in ["boundsSize.height", "originalHeight", "collectionView.frame = frame", "invalidateLayout"]),
    "分页尺寸适配全屏 viewport": "originalSize.height = fullScreenSize.height" in layout,
    "播放器画面填满 cell 且原生控制 inset 补偿": "mediaContainer.frame = cellView.bounds" in layout and "playerView.frame = mediaContainer.bounds" in layout and "setContentInsetBottom:" in layout and "bottomInset = enabled" in layout,
    "分页后回到当前同一作品": "scrollToItemAtIndexPath:currentIndexPath" in layout,
    "关闭开关时能跨标签恢复原始分页": "activeFeedController ?:" in layout and "axs_hg999_findVideoFeedController(tabController, 0)" in layout and "CGFloat targetHeight = enabled ? boundsSize.height : originalHeight;" in layout,
    "开关分别刷新外观与内容布局": "axs_hg999_refreshVideoFeedLayout()" in setting and "axs_hg999_refreshVideoTabBarAppearance()" in setting,
    "底栏样式只改背景字段": all(x in style for x in ["backgroundColor = [UIColor clearColor]", "lightViewAlpha = 0.0", "darkViewAlpha = 0.0"]) and "textColor = nativeStyle.textColor" in style and "imageColor = nativeStyle.imageColor" in style,
    "底栏按钮 alpha 恢复为可见": "buttonAlpha = 1.0" in style and "SSTabBarTextButton" in style and "button.alpha = 1.0" in style,
    "唯一声明头含布局刷新函数": private.count("axs_hg999_refreshVideoFeedLayout") == 1,
    "页面包含两个独立功能开关": all(x in setting for x in ["视频全屏播放", "底栏背景透明", "axs_hg999_createVideoFullscreenOptionCell", "axs_hg999_createTabBarTransparencyOptionCell"]) and all(x in page for x in ["return section == 0 ? 2 : 0", "axs_hg999_createVideoFullscreenOptionCell(tableView, YES, NO)", "axs_hg999_createTabBarTransparencyOptionCell(tableView, NO, YES)"]),
    "没有全局视图几何 hook": not re.search(r"%hook\s+(UIView|UICollectionView|UITableView|UIViewController)\b", layout),
    "分页 Hook selector 唯一": len(re.findall(r"(?m)^%hook FQVShortVideoListViewController$", layout)) == 1 and len(re.findall(r"(?m)^%hook FQVShortVideoSectionController$", layout)) == 1 and len(re.findall(r"(?m)^%hook FQVShortVideoPlayerCellView$", layout)) == 1,
}
for name, ok in checks.items():
    print(("PASS" if ok else "FAIL"), name)
if not all(checks.values()):
    raise SystemExit(1)
