#import <objc/runtime.h>
#import "HG999Private.h"
#import "HG999HomeElementPolicy.h"

static char hg999_homeSuppressedElementsKey;
static char hg999_homeRefreshingOwnerKey;
static const NSUInteger HG999HomeAuthorBit = 1u << 0;
static const NSUInteger HG999HomeReasonBit = 1u << 1;

static NSHashTable *hg999_homeElementOwners(void) {
    static NSHashTable *owners;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ owners = [NSHashTable weakObjectsHashTable]; });
    return owners;
}

// 只收录原生实际所有者；注册表不延长列表、模型或管理器生命周期。
static void hg999_trackHomeElementOwner(id owner) {
    if ([NSThread isMainThread] &&
        [owner isKindOfClass:objc_lookUpClass("SSShortVideoInsertDecorationViewManager")]) {
        [hg999_homeElementOwners() addObject:owner];
    }
}

static SSShortVideoInsertDecorationViewManager *hg999_homeOwnerForControl(id candidate) {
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

static SSShortVideoInsertDecorationViewManager *hg999_boundHomeAuthorOwner(
    SSShortVideoBelowLeftContainerViewManager *manager) {
    if (![NSThread isMainThread]) return nil;
    SSShortVideoInsertDecorationViewManager *owner =
        hg999_homeOwnerForControl(manager.controlViewContext);
    if (!owner || ![owner respondsToSelector:@selector(belowLeftContainerViewManager)] ||
        owner.belowLeftContainerViewManager != manager ||
        manager.vcContext != owner.vcContext || manager.videoDataModel != owner.videoDataModel) return nil;
    return owner;
}

static SSShortVideoInsertDecorationViewManager *hg999_boundHomeReasonOwner(
    SSShortVideoRcmdReasonViewManager *manager) {
    if (![NSThread isMainThread]) return nil;
    SSShortVideoInsertDecorationViewManager *owner =
        hg999_homeOwnerForControl(manager.controlViewContext);
    if (!owner || ![owner respondsToSelector:@selector(aboveLeftContainerViewManager)]) return nil;
    FQVShortVideoListVCDataModel *reasonDataModel = manager.model;
    SSShortVideoRcmdReasonModel *reasonModel = manager.rcmdReasonModel;
    Class listModelClass = objc_lookUpClass("FQVShortVideoListVCDataModel");
    Class videoModelClass = objc_lookUpClass("FQVShortVideoDataModel");
    if (!reasonDataModel || !reasonModel || !listModelClass || !videoModelClass ||
        ![reasonDataModel isKindOfClass:listModelClass] ||
        ![owner.videoDataModel isKindOfClass:videoModelClass] ||
        ![owner.videoDataModel respondsToSelector:@selector(rcmdReasonModel)] ||
        reasonDataModel.rcmdReasonModel != reasonModel ||
        ((FQVShortVideoDataModel *)owner.videoDataModel).rcmdReasonModel != reasonModel) return nil;
    SSShortVideoAboveLeftContainerViewManager *above = owner.aboveLeftContainerViewManager;
    if (![above respondsToSelector:@selector(rcmdReasonViewManager)] ||
        above.rcmdReasonViewManager != manager || manager.vcContext != owner.vcContext ||
        above.videoDataModel != owner.videoDataModel ||
        above.vcContext != owner.vcContext || above.controlViewContext != owner.controlViewContext) return nil;
    return owner;
}

// 红果 7.4.7.32 的圈子入口使用这个拼写。参数重复或冲突时保留原生结果。
static BOOL hg999_homeHasCircleTab(NSURLComponents *route) {
    if (route.user || route.password || route.port) return NO;
    BOOL found = NO;
    for (NSURLQueryItem *item in route.queryItems) {
        if (![item.name isEqualToString:@"hightlight_tab_type"]) continue;
        if (found || ![item.value isEqualToString:@"7"]) return NO;
        found = YES;
    }
    return found;
}

static BOOL hg999_homeReasonMatchesFilters(SSShortVideoRcmdReasonModel *model, id videoModel,
                                              BOOL hideRank, BOOL filterCircle, BOOL hideCircle, BOOL hideSeries) {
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
    if (!hg999_homeReasonBelongsToCard(hasReasonVideoId,
                                           [reasonVideoId isEqualToString:currentVideoId],
                                           cardOwnsReason)) return NO;
    NSString *schema = model.schema;
    if (schema && ![schema isKindOfClass:NSString.class]) return NO;
    HG999HomeReasonRoute kind = HG999HomeReasonOther;
    if (schema.length == 0) {
        if (hideSeries && [model respondsToSelector:@selector(contentSchema)]) {
            NSString *contentSchema = model.contentSchema;
            if (!contentSchema || ([contentSchema isKindOfClass:NSString.class] && contentSchema.length == 0)) {
                kind = HG999HomeReasonNoRoute;
            }
        }
    } else {
        NSURLComponents *route = [NSURLComponents componentsWithString:schema];
        if (![route.scheme.lowercaseString isEqualToString:@"sslocal"] ||
            (route.path.length != 0 && ![route.path isEqualToString:@"/"])) return NO;
        NSString *host = route.host.lowercaseString;
        if ([host isEqualToString:@"mainrank"]) {
            kind = HG999HomeReasonRank;
        } else if ((filterCircle || hideCircle) && [host isEqualToString:@"guest_profile"] && hg999_homeHasCircleTab(route)) {
            kind = HG999HomeReasonCircle;
        }
    }
    return hg999_homeReasonMatchesEnabledFilter(model.recType, model.dataType, kind,
                                                     hideRank, hg999_homeCircleFilterEnabled(filterCircle, hideCircle), hideSeries);
}

static void hg999_markHomeElementSuppressed(SSShortVideoInsertDecorationViewManager *owner,
                                               NSUInteger bit) {
    hg999_trackHomeElementOwner(owner);
    NSNumber *previous = objc_getAssociatedObject(owner, &hg999_homeSuppressedElementsKey);
    objc_setAssociatedObject(owner, &hg999_homeSuppressedElementsKey,
                             @(previous.unsignedIntegerValue | bit), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

// 唯一刷新提交者：每次执行重新核对当前 control/context/model，不保存旧模型异步回写。
static void hg999_refreshHomeElementOwner(SSShortVideoInsertDecorationViewManager *owner) {
    if (![NSThread isMainThread] || !owner ||
        [objc_getAssociatedObject(owner, &hg999_homeRefreshingOwnerKey) boolValue]) return;
    SSShortVideoInsertDecorationViewManager *bound =
        hg999_homeOwnerForControl(owner.controlViewContext);
    if (bound != owner) return;
    BOOL home = hg999_homeElementContextIsSelected(owner.vcContext);
    NSNumber *previous = objc_getAssociatedObject(owner, &hg999_homeSuppressedElementsKey);
    NSUInteger old = previous.unsignedIntegerValue;
    BOOL refreshAuthor = (home && hg999_hideHomeAuthorDeclarationEnabled()) || (old & HG999HomeAuthorBit);
    BOOL refreshReason = (home && hg999_hideHomeRankBannerEnabled()) || (old & HG999HomeReasonBit);
    // 圈子和系列剧只刷新当前已绑定且命中的推荐条。
    if (!refreshReason && home) {
        BOOL filterCircle = hg999_isShortVideoAdFilterEnabled();
        BOOL hideCircle = hg999_hideHomeCircleEntryEnabled();
        BOOL hideSeries = hg999_hideHomeSeriesBannerEnabled();
        if (filterCircle || hideCircle || hideSeries) {
            SSShortVideoAboveLeftContainerViewManager *above = owner.aboveLeftContainerViewManager;
            SSShortVideoRcmdReasonViewManager *reason = [above respondsToSelector:@selector(rcmdReasonViewManager)]
                ? above.rcmdReasonViewManager : nil;
            refreshReason = [reason respondsToSelector:@selector(rcmdReasonModel)] &&
                hg999_boundHomeReasonOwner(reason) == owner &&
                hg999_homeReasonMatchesFilters(reason.rcmdReasonModel, owner.videoDataModel,
                                                   NO, filterCircle, hideCircle, hideSeries);
        }
    }
    if (!refreshAuthor && !refreshReason) return;
    objc_setAssociatedObject(owner, &hg999_homeRefreshingOwnerKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    @try {
        BOOL refreshed = NO;
        SSShortVideoBelowLeftContainerViewManager *below = owner.belowLeftContainerViewManager;
        BOOL belowBound = hg999_boundHomeAuthorOwner(below) == owner &&
            [below respondsToSelector:@selector(updateSubViews)];
        if (refreshAuthor && belowBound) {
            NSNumber *pending = objc_getAssociatedObject(owner, &hg999_homeSuppressedElementsKey);
            objc_setAssociatedObject(owner, &hg999_homeSuppressedElementsKey,
                @(hg999_homePendingAfterRefreshBegins(pending.unsignedIntegerValue, HG999HomeAuthorBit)), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [below updateSubViews];
            refreshed = YES;
        }
        SSShortVideoAboveLeftContainerViewManager *above = owner.aboveLeftContainerViewManager;
        if (refreshReason && above.vcContext == owner.vcContext &&
            above.controlViewContext == owner.controlViewContext && above.videoDataModel == owner.videoDataModel &&
            [above respondsToSelector:@selector(refreshRcmdReasonView)]) {
            NSNumber *pending = objc_getAssociatedObject(owner, &hg999_homeSuppressedElementsKey);
            objc_setAssociatedObject(owner, &hg999_homeSuppressedElementsKey,
                @(hg999_homePendingAfterRefreshBegins(pending.unsignedIntegerValue, HG999HomeReasonBit)), OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [above refreshRcmdReasonView];
            refreshed = YES;
        }
        if (refreshed && [owner respondsToSelector:@selector(requestCoordinatedLeftContainerLayoutRefresh)]) {
            [owner requestCoordinatedLeftContainerLayoutRefresh];
        }
    } @finally {
        objc_setAssociatedObject(owner, &hg999_homeRefreshingOwnerKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
}

void hg999_refreshHomeElementVisibility(void) {
    if (![NSThread isMainThread]) {
        dispatch_async(dispatch_get_main_queue(), ^{ hg999_refreshHomeElementVisibility(); });
        return;
    }
    static BOOL queued = NO;
    if (queued) return;
    queued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        queued = NO;
        for (SSShortVideoInsertDecorationViewManager *owner in hg999_homeElementOwners().allObjects) {
            hg999_refreshHomeElementOwner(owner);
        }
    });
}

// 每个视频卡片都有自己的下方管理器；只核对它所在的首页列表，不按 currentVideoId 筛选，而是逐卡处理。
%hook SSShortVideoBelowLeftContainerViewManager
- (BOOL)shouldAddAiUsageView {
    BOOL nativeDisplay = %orig;
    BOOL configured = hg999_hideHomeAuthorDeclarationEnabled();
    if (!nativeDisplay || !configured) return nativeDisplay;
    SSShortVideoInsertDecorationViewManager *owner = hg999_boundHomeAuthorOwner(self);
    BOOL homeBound = owner && hg999_homeElementContextIsSelected(owner.vcContext);
    BOOL display = hg999_homeElementShouldDisplay(nativeDisplay, configured, homeBound, YES);
    if (nativeDisplay && !display) hg999_markHomeElementSuppressed(owner, HG999HomeAuthorBit);
    return display;
}
%end

%hook SSShortVideoRcmdReasonViewManager
- (BOOL)shouldDisplayRcmdReasonView {
    BOOL nativeDisplay = %orig;
    BOOL hideRank = hg999_hideHomeRankBannerEnabled();
    BOOL filterCircle = hg999_isShortVideoAdFilterEnabled();
    BOOL hideCircle = hg999_hideHomeCircleEntryEnabled();
    BOOL hideSeries = hg999_hideHomeSeriesBannerEnabled();
    BOOL configured = hideRank || filterCircle || hideCircle || hideSeries;
    if (!nativeDisplay || !configured) return nativeDisplay;
    SSShortVideoInsertDecorationViewManager *owner = hg999_boundHomeReasonOwner(self);
    BOOL homeBound = owner && hg999_homeElementContextIsSelected(owner.vcContext);
    BOOL recognized = homeBound && [self respondsToSelector:@selector(rcmdReasonModel)] &&
        hg999_homeReasonMatchesFilters(self.rcmdReasonModel, owner.videoDataModel,
                                          hideRank, filterCircle, hideCircle, hideSeries);
    BOOL display = hg999_homeElementShouldDisplay(nativeDisplay, configured, homeBound, recognized);
    if (nativeDisplay && !display) hg999_markHomeElementSuppressed(owner, HG999HomeReasonBit);
    return display;
}
%end

// 只在原生绑定/显示完成后重算；无 view.layoutSubviews 全局兜底或重复隐藏入口。
%hook SSShortVideoInsertDecorationViewManager
- (id)initWitVcContext:(id)context controlViewContext:(id)control
  videoManagerContext:(id)manager externContextModel:(id)external {
    id result = %orig;
    hg999_trackHomeElementOwner(result);
    return result;
}

- (void)setShortVideoDataModel:(id)model {
    %orig;
    hg999_trackHomeElementOwner(self);
    if (self.videoDataModel == model) hg999_refreshHomeElementOwner(self);
}

- (void)didDisplay {
    %orig;
    hg999_trackHomeElementOwner(self);
    hg999_refreshHomeElementOwner(self);
}
%end
