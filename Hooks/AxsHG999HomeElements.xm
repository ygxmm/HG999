#import <objc/runtime.h>
#import "AxsHG999Private.h"
#import "AxsHG999HomeElementPolicy.h"

static char axs_hg999_homeSuppressedElementsKey;
static char axs_hg999_homeRefreshingOwnerKey;
static const NSUInteger AxsHG999HomeAuthorBit = 1u << 0;
static const NSUInteger AxsHG999HomeReasonBit = 1u << 1;
static const NSUInteger AxsHG999HomeSeriesBannerBit = 1u << 2;

static NSHashTable *axs_hg999_homeElementOwners(void) {
    static NSHashTable *owners;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ owners = [NSHashTable weakObjectsHashTable]; });
    return owners;
}

// 只收录原生实际所有者；注册表不延长列表、模型或管理器生命周期。
static void axs_hg999_trackHomeElementOwner(id owner) {
    if ([NSThread isMainThread] &&
        [owner isKindOfClass:objc_lookUpClass("SSShortVideoInsertDecorationViewManager")]) {
        [axs_hg999_homeElementOwners() addObject:owner];
    }
}

static SSShortVideoInsertDecorationViewManager *axs_hg999_homeOwnerForControl(id candidate) {
    if (![candidate isKindOfClass:objc_lookUpClass("FQVShortVideoVPlayerOutterMultiSeriesControlView")] ||
        ![candidate respondsToSelector:@selector(infoViewHandler)]) return nil;
    FQVShortVideoVPlayerControlView *control = candidate;
    id rawHandler = control.infoViewHandler;
    if (![rawHandler isKindOfClass:objc_lookUpClass("SSShortVideoBaseInfoViewHandler")] ||
        ![rawHandler respondsToSelector:@selector(decorationViewManager)]) return nil;
    SSShortVideoBaseInfoViewHandler *handler = rawHandler;
    SSShortVideoInsertDecorationViewManager *owner = handler.decorationViewManager;
    if (![owner isKindOfClass:objc_lookUpClass("SSShortVideoInsertDecorationViewManager")] ||
        ![owner respondsToSelector:@selector(videoDataModel)] ||
        ![owner respondsToSelector:@selector(vcContext)] ||
        ![owner respondsToSelector:@selector(controlViewContext)] ||
        ![handler respondsToSelector:@selector(videoDataModel)] ||
        ![handler respondsToSelector:@selector(vcContext)] ||
        ![handler respondsToSelector:@selector(controlViewContext)]) return nil;
    id context = control.listVCContext;
    id model = control.videoDataModel;
    if (!model || ![context isKindOfClass:objc_lookUpClass("FQVShortVideoListPlayer")] ||
        owner.controlViewContext != control || handler.controlViewContext != control ||
        owner.vcContext != context || handler.vcContext != context ||
        owner.videoDataModel != model || handler.videoDataModel != model) return nil;
    return owner;
}

static SSShortVideoInsertDecorationViewManager *axs_hg999_boundHomeAuthorOwner(
    SSShortVideoBelowLeftContainerViewManager *manager) {
    if (![NSThread isMainThread]) return nil;
    SSShortVideoInsertDecorationViewManager *owner =
        axs_hg999_homeOwnerForControl(manager.controlViewContext);
    if (!owner || ![owner respondsToSelector:@selector(belowLeftContainerViewManager)] ||
        owner.belowLeftContainerViewManager != manager ||
        manager.vcContext != owner.vcContext || manager.videoDataModel != owner.videoDataModel) return nil;
    return owner;
}

static SSShortVideoInsertDecorationViewManager *axs_hg999_boundHomeSeriesSubscribeOwner(
    SSShortVideoAboveLeftContainerViewManager *above) {
    if (![NSThread isMainThread] ||
        ![above isKindOfClass:objc_lookUpClass("SSShortVideoAboveLeftContainerViewManager")] ||
        ![above respondsToSelector:@selector(subscribeCardManager)]) return nil;
    SSShortVideoInsertDecorationViewManager *owner =
        axs_hg999_homeOwnerForControl(above.controlViewContext);
    if (!owner || ![owner respondsToSelector:@selector(aboveLeftContainerViewManager)] ||
        owner.aboveLeftContainerViewManager != above || above.vcContext != owner.vcContext ||
        above.videoDataModel != owner.videoDataModel) return nil;
    id rawManager = above.subscribeCardManager;
    if (![rawManager isKindOfClass:objc_lookUpClass("SSShortVideoSubscribeCardManager")]) return nil;
    SSShortVideoSubscribeCardManager *subscribe = rawManager;
    if (subscribe.model != owner.videoDataModel || subscribe.vcContext != owner.vcContext ||
        subscribe.controlViewContext != owner.controlViewContext) return nil;
    SSShortVideoSubscribeBar *bar = subscribe.appointmentBar;
    if (![bar isKindOfClass:objc_lookUpClass("SSShortVideoSubscribeBar")] ||
        bar.videoDataModel != owner.videoDataModel) return nil;
    return owner;
}

static SSShortVideoInsertDecorationViewManager *axs_hg999_boundHomeReasonOwner(
    SSShortVideoRcmdReasonViewManager *manager) {
    if (![NSThread isMainThread]) return nil;
    SSShortVideoInsertDecorationViewManager *owner =
        axs_hg999_homeOwnerForControl(manager.controlViewContext);
    if (!owner || ![owner respondsToSelector:@selector(aboveLeftContainerViewManager)]) return nil;
    SSShortVideoAboveLeftContainerViewManager *above = owner.aboveLeftContainerViewManager;
    if (![above respondsToSelector:@selector(rcmdReasonViewManager)] ||
        above.rcmdReasonViewManager != manager || manager.vcContext != owner.vcContext ||
        manager.model != owner.videoDataModel || above.videoDataModel != owner.videoDataModel ||
        above.vcContext != owner.vcContext || above.controlViewContext != owner.controlViewContext) return nil;
    return owner;
}

// 红果 7.4.7.32 的圈子入口使用这个拼写。参数重复或冲突时保留原生结果。
static BOOL axs_hg999_homeHasCircleTab(NSURLComponents *route) {
    if (route.user || route.password || route.port) return NO;
    BOOL found = NO;
    for (NSURLQueryItem *item in route.queryItems) {
        if (![item.name isEqualToString:@"hightlight_tab_type"]) continue;
        if (found || ![item.value isEqualToString:@"7"]) return NO;
        found = YES;
    }
    return found;
}

static BOOL axs_hg999_homeReasonMatchesFilters(SSShortVideoRcmdReasonModel *model, id videoModel,
                                              BOOL hideRank, BOOL filterCircle) {
    if (![model isKindOfClass:objc_lookUpClass("SSShortVideoRcmdReasonModel")] ||
        ![model respondsToSelector:@selector(recType)] ||
        ![model respondsToSelector:@selector(dataType)] ||
        ![model respondsToSelector:@selector(schema)] ||
        ![model respondsToSelector:@selector(videoId)] ||
        ![videoModel isKindOfClass:objc_lookUpClass("FQVShortVideoDataModel")] ||
        ![videoModel respondsToSelector:@selector(videoId)]) return NO;
    FQVShortVideoDataModel *card = videoModel;
    NSString *currentVideoId = card.videoId;
    NSString *reasonVideoId = model.videoId;
    if (![currentVideoId isKindOfClass:NSString.class] || currentVideoId.length == 0 ||
        (reasonVideoId && ![reasonVideoId isKindOfClass:NSString.class])) return NO;
    BOOL hasReasonVideoId = reasonVideoId.length > 0;
    BOOL cardOwnsReason = !hasReasonVideoId && [card respondsToSelector:@selector(rcmdReasonModel)] &&
        card.rcmdReasonModel == model;
    if (!axs_hg999_homeReasonBelongsToCard(hasReasonVideoId,
                                           [reasonVideoId isEqualToString:currentVideoId],
                                           cardOwnsReason)) return NO;
    NSString *schema = model.schema;
    if (![schema isKindOfClass:NSString.class]) return NO;
    NSURLComponents *route = [NSURLComponents componentsWithString:schema];
    if (![route.scheme.lowercaseString isEqualToString:@"sslocal"] ||
        (route.path.length != 0 && ![route.path isEqualToString:@"/"])) return NO;
    NSString *host = route.host.lowercaseString;
    AxsHG999HomeReasonRoute kind = AxsHG999HomeReasonOther;
    if ([host isEqualToString:@"mainrank"]) {
        kind = AxsHG999HomeReasonRank;
    } else if (filterCircle && [host isEqualToString:@"guest_profile"] && axs_hg999_homeHasCircleTab(route)) {
        kind = AxsHG999HomeReasonCircle;
    }
    return axs_hg999_homeReasonMatchesEnabledFilter(model.recType, model.dataType, kind,
                                                     hideRank, filterCircle);
}

static void axs_hg999_markHomeElementSuppressed(SSShortVideoInsertDecorationViewManager *owner,
                                               NSUInteger bit) {
    axs_hg999_trackHomeElementOwner(owner);
    NSNumber *previous = objc_getAssociatedObject(owner, &axs_hg999_homeSuppressedElementsKey);
    objc_setAssociatedObject(owner, &axs_hg999_homeSuppressedElementsKey,
                             @(previous.unsignedIntegerValue | bit), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 唯一刷新提交者：每次执行重新核对当前 control/context/model，不保存旧模型异步回写。
static void axs_hg999_refreshHomeElementOwner(SSShortVideoInsertDecorationViewManager *owner) {
    if (![NSThread isMainThread] || !owner ||
        [objc_getAssociatedObject(owner, &axs_hg999_homeRefreshingOwnerKey) boolValue]) return;
    SSShortVideoInsertDecorationViewManager *bound =
        axs_hg999_homeOwnerForControl(owner.controlViewContext);
    if (bound != owner) return;
    BOOL home = axs_hg999_homeElementContextIsSelected(owner.vcContext);
    NSNumber *previous = objc_getAssociatedObject(owner, &axs_hg999_homeSuppressedElementsKey);
    NSUInteger old = previous.unsignedIntegerValue;
    BOOL refreshAuthor = (home && axs_hg999_hideHomeAuthorDeclarationEnabled()) || (old & AxsHG999HomeAuthorBit);
    BOOL refreshReason = (home && axs_hg999_hideHomeRankBannerEnabled()) || (old & AxsHG999HomeReasonBit);
    // 只需刷新当前已绑定的推广条，避免开启广告过滤时重建普通推荐。
    if (!refreshReason && home && axs_hg999_isShortVideoAdFilterEnabled()) {
        SSShortVideoAboveLeftContainerViewManager *above = owner.aboveLeftContainerViewManager;
        SSShortVideoRcmdReasonViewManager *reason = [above respondsToSelector:@selector(rcmdReasonViewManager)]
            ? above.rcmdReasonViewManager : nil;
        refreshReason = [reason respondsToSelector:@selector(rcmdReasonModel)] &&
            axs_hg999_boundHomeReasonOwner(reason) == owner &&
            axs_hg999_homeReasonMatchesFilters(reason.rcmdReasonModel, owner.videoDataModel, NO, YES);
    }
    BOOL refreshSeries = (home && axs_hg999_hideHomeSeriesBannerEnabled()) ||
        (old & AxsHG999HomeSeriesBannerBit);
    if (!refreshAuthor && !refreshReason && !refreshSeries) return;
    objc_setAssociatedObject(owner, &axs_hg999_homeRefreshingOwnerKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        BOOL refreshed = NO;
        SSShortVideoBelowLeftContainerViewManager *below = owner.belowLeftContainerViewManager;
        BOOL belowBound = axs_hg999_boundHomeAuthorOwner(below) == owner &&
            [below respondsToSelector:@selector(updateSubViews)];
        if (refreshAuthor && belowBound) {
            NSNumber *pending = objc_getAssociatedObject(owner, &axs_hg999_homeSuppressedElementsKey);
            objc_setAssociatedObject(owner, &axs_hg999_homeSuppressedElementsKey,
                @(axs_hg999_homePendingAfterRefreshBegins(pending.unsignedIntegerValue, AxsHG999HomeAuthorBit)), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [below updateSubViews];
            refreshed = YES;
        }
        SSShortVideoAboveLeftContainerViewManager *above = owner.aboveLeftContainerViewManager;
        BOOL seriesBound = axs_hg999_boundHomeSeriesSubscribeOwner(above) == owner &&
            [above respondsToSelector:@selector(updateLayoutForContainerView)];
        if (refreshSeries && seriesBound) {
            NSNumber *pending = objc_getAssociatedObject(owner, &axs_hg999_homeSuppressedElementsKey);
            objc_setAssociatedObject(owner, &axs_hg999_homeSuppressedElementsKey,
                @(axs_hg999_homePendingAfterRefreshBegins(pending.unsignedIntegerValue, AxsHG999HomeSeriesBannerBit)), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [above updateLayoutForContainerView];
            refreshed = YES;
        }
        if (refreshReason && above.vcContext == owner.vcContext &&
            above.controlViewContext == owner.controlViewContext && above.videoDataModel == owner.videoDataModel &&
            [above respondsToSelector:@selector(refreshRcmdReasonView)]) {
            NSNumber *pending = objc_getAssociatedObject(owner, &axs_hg999_homeSuppressedElementsKey);
            objc_setAssociatedObject(owner, &axs_hg999_homeSuppressedElementsKey,
                @(axs_hg999_homePendingAfterRefreshBegins(pending.unsignedIntegerValue, AxsHG999HomeReasonBit)), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [above refreshRcmdReasonView];
            refreshed = YES;
        }
        if (refreshed && [owner respondsToSelector:@selector(requestCoordinatedLeftContainerLayoutRefresh)]) {
            [owner requestCoordinatedLeftContainerLayoutRefresh];
        }
    } @finally {
        objc_setAssociatedObject(owner, &axs_hg999_homeRefreshingOwnerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

void axs_hg999_refreshHomeElementVisibility(void) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ axs_hg999_refreshHomeElementVisibility(); });
        return;
    }
    static BOOL queued = NO;
    if (queued) return;
    queued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        queued = NO;
        for (SSShortVideoInsertDecorationViewManager *owner in axs_hg999_homeElementOwners().allObjects) {
            axs_hg999_refreshHomeElementOwner(owner);
        }
    });
}

// 每个视频卡片拥有自己的 below manager；只核对它所在首页列表，不筛 currentVideoId，逐卡处理。
%hook SSShortVideoBelowLeftContainerViewManager
- (BOOL)shouldAddAiUsageView {
    BOOL nativeDisplay = %orig;
    BOOL configured = axs_hg999_hideHomeAuthorDeclarationEnabled();
    if (!nativeDisplay || !configured) return nativeDisplay;
    SSShortVideoInsertDecorationViewManager *owner = axs_hg999_boundHomeAuthorOwner(self);
    BOOL homeBound = owner && axs_hg999_homeElementContextIsSelected(owner.vcContext);
    BOOL display = axs_hg999_homeElementShouldDisplay(nativeDisplay, configured, homeBound, YES);
    if (nativeDisplay && !display) axs_hg999_markHomeElementSuppressed(owner, AxsHG999HomeAuthorBit);
    return display;
}
%end

%hook SSShortVideoAboveLeftContainerViewManager
- (BOOL)subscribeCardIsShowing {
    BOOL nativeDisplay = %orig;
    BOOL configured = axs_hg999_hideHomeSeriesBannerEnabled();
    if (!nativeDisplay || !configured) return nativeDisplay;
    SSShortVideoInsertDecorationViewManager *owner = axs_hg999_boundHomeSeriesSubscribeOwner(self);
    BOOL homeBound = owner && axs_hg999_homeElementContextIsSelected(owner.vcContext);
    BOOL display = axs_hg999_homeElementShouldDisplay(nativeDisplay, configured, homeBound, YES);
    if (nativeDisplay && !display) axs_hg999_markHomeElementSuppressed(owner, AxsHG999HomeSeriesBannerBit);
    return display;
}
%end

%hook SSShortVideoRcmdReasonViewManager
- (BOOL)shouldDisplayRcmdReasonView {
    BOOL nativeDisplay = %orig;
    BOOL hideRank = axs_hg999_hideHomeRankBannerEnabled();
    BOOL filterCircle = axs_hg999_isShortVideoAdFilterEnabled();
    BOOL configured = hideRank || filterCircle;
    if (!nativeDisplay || !configured) return nativeDisplay;
    SSShortVideoInsertDecorationViewManager *owner = axs_hg999_boundHomeReasonOwner(self);
    BOOL homeBound = owner && axs_hg999_homeElementContextIsSelected(owner.vcContext);
    BOOL recognized = homeBound && [self respondsToSelector:@selector(rcmdReasonModel)] &&
        axs_hg999_homeReasonMatchesFilters(self.rcmdReasonModel, owner.videoDataModel, hideRank, filterCircle);
    BOOL display = axs_hg999_homeElementShouldDisplay(nativeDisplay, configured, homeBound, recognized);
    if (nativeDisplay && !display) axs_hg999_markHomeElementSuppressed(owner, AxsHG999HomeReasonBit);
    return display;
}
%end

// 只在原生绑定/显示完成后重算；无 view.layoutSubviews 全局兜底或重复隐藏入口。
%hook SSShortVideoInsertDecorationViewManager
- (id)initWitVcContext:(id)context controlViewContext:(id)control
  videoManagerContext:(id)manager externContextModel:(id)external {
    id result = %orig;
    axs_hg999_trackHomeElementOwner(result);
    return result;
}

- (void)setShortVideoDataModel:(id)model {
    %orig;
    axs_hg999_trackHomeElementOwner(self);
    if (self.videoDataModel == model) axs_hg999_refreshHomeElementOwner(self);
}

- (void)didDisplay {
    %orig;
    axs_hg999_trackHomeElementOwner(self);
    axs_hg999_refreshHomeElementOwner(self);
}
%end
