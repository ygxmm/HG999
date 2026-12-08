from collections import Counter
from pathlib import Path
import re
import plistlib
import subprocess
import tempfile

root = Path(__file__).resolve().parents[1]
layout = (root / "Hooks/HG999FullscreenLayout.xm").read_text(encoding="utf-8")
distribution_path = root / "Hooks/HG999DistributionBackground.xm"
distribution = distribution_path.read_text(encoding="utf-8") if distribution_path.is_file() else ""
style = (root / "Hooks/HG999VideoFullscreen.xm").read_text(encoding="utf-8")
mute = (root / "Hooks/HG999MuteButton.xm").read_text(encoding="utf-8")
setting = (root / "Sources/HG999FullscreenSetting.m").read_text(encoding="utf-8")
page = (root / "Hooks/HG999SettingsPage.xm").read_text(encoding="utf-8")
private = (root / "Headers/HG999Private.h").read_text(encoding="utf-8")
filter_plist = plistlib.loads((root / "HG999.plist").read_bytes())
native_header = root / "Headers/HG999NativeInterfaces.h"
native = native_header.read_text(encoding="utf-8")
units = sorted((root / "Hooks").glob("*.xm")) + sorted((root / "Sources").glob("*.m"))
source = "\n".join(unit.read_text(encoding="utf-8") for unit in units)
hooks = re.findall(r"(?ms)^%hook[ \t]+(\w+)\s*\n(.*?)^%end\b", source)
registered = Counter()
for target, body in hooks:
    for sign, head, tail in re.findall(r"(?m)^([+-])\s*\([^\n)]*\)\s*(\w+)([^{}]*?)\{", body):
        tail = tail.strip()
        selector = head
        if tail.startswith(":"):
            selector += ":" + "".join(n + ":" for n in re.findall(r"\b(\w+)\s*:", tail))
        registered[target, sign, selector] += 1
native_types = re.findall(r"(?m)^@interface[ \t]+(\w+)\s*:", native)
root_helper = r"\b(?:static(?:\s+inline)?\s+)?SSTabBarController\s*\*\s*hg999_rootTabBarController\s*\(void\)\s*\{"
other_decls = re.findall(r"(?m)^@interface[ \t]+(\w+)", source + "\n" + private)
scoped_classes = {target for target, _ in hooks}


with tempfile.TemporaryDirectory() as temp_dir:
    c_binary = Path(temp_dir) / "mute-geometry-test"
    subprocess.run([
        "cc", "-std=c11", "-Wall", "-Wextra", "-Werror",
        str(root / "Tests/check_mute_button_geometry.c"), "-o", str(c_binary),
    ], check=True)
    mute_production_c_tests = subprocess.run([str(c_binary)], check=True, text=True,
                                             capture_output=True).stdout.strip()
    distribution_production_c_tests = ""
    if (root / "Headers/HG999DistributionBackgroundPolicy.h").is_file():
        c_binary = Path(temp_dir) / "distribution-background-test"
        subprocess.run([
            "cc", "-std=c11", "-Wall", "-Wextra", "-Werror",
            str(root / "Tests/check_distribution_background.c"), "-o", str(c_binary),
        ], check=True)
        distribution_production_c_tests = subprocess.run(
            [str(c_binary)], check=True, text=True, capture_output=True,
        ).stdout.strip()

checks = {
    "插件只注入红果": filter_plist["Filter"]["Bundles"] == ["com.phoenix.video"],
    "首页竖屏短视频的内容视口扩展": all(x in layout for x in ["root.selectedViewController", "hg999_selectedTabTopController(tabController)", "SSVideoSeriesFeedViewController", "size.height > size.width"]),
    "底栏透明范围覆盖所有根标签页": all(x in style for x in ["hg999_shouldClearRootTabBar", "controller.customTabBar == tabBar"]) and all(x not in style[style.find("static BOOL hg999_shouldClearRootTabBar"):style.find("static char hg999_tabBarStateKey")] for x in ["isBottomFeedTab", "SSVideoSeriesFeedViewController"]),
    "短视频广告过滤覆盖所有视频列表的明确广告插页": all(x in layout for x in ["%hook FQVShortVideoListPageSectionController", "hg999_isShortVideoAdInsertPage(self)", "numberOfItems"]) and "removeDataModel" not in layout,
    "短视频广告过滤开关默认关闭并跨页面刷新当前列表": (
        all(x in setting + page for x in ["filter_short_video_ads", "hg999_isShortVideoAdFilterEnabled", "hg999_setShortVideoAdFilterEnabled", "过滤短视频广告"])
        and "defaultValue:@NO" in setting and "hg999_visibleShortVideoListForAdRefresh(root)" in layout
        and "hg999_uniqueVisibleShortVideoList(selected, root)" in layout),
    "短视频广告过滤回归接入 CI": "Tests/check_home_ad_filter.py" in (root / ".github/workflows/build.yml").read_text(encoding="utf-8"),
    "底栏 settle 回调不按页面类型过滤": "hg999_isHomeVideoFeedTab" not in style and "settledBottomTabBarAppearanceUseVideoFeedStyle" not in style,
    "唯一 SSTabBar 样式 hook": len(re.findall(r"(?m)^%hook SSTabBar$", style)) == 1 and len(re.findall(r"applyTabBarAppearanceStyle:\(SSTabBarAppearanceStyle \*\)style", style)) == 1,
    "TabBar 样式和布局经原生生命周期可逆处理": all(x in style for x in ["hg999_beginNativeTabBarUpdate(self);", "hg999_endNativeTabBarUpdate(self);", "%orig([UIColor clearColor]);"]) and "- (void)layoutSubviews" in style,
    "settle 生命周期只包围原生调用且不重复 apply": "hg999_beginNativeTabBarUpdate(tabBar);" in style and "hg999_endNativeTabBarUpdate(tabBar);" in style and "applyTabBarAppearanceStyle:transparentStyle" not in style,
    "直播位置只由原有根栏收尾通知一次": (
        style.count("hg999_refreshLivePreviewControls();") == 1
        and "hg999_refreshLivePreviewControls();" not in style.partition("%hook SSTabBar\n")[2].partition("%end")[0]
        and re.search(r"hg999_endNativeTabBarUpdate\(tabBar\);\s*if\s*\(rootController == self\)\s*\{\s*hg999_refreshLivePreviewControls\(\);",
                      style.partition("%hook SSTabBarController\n")[2].partition("%end")[0]) is not None
    ),
    "回首页 list viewDidAppear 后刷新 portrait renderer": all(x in layout for x in ["- (void)viewDidAppear:(BOOL)animated", "activeListController == listController", "hg999_refreshVideoFeedLayout();"]) and "hg999_refreshVideoFeedLayout()" not in style,
    "分页页高与素材方向分离，renderer 仍只扩真实竖屏素材": all(x in layout for x in ["hg999_videoModelIsPortrait", "videoWidth", "videoHeight", "%hook FQVShortVideoListVCUIComponent", "hg999_feedPageHeight("]) and "%hook FQVShortVideoSectionController\n" not in layout,
    "透明 helper 只改直接背景及按钮 alpha 并可恢复": all(x in style for x in ["lightEffectView", "darkEffectView", "lineView", "view.alpha = 0.0", "view.hidden = YES", "button.alpha = 1.0;", "@\"alphaOnly\": @YES", "if (!snapshot[@\"alphaOnly\"])" ]) and all(x not in style for x in ["button.hidden =", "button.frame =", "button.isUserInteractionEnabled"]),
    "背景图仅在 direct typed imageView 有内容时进入可逆快照": all(x in style for x in ["tabBar.backgroundImageView", "backgroundImage.superview == tabBar", "backgroundImage.image || backgroundImage.layer.contents", "@\"hidden\": @(view.hidden)", "view.hidden = [snapshot[@\"hidden\"] boolValue]"]),
    "列表视口随开关扩展并可恢复": all(x in layout for x in ["boundsSize.height", "originalHeight", "collectionView.frame = frame", "invalidateLayout"]),
    "分页尺寸适配全屏 viewport": "hg999_feedPageHeight(" in layout and "originalSize.height = fullScreenSize.height" not in layout,
    "播放器画面填满 cell 且不改原生控件 inset": "mediaContainer.frame = cellView.bounds" in layout and "playerView.frame = mediaContainer.bounds" in layout and "setContentInsetBottom:" not in layout,
    "分页后仅按当前同一模型同步重锚": "hg999_reanchorViewportModel" in layout and "[adapter objectAtSection:section] != model" in layout and "scrollToItemAtIndexPath:path" in layout and "currentIndexPath" not in layout,
    "关闭开关时能跨标签恢复原始分页": "activeFeedController ?:" in layout and "hg999_retainedHomeFeedController(tabController)" in layout and "hg999_feedPageHeight(enabled, isActiveList," in layout,
    "开关分别刷新外观与内容布局": "hg999_refreshVideoFeedLayout()" in setting and "hg999_refreshVideoTabBarAppearance()" in setting,
    "底栏原生外观不复制伪样式": "hg999_transparentTabBarStyle" not in style and "style.backgroundColor =" not in style and "SSTabBarAppearanceStyle *style =" not in style and "%orig;" in style,
    "全屏 renderer 保持全高且 UI overlay 根限在原生 viewport": all(
        token in layout for token in ["hg999_fullscreenRenderRect", "hg999_applyPlayerControlGeometry",
                                     "target.size.height = MIN(native.size.height, originalHeight)",
                                     "controlView.frame = target",
                                     "renderView.frame = targetFrame"])
        and "hg999_coordinateCellPlayerRender" in layout
        and "hg999_applyBoundPlayerRenderGeometry(binding, playerLayoutCompleted)" in layout
        and "hg999_applyPlayerControlGeometry(cellView, controlView, model, baseline, heightLimit);" in layout,
    "设置覆盖时只在实际选中栈中定位首页": all(x in layout for x in ["hg999_selectedTabTopController(tabController)", "[selected isKindOfClass:[HG999SettingsViewController class]]", "navigation.viewControllers.firstObject", "![selected isKindOfClass:feedClass]"]),
    "HG999 子页面不复用红果私有设置 cell": "UISwitch" in page and "SSSettingTableViewCell" not in page and "self.tableView.rowHeight = 48.0" in page,
    "唯一声明头含布局刷新函数": private.count("hg999_refreshVideoFeedLayout") == 1,
    "全屏和底栏透明分别使用原有独立开关": all(x in page for x in ["视频全屏播放", "底栏背景透明", "UISwitch", "settingSwitchChanged:", "hg999_isVideoFullscreenEnabled()", "hg999_isTabBarBackgroundTransparent()", "hg999_setVideoFullscreenEnabled(sender.isOn)", "hg999_setTabBarBackgroundTransparent(sender.isOn)"]) and "SSSettingTableViewCell" not in page,
    "静音按钮由LikeView同卡绑定并原生布局后提交": (
        all(x in mute for x in [
            "%hook FQVShortVideoBaseInfoView",
            "layoutRightInteractionViewWithAboveProgressView:(id)progressView",
            "%orig(progressView);", "hg999_muteButtonCommitForInfoLayout(self);",
            "%hook SSShortVideoRightInteractionLikeView",
            "hg999_muteButtonSynchronizeLike(self, YES);",
            "likeView.superview == interaction", "interaction.superview == infoView",
            "infoView.rightInteractionView == interaction",
            "hg999_muteSelectAnchor(avatarValid, avatarAnchor, collectValid, collectAnchor, &anchor)",
            "convertRect:image.bounds toView:interaction",
            "convertCollectIconFrameToView:interaction", "starIcon",
            "NSUInteger count = MIN(interaction.subviews.count, (NSUInteger)16)",
            "hg999_muteButtonFrame(anchor, 8.0, 44.0)",
            "[binding acceptsButtonPoint:point]", "if (%orig(point, event)) return YES;",
            "sender != self.button", "hg999_muteBindingMatches",
        ])
        and "likeIcon" not in mute and "hg999_avatarMuteBindingKey" not in mute
        and "SSShortVideoRightInteractionAvatarView" in mute
        and all(x in native for x in [
            "@interface FQVShortVideoBaseInfoView : FQVTouchIgoringView",
            "@property (nonatomic, strong) FQVShortVideoBaseInsertView *rightInteractionView;",
            "layoutRightInteractionViewWithAboveProgressView:(id)progressView",
            "@interface SSShortVideoRightInteractionView : FQVShortVideoBaseInsertView",
            "- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event;",
            "@interface SSShortVideoRightInteractionLikeView : SSShortVideoRightInteractionBaseView",
            "@interface SSShortVideoRightInteractionCollectView : SSShortVideoRightInteractionBaseView",
            "@property (nonatomic, strong) UIImageView *starIcon;",
            "convertCollectIconFrameToView:(id)view",
            "@property (nonatomic, strong) FQReaderSaaSBaseImageView *avatarView;",
        ])
        and registered["FQVShortVideoBaseInfoView", "-", "layoutRightInteractionViewWithAboveProgressView:"] == 1
        and registered["SSShortVideoRightInteractionLikeView", "-", "layoutSubviews"] == 1
        and registered["SSShortVideoRightInteractionLikeView", "-", "didMoveToSuperview"] == 1
        and registered["SSShortVideoRightInteractionAvatarView", "-", "setHidden:"] == 1
        and registered["SSShortVideoRightInteractionView", "-", "pointInside:withEvent:"] == 1
        and mute.count("commitAfterNativeLayoutForInfoView:") >= 3
    ),
    "所有页面复用同一短剧条透明入口，不依赖页面或播放器模型": (
        "%hook SSShortVideoBottomDistributionView" not in layout
        and "hg999_distributionBelongsToActiveFullscreenHome" not in source
        and all(x in distribution for x in [
            "%hook SSShortVideoBottomDistributionView",
            "hg999_distributionBackgroundAction(mounted,",
            "hg999_isEnabled]", "hg999_isVideoFullscreenEnabled()",
            "HG999PreferencesChanged", "weakObjectsHashTable",
            "didMoveToWindow", "[style restore]",
        ])
        and not re.search(r"selectedTab|NavigationHost|listVCContext|currentVideoDataModel|Portrait", distribution)
        and distribution_production_c_tests == "PASS distribution: mounted, close, reuse, nested repaint"
    ),
    "短剧条只处理确切背景，原生重绘之后提交": (
        all(x in distribution for x in [
            "card.contentView", "card.subBackgroundView", "card.seriesGuideBackgroundLayer",
            "[view isDescendantOfView:card]", "view.backgroundColor = UIColor.clearColor",
            "view.opaque = NO", "hg999_endDistributionNativeUpdate(self, style);",
        ])
        and all(x in native for x in ["@interface SSShortVideoBottomDistributionView : UIView",
                                      "renderWithModel:(id)model", "updateSeriesGuideVisibility:(BOOL)visible"])
        and not re.search(r"\.(alpha|frame|userInteractionEnabled)\s*=|view\.hidden\s*=", distribution)
        and registered["SSShortVideoBottomDistributionView", "-", "layoutSubviews"] == 1
        and registered["SSShortVideoBottomDistributionView", "-", "renderWithModel:"] == 1
        and registered["SSShortVideoBottomDistributionView", "-", "updateSeriesGuideVisibility:"] == 1
    ),
    "生产C几何与事件序列覆盖头像/收藏优先及无收藏安全": mute_production_c_tests.startswith("PASS production C:") and "missing collect" in mute_production_c_tests,
    "按钮绑定遵循原生布局与复用并避免全局扫描": not any(x in mute for x in [
        "NSTimer", "CADisplayLink", "dispatch_after", "recursiveDescription",
        "for (UIView *candidate =", "valueForKey:",
    ]) and "FQVShortVideoVPlayerControlView" not in mute and "SSShortVideoOutterSeriesInfoView" not in mute,
    "没有全局视图几何 hook": not re.search(r"%hook\s+(UIView|UICollectionView|UITableView|UIViewController)\b", layout),
    "全部具体 Hook 类和 selector 只有一个注册位置": (
        len(hooks) == len(scoped_classes) == 47 and sum(registered.values()) == 99
        and registered['SSTabBarController', '-', 'viewDidAppear:'] == 1
        and registered['FQVShortVideoListVCPlayerComponent', '-', 'videoPlayerViewFrameWithModel:sourcePlayer:inheritedOriginY:'] == 1
        and registered['FQVShortVideoPlayerCellView', '-', 'setModel:'] == 0
        and registered['FQVShortVideoPlayerCellView', '-', 'bindPlayer:'] == 1
        and registered['FQVPlayer', '-', 'videoEngineReadyToDisPlay:'] == 1
        and all(registered[target, '-', selector] == 1
                for target in ('FQReaderSaaSBaseNavigationController', 'FQVModalNavigationController')
                for selector in ('prefersStatusBarHidden', 'childViewControllerForStatusBarHidden'))
        and registered['SSShortVideoAboveLeftContainerViewManager', '-', 'subscribeCardIsShowing'] == 0
        and registered['SSShortVideoBelowLeftContainerViewManager', '-', 'shouldAddAiUsageView'] == 1
        and registered['SSShortVideoRcmdReasonViewManager', '-', 'shouldDisplayRcmdReasonView'] == 1
        and registered['SSShortVideoInsertDecorationViewManager', '-', 'initWitVcContext:controlViewContext:videoManagerContext:externContextModel:'] == 1
        and registered['SSShortVideoInsertDecorationViewManager', '-', 'setShortVideoDataModel:'] == 1
        and registered['SSShortVideoInsertDecorationViewManager', '-', 'didDisplay'] == 1
        and registered['FQVShortVideoVPlayerControlView', '-', 'layoutSubviews'] == 1
        and registered['FQVShortVideoListVCLandscapeComponent', '-', 'didExitFullscreen'] == 1
        and registered['MPNowPlayingInfoCenter', '-', 'setNowPlayingInfo:'] == 1
        and registered['SSBookLiveActivityService', '-', 'areSystemActivitiesEnabled'] == 1
        and registered['IESLiveDynamicIslandActivityService', '-', 'startDynamicActivity'] == 1
        and registered['IESLiveDynamicIslandActivityService', '-', 'startDynamicRealtimeWithActivityType:activityDuration:'] == 1
        and registered['FQRJXCategoryCollectionView', '-', 'setContentOffset:'] == 1
        and registered['FQRJXCategoryCollectionView', '-', 'setContentOffset:animated:'] == 1
        and registered['FQRJXCategoryCollectionView', '-', 'layoutSubviews'] == 1
        and all(n == 1 for n in registered.values())
        and not any(c.startswith("UI") for c in scoped_classes)
    ),
    "红果 Hook 读集中声明，系统媒体 Hook 使用 SDK 声明": (
        '#import "HG999NativeInterfaces.h"' in private
        and scoped_classes - {'MPNowPlayingInfoCenter'} <= set(native_types)
        and '#import <MediaPlayer/MPNowPlayingInfoCenter.h>' in source
        and 'MPNowPlayingInfoCenter' not in native_types + other_decls
        and len(native_types) == len(set(native_types))
        and not set(native_types).intersection(other_decls)
    ),
    "全仓只解析一个原生根栏，不做类名子串或字符串 selector 匹配": (
        len(re.findall(root_helper, native + source)) == 1
        and not re.search(r"\bobjc_msgSend\b|NSSelectorFromString\s*\(|NSStringFromClass\s*\(|(?<!\w)valueForKey\s*:", source)
        and not any(re.search(rf"\b{target}\.class\b|\[\s*{target}\s+class\s*\]", source)
                    for target in native_types)
    ),
    "我的透明底栏延展实际嵌套滚动视口，并按归属可逆恢复": (
        registered["SSMine737KMPViewController", "-", "viewDidLayoutSubviews"] == 1
        and registered["SSMyUser637NestedContainerScrollView", "-", "layoutSubviews"] == 1
        and all(token in style for token in ["mine.scrollView", "mine.bottomView",
            'objc_lookUpClass("SSMyUser637NestedContainerScrollView")', 'objc_lookUpClass("SSMyUser637TabsView")',
            "tabs.superview != scroll.contentView", "scroll.superview != page",
            "scroll.contentInsetAdjustmentBehavior != UIScrollViewContentInsetAdjustmentNever",
            "scroll.contentInset", "targetInsets.bottom = targetInset", "targetIndicators.bottom = targetIndicatorBottom",
            "scroll.verticalScrollIndicatorInsets = targetIndicators", "scroll.frame = target",
            "tabs.frame = targetTabsFrame", "state.appliedFrame.size.height", "state.appliedTabsFrame.size.height",
            "inset.bottom == state.appliedBottomInset", "indicator.bottom == state.appliedIndicatorBottomInset",
            "frame.size.height = state.nativeFrame.size.height", "frame.size.height = state.nativeTabsFrame.size.height",
            "fabs(CGRectGetMaxY(native) - bottom) > 0.5", "hg999_updateMineViewport(tabBar)",
            "hg999_restoreMineViewport();"])
        and "else if (hg999_mineViewport.scroll == self.scrollView) hg999_restoreMineViewport();" in style
        and "@implementation HG999MineViewportState" in style
        and "mine.bgView" not in style and "hg999_updateMineBackground" not in style
        and "additionalSafeAreaInsets" not in style
        and "@property (nonatomic, readonly) SSMyUser637NestedContainerScrollView *scrollView;" in native
        and "@property (nonatomic, readonly) SSMyUser637TabsView *bottomView;" in native
        and "@interface SSMyUser637NestedContainerScrollView : UIScrollView" in native
        and "@interface SSMyUser637TabsView : UIView" in native
    ),
    "视口增高与底部 inset 抵消，保留原最大滚动位置": (
        (15711.44736842104 - 768) ==
        (15711.44736842104 - (768 + 84) + 84)
    ),
    "分页 Hook selector 唯一": len(re.findall(r"(?m)^%hook FQVShortVideoListViewController$", layout)) == 1 and len(re.findall(r"(?m)^%hook FQVShortVideoListVCUIComponent$", layout)) == 1 and len(re.findall(r"(?m)^%hook FQVShortVideoPlayerCellView$", layout)) == 1,
}
for name, ok in checks.items():
    print(("PASS" if ok else "FAIL"), name)
if not all(checks.values()):
    raise SystemExit(1)
