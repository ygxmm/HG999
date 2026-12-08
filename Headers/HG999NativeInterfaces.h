#pragma once

#import <UIKit/UIKit.h>
#import <objc/runtime.h>

// 仅收录 Eggplant 7.4.7.32 中 HG999 实际使用的接口。通过运行时取类，
// 不把完整 class dump 或红果私有类链接进产物。

// 设置
@interface FQReaderSaaSBaseViewController : UIViewController
- (void)setTitle:(NSString *)title;
@end

@interface FQReaderSaaSBaseTableViewController : FQReaderSaaSBaseViewController <UITableViewDataSource, UITableViewDelegate>
@property (nonatomic, strong) UITableView *tableView;
- (instancetype)initWithStyle:(UITableViewStyle)style;
@end

@interface SSSettingViewController : FQReaderSaaSBaseTableViewController
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView;
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section;
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath;
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)indexPath;
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section;
- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section;
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section;
- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section;
@end

@interface SSMaterialSwitch : UIControl
@property (nonatomic, assign) BOOL on;
- (void)setOn:(BOOL)on animated:(BOOL)animated;
@end

@interface FQReaderSaaSBaseTableViewCell : UITableViewCell
@end

@interface SSSettingTableViewCell : FQReaderSaaSBaseTableViewCell
@property (nonatomic, strong) SSMaterialSwitch *rightSwitch;
@property (nonatomic, copy) id callback;
@property (nonatomic, copy) id switchChangedCallback;
@property (nonatomic, copy) NSString *titleStr;
@property (nonatomic, assign) BOOL shouldShowRightArrow;
@property (nonatomic, assign) BOOL shouldShowRightSwitch;
@property (nonatomic, assign) BOOL rightSwitchOn;
@property (nonatomic, assign) BOOL rightSwitchInteractionEnabled;
@property (nonatomic, assign) BOOL shouldShowTopCorner;
@property (nonatomic, assign) BOOL shouldShowBottomCorner;
@end

@interface SSMyUser637NestedContainerScrollView : UIScrollView
@property (nonatomic, strong) UIView *contentView;
@end

@interface SSMyUser637TabsView : UIView
@end

@interface SSMine737KMPViewController : FQReaderSaaSBaseViewController
@property (nonatomic, readonly) SSMyUser637NestedContainerScrollView *scrollView;
@property (nonatomic, readonly) SSMyUser637TabsView *bottomView;
@end

// 根导航及标签栏
@interface FQReaderSaaSBaseNavigationController : UINavigationController
- (UIViewController *)childViewControllerForStatusBarStyle;
- (UIViewController *)childViewControllerForStatusBarHidden;
@end

@interface FQVModalNavigationController : UINavigationController
- (UIViewController *)childViewControllerForStatusBarHidden;
@end

@interface SSTabBarAppearanceStyle : NSObject
@property (nonatomic, assign) double ratio;
@property (nonatomic, assign) BOOL darkMode;
@property (nonatomic, assign) long long foregroundStyle;
@property (nonatomic, strong) UIColor *backgroundColor;
@property (nonatomic, strong) UIColor *textColor;
@property (nonatomic, strong) UIColor *selectedTextColor;
@property (nonatomic, strong) UIColor *imageColor;
@property (nonatomic, strong) UIColor *selectedImageColor;
@property (nonatomic, assign) double lightViewAlpha;
@property (nonatomic, assign) double darkViewAlpha;
@property (nonatomic, assign) double buttonAlpha;
@end

// Eggplant 7.4.7.32 SSTabBarButtonItemProtocol 的实际使用子集。
@protocol SSTabBarButtonItemProtocol <NSObject>
- (int)type;
- (NSString *)title;
- (UIControl *)tabBarButton;
@end

@interface SSTabBar : UIView
@property (nonatomic, copy) NSArray<id<SSTabBarButtonItemProtocol>> *items;
@property (nonatomic, copy) NSArray<UIControl *> *tabBarButtons;
@property (nonatomic, strong) SSTabBarAppearanceStyle *appearanceStyle;
@property (nonatomic, strong) UIView *contentView;
@property (nonatomic, strong) UIView *lineView;
@property (nonatomic, strong) UIVisualEffectView *lightEffectView;
@property (nonatomic, strong) UIVisualEffectView *darkEffectView;
@property (nonatomic, strong) UIImageView *backgroundImageView;
- (void)applyTabBarAppearanceStyle:(SSTabBarAppearanceStyle *)style
                 refreshForeground:(BOOL)refreshForeground
                     refreshImages:(BOOL)refreshImages;
@end

@interface SSTabBarTextButton : UIControl
@end

@interface CYLTabBarController : UITabBarController
@end

@interface SSTabBarController : CYLTabBarController
- (void)viewDidAppear:(BOOL)animated;
@property (nonatomic, strong) SSTabBar *customTabBar;
@property (nonatomic, assign) BOOL settledBottomTabBarAppearanceUseVideoFeedStyle;
@property (nonatomic, weak) id settledBottomTabBarAppearanceTabModel;
@property (nonatomic, weak) UIViewController *settledBottomTabBarAppearanceSourceViewController;
- (BOOL)isBottomFeedTab;
- (void)invalidateSettledBottomTabBarAppearanceCache;
- (void)resetCurrentBottomTabBackgroundColor;
- (void)settleBottomTabBarAppearanceWithTabModel:(id)tabModel
                             useVideoFeedStyle:(BOOL)useVideoFeedStyle
                           sourceViewController:(id)viewController;
@end

@interface SSNavigationManager : NSObject
+ (SSTabBarController *)getRootTabBarController;
@end

static inline SSTabBarController *hg999_rootTabBarController(void) {
    Class manager = objc_lookUpClass("SSNavigationManager");
    return [manager respondsToSelector:@selector(getRootTabBarController)]
        ? [manager getRootTabBarController] : nil;
}

// 短视频播放与装饰
@class CAGradientLayer;
@class FQVShortVideoListViewController;
@class FQVShortVideoDataModel;
@class FQVShortVideoListVCScrollComponent;
@class FQVShortVideoListVCUIComponent;
@protocol FQVShortVideoListVCContext;

// 短视频右侧原生互动栏与头像锚点（Eggplant Debug class dump）。
@interface FQVTouchIgoringView : UIView
@end

@interface FQVShortVideoBaseInsertView : FQVTouchIgoringView
@end

@interface FQVShortVideoBaseInfoView : FQVTouchIgoringView
@property (nonatomic, strong) FQVShortVideoBaseInsertView *rightInteractionView;
- (void)layoutRightInteractionViewWithAboveProgressView:(id)progressView;
@end

@interface SSShortVideoRightInteractionView : FQVShortVideoBaseInsertView
@property (nonatomic, assign) UIEdgeInsets hitTestEdgeInsets;
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event;
@end

@interface SSShortVideoRightInteractionBaseView : UIView
@end

@interface SSShortVideoRightInteractionLikeView : SSShortVideoRightInteractionBaseView
@property (nonatomic, strong) UIImageView *likeIcon;
- (CGRect)convertLikeIconFrameToView:(id)view;
@end

@interface SSShortVideoRightInteractionCollectView : SSShortVideoRightInteractionBaseView
@property (nonatomic, strong) UIImageView *starIcon;
- (CGRect)convertCollectIconFrameToView:(id)view;
@end

@class FQReaderSaaSBaseImageView;

@interface SSShortVideoRightInteractionAvatarView : SSShortVideoRightInteractionBaseView
@property (nonatomic, strong) FQReaderSaaSBaseImageView *avatarView;
@end

@interface FQVShortVideoGradientLayerView : UIView
@property (nonatomic, readonly, strong) CAGradientLayer *gradientLayer;
@end

@interface FQVShortVideoVPlayerBaseControlView : UIView
@end

@interface FQVShortVideoVPlayerControlView : FQVShortVideoVPlayerBaseControlView
@property (nonatomic, strong) FQVShortVideoDataModel *videoDataModel;
@property (nonatomic, weak) id<FQVShortVideoListVCContext> listVCContext;
@property (nonatomic, strong) FQVShortVideoGradientLayerView *bottomGradientView;
@end

@interface FQVPlayer : UIView
@property (nonatomic, readonly, strong) UIView *playerView;
@property (nonatomic, strong) UIView *playerViewContainerView;
@property (nonatomic, assign) CGRect playerViewFrame;
@property (nonatomic, assign) CGRect containerViewFrame;
- (void)updatePlayerLayout;
@end

@interface SSShortVideoDistributionContentBaseView : UIView
@end

@interface SSShortVideoBottomDistributionView : UIView
@property (nonatomic, readonly, strong) SSShortVideoDistributionContentBaseView *contentView;
@property (nonatomic, strong) CALayer *seriesGuideBackgroundLayer;
@property (nonatomic, strong) UIView *subBackgroundView;
- (void)renderWithModel:(id)model;
- (void)updateSeriesGuideVisibility:(BOOL)visible;
@end

@interface FQVShortVideoCellView : UIView
@end

@interface FQVShortVideoPlayerCellView : FQVShortVideoCellView
@property (nonatomic, strong) FQVPlayer *vPlayer;
@property (nonatomic, strong) FQVShortVideoVPlayerControlView *vPlayerControlView;
@property (nonatomic, strong) UIView *playerSuperView;
@property (nonatomic, strong) FQVShortVideoDataModel *model;
@property (nonatomic, weak) id<FQVShortVideoListVCContext> listVCContext;
// 7.4.7.32 原始方法表与 PID8732 实际派发确认：v24@0:8@16。
- (void)bindPlayer:(FQVPlayer *)player;
@property (nonatomic, strong) UIImageView *leftBottomCorRadiusImageView;
@property (nonatomic, strong) UIImageView *rightBottomCorRadiusImageView;
@end

@interface FQRJXCategoryListContainerView : UIView
- (UIViewController *)currentSelectedListViewController;
@end

// 两种同版原生栏目模型均实现该协议，不能以某个具体模型类限制跨设备栏目。
@protocol SSBookStoreTabModelProtocol <NSObject>
@property (nonatomic, readonly) int tabType;
@property (nonatomic, readonly, copy) NSString *title;
@end

@interface SSBookStoreTabModel : NSObject <SSBookStoreTabModelProtocol>
@property (nonatomic, readonly) int tabType;
@property (nonatomic, readonly, copy) NSString *title;
@end

@interface FQRJXCategoryCollectionView : UICollectionView
@end

@interface FQRJXCategoryBaseView : UIView
@property (nonatomic, readonly) FQRJXCategoryCollectionView *collectionView;
@property (nonatomic, readonly) long long selectedIndex;
- (double)getCellWidthAtIndex:(long long)index;
- (double)getContentEdgeInsetLeft;
- (double)getContentEdgeInsetRight;
- (double)cellSpacing;
- (void)refreshState;
@end

@interface FQRJXCategoryIndicatorView : FQRJXCategoryBaseView
@property (nonatomic, readonly, copy) NSArray<UIView *> *indicators;
@end

@interface FQRJXCategoryTitleCellModel : NSObject
@property (nonatomic, strong) id item;
@end

@interface FQRJXCategoryTitleView : FQRJXCategoryIndicatorView
@property (nonatomic, readonly, copy) NSArray *items;
@end

@interface SSHGBookStoreCategoryTitleView : FQRJXCategoryTitleView
@property (nonatomic, readonly, copy) NSArray *cellModels;
- (double)preferredCellWidthAtIndex:(long long)index;
- (CGRect)adjustCellFrameForExpandableRightIcon:(CGRect)frame atIndex:(long long)index;
- (CGRect)getTargetCellFrame:(long long)index;
- (CGRect)getTargetSelectedCellFrame:(long long)index selectedType:(unsigned long long)type;
- (void)refreshState;
@end

@interface SSVideoSeriesFeedHeaderView : UIView
@property (nonatomic, readonly) UIView *tabContainer;
@end

@interface SSVideoSeriesFeedViewController : FQReaderSaaSBaseViewController
@property (nonatomic, strong) FQRJXCategoryListContainerView *containerView;
@property (nonatomic, readonly) SSVideoSeriesFeedHeaderView *headerView;
@property (nonatomic, readonly) SSHGBookStoreCategoryTitleView *simpleTabView;
@property (nonatomic, readonly, copy) NSArray<id<SSBookStoreTabModelProtocol>> *tabModels;
@end

@protocol FQVShortVideoListViewControllerProtocol;
@interface SSVideoFeedContainerViewController : FQReaderSaaSBaseViewController
@property (nonatomic, strong) UIViewController<FQVShortVideoListViewControllerProtocol> *listViewController;
@end

@class FQVShortVideoListVCPlayerComponent;
@class FQVShortVideoListPlayerPlaceholderComponent;
@class FQVShortVideoPlayerPlaceholderContext;

@interface FQVShortVideoListPlayer : NSObject
@property (nonatomic, strong) FQVShortVideoListVCPlayerComponent *playerComponent;
@property (nonatomic, strong) FQVShortVideoListPlayerPlaceholderComponent *playerPlaceholderComponent;
@property (nonatomic, readonly, strong) UICollectionView *collectionView;
@property (nonatomic, strong) FQVShortVideoListVCScrollComponent *scrollComponent;
@property (nonatomic, strong) FQVShortVideoListVCUIComponent *uiComponent;
@property (nonatomic, weak) id uiContext;
@property (nonatomic, weak) FQVShortVideoListViewController *viewController;
@property (nonatomic, strong) FQVShortVideoDataModel *currentVideoDataModel;
- (BOOL)isFullScreen;
@end

@interface FQVBaseViewController : UIViewController
@end

@interface FQVShortVideoListViewController : FQVBaseViewController
@property (nonatomic, strong) FQVShortVideoListPlayer *listPlayer;
@end

@interface FQVShortVideoListVCComponent : NSObject
@property (nonatomic, weak) id<FQVShortVideoListVCContext> listVCContext;
@end

// 7.4.7.32 原始头及 PID11191 实际派发；仅声明本次使用的占位画布入口。
@interface FQVShortVideoListVCPlayerComponent : FQVShortVideoListVCComponent
- (CGRect)videoPlayerViewFrameWithModel:(id)model sourcePlayer:(id)player inheritedOriginY:(id)originY;
@end

@interface FQVShortVideoPlayerPlaceholderContext : NSObject
@property (nonatomic, strong) FQVPlayer *placeholderPlayer;
@property (nonatomic, strong) FQVShortVideoDataModel *placeholderVideoDataModel;
@property (nonatomic, assign) BOOL invalidated;
@property (nonatomic, assign) BOOL didFinish;
@end

@interface FQVShortVideoListPlayerPlaceholderComponent : FQVShortVideoListVCComponent
@property (nonatomic, strong) FQVShortVideoPlayerPlaceholderContext *placeholderContext;
@end

@interface FQVShortVideoListVCLandscapeComponent : FQVShortVideoListVCComponent
- (void)didExitFullscreen;
@end

@interface FQVShortVideoListVCUIComponent : FQVShortVideoListVCComponent
@property (nonatomic, assign) CGSize portraitVideoSize;
- (CGSize)videoSize;
- (FQVShortVideoListViewController *)viewController;
@end

// 红果短视频 Now Playing 与实时活动服务使用的接口。
@protocol FQVNowPlayingInfoPlayerProtocol;
@interface FQVNowPlayingInfoCenter : NSObject
@property (nonatomic, weak) id<FQVNowPlayingInfoPlayerProtocol> playingPlayer;
+ (instancetype)defaultCenter;
- (void)refreshNowPlayingInfo;
@end

@interface HTSService : NSObject
@end

@interface SSService : HTSService
@end

@interface SSBookLiveActivityService : SSService
- (BOOL)areSystemActivitiesEnabled;
- (void)endAllActivitiesAsync;
@end

@interface SSLiveActivityWrapper : NSObject
+ (void)endAllActivities;
@end

@interface IESLiveGeneralBaseService : NSObject
@end

@interface IESLiveDynamicIslandActivityService : IESLiveGeneralBaseService
- (void)startDynamicActivity;
- (void)startDynamicRealtimeWithActivityType:(long long)activityType activityDuration:(id)duration;
- (void)endDynamicActivityAll;
@end

@interface FQVPlayerVideoInfo : NSObject
@property (nonatomic, assign) double videoWidth;
@property (nonatomic, assign) double videoHeight;
@end

@interface FQVShortVideoBaseModel : NSObject
@end

@interface FQVShortVideoModel : FQVShortVideoBaseModel
@property (nonatomic, assign) double videoWidth;
@property (nonatomic, assign) double videoHeight;
@end

@class SSShortVideoRcmdReasonModel;
@interface FQVShortVideoListVCDataModel : NSObject
@property (nonatomic, strong) SSShortVideoRcmdReasonModel *rcmdReasonModel;
@end

@interface FQVShortVideoDataModel : FQVShortVideoListVCDataModel
@property (nonatomic, copy) NSString *videoId;
@property (nonatomic, strong) FQVPlayerVideoInfo *videoInfo;
@property (nonatomic, strong) FQVShortVideoModel *shortVideoModel;
@property (nonatomic, weak) FQVShortVideoPlayerCellView *cellView;
- (BOOL)isEpisodeModel;
@end

@interface TTVideoEngine : NSObject
- (long long)getVideoWidth;
- (long long)getVideoHeight;
- (BOOL)muted;
- (void)setMuted:(BOOL)muted;
- (void)prepareToPlay;
- (void)play;
@end

@interface FQVPlayer (HG999VideoEngine)
- (TTVideoEngine *)videoEngine;
// 7.4.7.32 运行时确认的原生可显示回调，类型编码 v24@0:8@16。
- (void)videoEngineReadyToDisPlay:(TTVideoEngine *)engine;
@end

@interface FQVShortVideoCell : UICollectionViewCell
@property (nonatomic, strong) FQVShortVideoDataModel *model;
@end

@class SSShortVideoInsertModel;
@class FQVShortVideoListPageModel;
@class BDADShortVideoAdMaterielData;
@protocol IGListCollectionContext;
@protocol IGListAdapterDataSource;

@interface IGListAdapter : NSObject <UICollectionViewDataSource>
@property (nonatomic, weak) UIViewController *viewController;
@property (nonatomic, weak) UICollectionView *collectionView;
@property (nonatomic, weak) id<IGListAdapterDataSource> dataSource;
@property (nonatomic, assign) BOOL isInUpdateBlock;
- (long long)sectionForObject:(id)object;
- (id)objectAtSection:(long long)section;
// 类归档没有展开完成回调签名；此处只传 nil。
- (void)reloadDataWithCompletion:(id)completion;
@end

@interface FQVShortVideoListVCScrollComponent : NSObject
@property (nonatomic, strong) UICollectionView *collectionView;
@property (nonatomic, strong) IGListAdapter *listAdapter;
@end

@interface IGListSectionController : NSObject
@property (nonatomic, weak) id<IGListCollectionContext> collectionContext;
@end

@interface FQVShortVideoListPageSectionController : IGListSectionController
- (FQVShortVideoListPageModel *)model;
@end

@interface FQVShortVideoListPageModel : FQVShortVideoListVCDataModel
- (BOOL)isInsertPageModel;
- (id)getInsertModel;
@end

@interface FQVShortVideoBaseHandler : NSObject
@end

@interface SSShortVideoInsertModel : FQVShortVideoBaseHandler
- (BDADShortVideoAdMaterielData *)materielData;
@end

@interface BDADShortVideoAdMaterielData : NSObject
- (BOOL)isEmpty;
@end

// 直播过滤：不同房间协议的 roomId 类型不同，不能用同一个返回 ABI。
@protocol FQVShortVideoListVCContext <NSObject>
- (id)currentModel;
@end

@interface FQVShortVideoListFeedPageModel : FQVShortVideoListVCDataModel
@property (nonatomic, strong) id contentModel;
- (BOOL)isFeedPageModel;
@end

@interface FQVShortVideoListViewModel : NSObject
@property (nonatomic, readonly, strong) FQVShortVideoListVCDataModel *initialModel;
@property (nonatomic, weak) id<FQVShortVideoListVCContext> listVCContext;
- (id)listModelArrayFromMixedDataModels:(id)models;
@end

@interface SSLiveRoomModel : NSObject
@property (nonatomic, strong) NSNumber *roomId;
@property (nonatomic, copy) NSString *rawStreamData;
@end

@interface SSLiveRoomData : NSObject
@property (nonatomic, assign) long long roomId;
@property (nonatomic, copy) NSString *rawStreamData;
@end

@interface SSLiveData : NSObject
@property (nonatomic, assign) long long roomId;
@property (nonatomic, copy) NSString *rawStreamData;
@end

@interface SSShortVideoFeedLiveContentModel : NSObject
@property (nonatomic, strong) id roomModel;
@end

@interface SSShortVideoFeedLiveInsertModel : FQVShortVideoBaseHandler
@property (nonatomic, strong) id roomModel;
@end

@interface SSShortVideoFeedLiveInsertManager : NSObject
- (void)addInsertModel:(id)model afterVideoDataModel:(id)anchor;
@end

@interface SSBookStoreNewModel : NSObject
@end

@interface SSStoreDoubleColBaseModel : SSBookStoreNewModel
@end

@interface SSVDLiveRoom2ColumnModel : SSStoreDoubleColBaseModel
@property (nonatomic, strong) SSLiveRoomData *liveData;
+ (id)modelsWithUnlimitedCellViewData:(id)data;
@end

@interface SSContainerColumnLiveSquare : NSObject
@property (nonatomic, copy) NSArray *liveData;
@end

@interface SSBizShopLiveColumnCellData : NSObject
@property (nonatomic, strong) SSContainerColumnLiveSquare *card;
@property (nonatomic, readonly, copy) NSString *cellId;
@end

@interface SSBizShopProductColumnCellData : NSObject
@property (nonatomic, readonly, copy) NSString *cellId;
@end

@interface FQDynamicCellSection : NSObject
@property (nonatomic, strong) NSArray *datas;
- (id)deleteCellDatasByCellIds:(id)cellIds;
- (id)initWithSectionData:(id)data sceneId:(id)scene;
@end

@interface IESLiveSaaSFeedListViewController : UIViewController
@property (nonatomic, strong) UICollectionView *collectionView;
@end

@interface IESLiveSaaSFeedListViewModel : NSObject
- (id)objectsForListAdapter:(id)adapter;
@end

@interface BDDynamicModel : NSObject
@end

@interface GPBMessage : NSObject
@end

@interface IESLivePBBaseMessage : GPBMessage
@end

@interface HTSLiveRoom : IESLivePBBaseMessage
@property (nonatomic, assign) BOOL isReplay;
@property (nonatomic, assign) BOOL replay;
@end

@interface IESLiveSaaSFeedRoomItem : BDDynamicModel
@property (nonatomic, assign) BOOL isLiveEnd;
@property (nonatomic, strong) HTSLiveRoom *room;
@end

@interface FQReaderSaaSBaseCollectionViewController : FQReaderSaaSBaseViewController
@end

@interface SSMyUserBaseViewController : FQReaderSaaSBaseCollectionViewController
@end

@interface SSMyUser621BaseViewController : SSMyUserBaseViewController
- (BOOL)isCanShowLiveFollowCell;
- (void)myUserLiveFollowCellShouldUpdate;
@end

@interface SSMyUser330CollectionViewController : SSMyUserBaseViewController
- (BOOL)isCanShowLiveFollowCell;
- (void)myUserLiveFollowCellShouldUpdate;
@end

@interface SSSearchPageModel : NSObject
@end

@interface SSSearchMainActorModel : SSSearchPageModel
@property (nonatomic, assign) BOOL hasRoomOnlive;
@end

@class SSVideoData;

@interface SSSearchMainActorCollectionViewModel : SSSearchPageModel
@property (nonatomic, strong) SSVideoData *video;
@property (nonatomic, strong) id roomModel;
@property (nonatomic, readonly, assign) BOOL isSubscribeCard;
@property (nonatomic, readonly, assign) BOOL isLiveRoomCard;
@end

@interface SSSearchMainActorCollectionView : UIView
@property (nonatomic, copy) NSArray *dramaList;
@property (nonatomic, weak) SSSearchMainActorModel *model;
- (void)loadDramaData:(id)data;
@end

// 直播预览：按 statusView → bottomContainer 和 realPreviewView 归属定位。
@interface SSFeedLiveFollowButton : UIButton
@end

@interface SSFeedLiveUserInfoNewView : UIView
@property (nonatomic, strong) SSFeedLiveFollowButton *followButton;
@end

@interface SSFeedLivePreviewStatusView : UIView
@property (nonatomic, strong) UIView *userInfoView;
@property (nonatomic, strong) SSFeedLiveUserInfoNewView *userInfoNewView;
@property (nonatomic, strong) UIView *bottomContainer;
@end

@interface SSLiveRoomPreviewView : UIView
@property (nonatomic, strong) UIView *playerContainerView;
@end

@interface SSFeedLiveRoomPreviewView : UIView
@property (nonatomic, strong) UIView *realPreviewView;
@property (nonatomic, strong) SSFeedLivePreviewStatusView *statusView;
- (void)viewDidAppear;
- (void)viewWillDisAppear;
- (void)willEndDisplay;
@end

// 首页作者声明与榜单：来自 Eggplant 7.4.7.32 同版头文件。
@class SSShortVideoInsertDecorationViewManager;
@class SSShortVideoAboveLeftContainerViewManager;
@class SSShortVideoBelowLeftContainerViewManager;
@class SSShortVideoRcmdReasonViewManager;

@interface SSShortVideoBaseInfoViewHandler : FQVShortVideoBaseHandler
@property (nonatomic, strong) SSShortVideoInsertDecorationViewManager *decorationViewManager;
@property (nonatomic, weak) id vcContext;
@property (nonatomic, weak) UIView *controlViewContext;
@property (nonatomic, assign) id videoDataModel;
@end

@interface FQVShortVideoVPlayerControlView (HG999HomeNativeAccess)
@property (nonatomic, readonly) id infoViewHandler;
@end

@interface SSShortVideoPrivateInsertViewBaseManager : NSObject
@property (nonatomic, weak) id vcContext;
@property (nonatomic, weak) UIView *controlViewContext;
@property (nonatomic, weak) id videoManagerContext;
@property (nonatomic, assign) id videoDataModel;
@end

@interface SSShortVideoRcmdReasonModel : NSObject
@property (nonatomic, copy) NSString *videoId;
@property (nonatomic, assign) int recType;
@property (nonatomic, assign) long long dataType;
@property (nonatomic, copy) NSString *schema;
@property (nonatomic, copy) NSString *contentSchema;
@end

@interface SSShortVideoRcmdReasonViewManager : NSObject
@property (nonatomic, strong) FQVShortVideoListVCDataModel *model;
@property (nonatomic, weak) id vcContext;
@property (nonatomic, weak) id controlViewContext;
@property (nonatomic, strong) SSShortVideoRcmdReasonModel *rcmdReasonModel;
- (BOOL)shouldDisplayRcmdReasonView;
@end

@interface SSShortVideoAboveLeftContainerViewManager : SSShortVideoPrivateInsertViewBaseManager
@property (nonatomic, strong) SSShortVideoRcmdReasonViewManager *rcmdReasonViewManager;
- (void)refreshRcmdReasonView;
@end

@interface SSShortVideoBelowLeftContainerViewManager : SSShortVideoPrivateInsertViewBaseManager
- (BOOL)shouldAddAiUsageView;
- (void)updateSubViews;
@end

@interface SSShortVideoInsertDecorationViewManager : FQVShortVideoBaseHandler
@property (nonatomic, weak) id vcContext;
@property (nonatomic, weak) UIView *controlViewContext;
@property (nonatomic, weak) id videoManagerContext;
@property (nonatomic, assign) id videoDataModel;
@property (nonatomic, strong) SSShortVideoAboveLeftContainerViewManager *aboveLeftContainerViewManager;
@property (nonatomic, strong) SSShortVideoBelowLeftContainerViewManager *belowLeftContainerViewManager;
- (id)initWitVcContext:(id)context controlViewContext:(id)control
  videoManagerContext:(id)manager externContextModel:(id)external;
- (void)setShortVideoDataModel:(id)model;
- (void)didDisplay;
- (void)requestCoordinatedLeftContainerLayoutRefresh;
@end

// 红果 7.4.7.32 的原生福利挂件视图。
@interface SSWelfarePendantCloseView : UIView
@end

@interface SSPendantAssembleView : UIView
@end

@interface SSCyberStudioPendantAssembleView : UIView
@end

@interface SSWelfareGoldCoinPendantView : UIView
@end

@interface SSWelfarePendantCircleView : UIView
@end

@interface SSWelfarePendantBookCouponView : UIView
@end

@interface SSWelfarePendantHiddenArrowView : UIView
@end

// 红果 7.4.7.32，福利管理器与 KMP 界面的绑定接口。
@protocol SSWelfareKmpHoverBridgeContext;
@interface SSWelfareKmpHoverBridgeView : UIView
@property (nonatomic, weak) id<SSWelfareKmpHoverBridgeContext> context;
@property (nonatomic, weak) UIView *pendantView;
- (void)bindPendantView:(id)view;
- (void)syncBridgeStateWithPendantView:(id)view forceLayout:(BOOL)force;
@end

// 短视频、全局和听书的福利管理器有同名 getter，调用前校验管理器类型。
@protocol HG999WelfareBridgeOwner <NSObject>
- (SSWelfareKmpHoverBridgeView *)kmpHoverBridgeView;
@end
