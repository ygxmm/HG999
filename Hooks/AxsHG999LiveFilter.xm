#import <objc/runtime.h>

#import "AxsHG999Private.h"
#import "AxsHG999LiveFilterPolicy.h"

static BOOL axs_hg999_liveFilterEffective(void) {
    return [[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled] &&
        axs_hg999_isLiveFilterEnabled();
}

@interface AxsHG999SearchLiveSource : NSObject
@property (nonatomic, weak) id actor;
@property (nonatomic, copy) NSArray *items;
@property (nonatomic, weak) NSArray *displayedItems;
@end
@implementation AxsHG999SearchLiveSource
@end

static char axs_hg999_searchLiveSourceKey;

static BOOL axs_hg999_liveFilterOwnsRoomList(IGListAdapter *adapter) {
    if (![adapter isKindOfClass:objc_lookUpClass("IGListAdapter")] ||
        ![adapter respondsToSelector:@selector(viewController)] ||
        ![adapter respondsToSelector:@selector(dataSource)]) return NO;
    id owner = adapter.dataSource;
    return [adapter.viewController isKindOfClass:objc_lookUpClass("IESLiveSaaSFeedListViewController")] &&
        [owner isKindOfClass:objc_lookUpClass("IESLiveSaaSFeedListViewModel")];
}

static void axs_hg999_liveFilterRefreshTarget(id target) {
    if ([target isKindOfClass:objc_lookUpClass("IGListAdapter")]) {
        IGListAdapter *adapter = (IGListAdapter *)target;
        if (axs_hg999_liveFilterOwnsRoomList(adapter) && adapter.collectionView) {
            [adapter reloadDataWithCompletion:nil];
        }
        return;
    }
    if ([target isKindOfClass:objc_lookUpClass("SSSearchMainActorCollectionView")]) {
        SSSearchMainActorCollectionView *view = (SSSearchMainActorCollectionView *)target;
        AxsHG999SearchLiveSource *source =
            objc_getAssociatedObject(view, &axs_hg999_searchLiveSourceKey);
        if (source.actor && view.model == source.actor && source.displayedItems &&
            view.dramaList == source.displayedItems) {
            [view loadDramaData:source.items];
        }
        return;
    }
    if ([target isKindOfClass:objc_lookUpClass("SSMyUser621BaseViewController")]) {
        SSMyUser621BaseViewController *profile = (SSMyUser621BaseViewController *)target;
        if (profile.isViewLoaded) [profile myUserLiveFollowCellShouldUpdate];
        return;
    }
    if ([target isKindOfClass:objc_lookUpClass("SSMyUser330CollectionViewController")]) {
        SSMyUser330CollectionViewController *profile = (SSMyUser330CollectionViewController *)target;
        if (profile.isViewLoaded) [profile myUserLiveFollowCellShouldUpdate];
    }
}

// 记录这次展示实际采用的开关值，合并主队列上的重复偏好通知。
static void axs_hg999_liveFilterTrack(id target, BOOL appliedEnabled) {
    static NSMapTable *targets;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        targets = [NSMapTable weakToStrongObjectsMapTable];
        __block BOOL queued = NO;
        [[NSNotificationCenter defaultCenter]
            addObserverForName:AxsHG999PreferencesChanged
                        object:[AxsHG999Config axs_hg999_shared]
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification *notification) {
            (void)notification;
            if (queued) return;
            queued = YES;
            dispatch_async(dispatch_get_main_queue(), ^{
                queued = NO;
                BOOL enabled = axs_hg999_liveFilterEffective();
                for (id current in targets.keyEnumerator.allObjects) {
                    NSNumber *previous = [targets objectForKey:current];
                    if (previous && previous.boolValue != enabled) {
                        [targets setObject:@(enabled) forKey:current];
                        axs_hg999_liveFilterRefreshTarget(current);
                    }
                }
            });
        }];
    });
    [targets setObject:@(appliedEnabled) forKey:target];
}

// 只筛选展示副本；未命中、关闭或类型未知时，原对象直接透传。
static id axs_hg999_liveFilterRemoveObjects(id objects, BOOL (^match)(id),
                                           BOOL enabled, BOOL *found) {
    if (![objects isKindOfClass:NSArray.class] || (!enabled && !found)) return objects;
    NSArray *native = (NSArray *)objects;
    NSMutableIndexSet *hidden = nil;
    for (NSUInteger i = 0; i < native.count; ++i) {
        if (!match(native[i])) continue;
        if (found) *found = YES;
        if (!axs_hg999_liveFilterShouldHide(enabled, YES)) return objects;
        if (!hidden) hidden = [NSMutableIndexSet indexSet];
        [hidden addIndex:i];
    }
    if (!hidden) return objects;
    NSMutableArray *visible = [native mutableCopy];
    [visible removeObjectsAtIndexes:hidden];
    return [native isKindOfClass:NSMutableArray.class] ? visible : [visible copy];
}

static BOOL axs_hg999_liveFilterHasPreviewRoom(SSLiveRoomModel *room) {
    Class roomType = objc_lookUpClass("SSLiveRoomModel");
    if (!roomType || [room class] != roomType) return NO;
    NSNumber *identifier = room.roomId;
    NSString *stream = room.rawStreamData;
    return [identifier isKindOfClass:NSNumber.class] && identifier.longLongValue > 0 &&
        [stream isKindOfClass:NSString.class] && stream.length > 0;
}

static BOOL axs_hg999_liveFilterPreviewModel(id model, Class expectedClass) {
    if (![model isKindOfClass:expectedClass]) return NO;
    SSLiveRoomModel *room = nil;
    if ([model isKindOfClass:objc_lookUpClass("SSShortVideoFeedLiveContentModel")]) {
        room = ((SSShortVideoFeedLiveContentModel *)model).roomModel;
    } else if ([model isKindOfClass:objc_lookUpClass("SSShortVideoFeedLiveInsertModel")]) {
        room = ((SSShortVideoFeedLiveInsertModel *)model).roomModel;
    }
    return axs_hg999_liveFilterHasPreviewRoom(room);
}

static BOOL axs_hg999_liveFilterMixedPage(FQVShortVideoListFeedPageModel *model) {
    return [model isKindOfClass:objc_lookUpClass("FQVShortVideoListFeedPageModel")] &&
        model.isFeedPageModel &&
        axs_hg999_liveFilterPreviewModel(model.contentModel,
                                         objc_lookUpClass("SSShortVideoFeedLiveContentModel"));
}

static id axs_hg999_liveFilterMixedModels(FQVShortVideoListViewModel *viewModel, id objects) {
    BOOL enabled = axs_hg999_liveFilterEffective();
    if (!enabled || ![objects isKindOfClass:NSArray.class]) return objects;
    FQVShortVideoListVCDataModel *entry = viewModel.initialModel;
    id<FQVShortVideoListVCContext> context = viewModel.listVCContext;
    FQVShortVideoListVCDataModel *active = [context respondsToSelector:@selector(currentModel)]
        ? context.currentModel : nil;
    // 原生上下文尚未就绪时只保护初始项；已就绪时同时保留当前播放锚点。
    return axs_hg999_liveFilterRemoveObjects(objects, ^BOOL(id model) {
        return model != entry && model != active && axs_hg999_liveFilterMixedPage(model);
    }, enabled, NULL);
}

%hook FQVShortVideoListViewModel

- (id)listModelArrayFromMixedDataModels:(id)models {
    id native = %orig;
    return axs_hg999_liveFilterMixedModels(self, native);
}

%end

%hook SSShortVideoFeedLiveInsertManager

- (void)addInsertModel:(id)model afterVideoDataModel:(id)anchor {
    if (!axs_hg999_liveFilterShouldHide(axs_hg999_liveFilterEffective(),
            axs_hg999_liveFilterPreviewModel(model, objc_lookUpClass("SSShortVideoFeedLiveInsertModel")))) {
        %orig;
    }
}

%end

// 独立直播模型的 roomId 是整数；不与预览模型的 NSNumber ABI 混用。
static BOOL axs_hg999_liveFilterHasRoomStream(id room) {
    long long identifier = 0;
    NSString *stream = nil;
    if ([room isKindOfClass:objc_lookUpClass("SSLiveRoomData")]) {
        SSLiveRoomData *liveRoom = (SSLiveRoomData *)room;
        identifier = liveRoom.roomId;
        stream = liveRoom.rawStreamData;
    } else if ([room isKindOfClass:objc_lookUpClass("SSLiveData")]) {
        SSLiveData *liveRoom = (SSLiveData *)room;
        identifier = liveRoom.roomId;
        stream = liveRoom.rawStreamData;
    } else {
        return NO;
    }
    return identifier > 0 && [stream isKindOfClass:NSString.class] && stream.length > 0;
}

static BOOL axs_hg999_liveFilterTwoColumnRoom(id item) {
    if (![item isKindOfClass:objc_lookUpClass("SSVDLiveRoom2ColumnModel")]) return NO;
    return axs_hg999_liveFilterHasRoomStream(((SSVDLiveRoom2ColumnModel *)item).liveData);
}

%hook SSVDLiveRoom2ColumnModel

+ (id)modelsWithUnlimitedCellViewData:(id)data {
    id native = %orig;
    return axs_hg999_liveFilterRemoveObjects(native, ^BOOL(id item) {
        return axs_hg999_liveFilterTwoColumnRoom(item);
    }, axs_hg999_liveFilterEffective(), NULL);
}

%end

static BOOL axs_hg999_liveFilterShopRoomColumn(SSBizShopLiveColumnCellData *item) {
    SSContainerColumnLiveSquare *card = item.card;
    NSArray *rooms = card.liveData;
    if (![card isKindOfClass:objc_lookUpClass("SSContainerColumnLiveSquare")] ||
        ![rooms isKindOfClass:NSArray.class] || rooms.count == 0) return NO;
    for (id room in rooms) {
        if (!axs_hg999_liveFilterHasRoomStream(room)) return NO;
    }
    return YES;
}

// 仅在同版声明过实例 cellId 的商店数据类型上计重；其余区块保守透传。
static NSString *axs_hg999_liveFilterShopCellIdentifier(id item) {
    if ([item isKindOfClass:objc_lookUpClass("SSBizShopLiveColumnCellData")]) {
        return ((SSBizShopLiveColumnCellData *)item).cellId;
    }
    if ([item isKindOfClass:objc_lookUpClass("SSBizShopProductColumnCellData")]) {
        return ((SSBizShopProductColumnCellData *)item).cellId;
    }
    return nil;
}

// 只修改刚创建的区块；用原生按 ID 删除路径维护区块内部索引。
static void axs_hg999_liveFilterShopSection(FQDynamicCellSection *section) {
    NSArray *objects = section.datas;
    if (![objects isKindOfClass:NSArray.class]) return;
    NSCountedSet *counts = [NSCountedSet new];
    NSMutableArray *candidates = [NSMutableArray array];
    for (id item in objects) {
        NSString *key = axs_hg999_liveFilterShopCellIdentifier(item);
        if (![key isKindOfClass:NSString.class] || key.length == 0) return;
        [counts addObject:key];
        if ([item isKindOfClass:objc_lookUpClass("SSBizShopLiveColumnCellData")] &&
            axs_hg999_liveFilterShopRoomColumn((SSBizShopLiveColumnCellData *)item)) {
            [candidates addObject:key];
        }
    }
    NSMutableArray *unique = [NSMutableArray array];
    for (NSString *key in candidates) {
        if ([counts countForObject:key] == 1) [unique addObject:key];
    }
    if (unique.count > 0) [section deleteCellDatasByCellIds:unique];
}

%hook FQDynamicCellSection

- (id)initWithSectionData:(id)data sceneId:(id)scene {
    id section = %orig;
    if (axs_hg999_liveFilterEffective() &&
        [section isKindOfClass:objc_lookUpClass("FQDynamicCellSection")]) {
        axs_hg999_liveFilterShopSection((FQDynamicCellSection *)section);
    }
    return section;
}

%end

static BOOL axs_hg999_liveFilterRoomItem(IESLiveSaaSFeedRoomItem *item) {
    if (![item isKindOfClass:objc_lookUpClass("IESLiveSaaSFeedRoomItem")] || item.isLiveEnd) return NO;
    HTSLiveRoom *room = item.room;
    return [room isKindOfClass:objc_lookUpClass("HTSLiveRoom")] && !room.isReplay && !room.replay;
}

static id axs_hg999_liveFilterObjectsForRoomList(IESLiveSaaSFeedListViewModel *owner,
                                                  IGListAdapter *adapter, id nativeObjects) {
    if (![NSThread isMainThread] || !axs_hg999_liveFilterOwnsRoomList(adapter) ||
        (id)adapter.dataSource != owner) return nativeObjects;
    BOOL enabled = axs_hg999_liveFilterEffective();
    BOOL found = NO;
    id shown = axs_hg999_liveFilterRemoveObjects(nativeObjects, ^BOOL(id item) {
        return axs_hg999_liveFilterRoomItem(item);
    }, enabled, &found);
    if (found) axs_hg999_liveFilterTrack(adapter, enabled);
    return shown;
}

%hook IESLiveSaaSFeedListViewModel

- (id)objectsForListAdapter:(id)adapter {
    id nativeObjects = %orig;
    return axs_hg999_liveFilterObjectsForRoomList(self, adapter, nativeObjects);
}

%end

static BOOL axs_hg999_liveFilterShowProfileModule(UIViewController *profile, BOOL original) {
    if (!original || ![NSThread isMainThread]) return original;
    BOOL enabled = axs_hg999_liveFilterEffective();
    axs_hg999_liveFilterTrack(profile, enabled);
    return !enabled;
}

%hook SSMyUser621BaseViewController

- (BOOL)isCanShowLiveFollowCell {
    BOOL original = %orig;
    return axs_hg999_liveFilterShowProfileModule(self, original);
}

%end

%hook SSMyUser330CollectionViewController

- (BOOL)isCanShowLiveFollowCell {
    BOOL original = %orig;
    return axs_hg999_liveFilterShowProfileModule(self, original);
}

%end

static BOOL axs_hg999_liveFilterSearchRoomCard(SSSearchMainActorCollectionViewModel *item) {
    return [item isKindOfClass:objc_lookUpClass("SSSearchMainActorCollectionViewModel")] &&
        !item.isSubscribeCard && item.isLiveRoomCard && !item.video &&
        axs_hg999_liveFilterHasPreviewRoom(item.roomModel);
}

static id axs_hg999_liveFilterSearchDramaData(SSSearchMainActorCollectionView *view, id data) {
    if (![NSThread isMainThread]) return data;
    SSSearchMainActorModel *actor = view.model;
    BOOL enabled = axs_hg999_liveFilterEffective();
    BOOL found = NO;
    id shown = data;
    if ([actor isKindOfClass:objc_lookUpClass("SSSearchMainActorModel")] && actor.hasRoomOnlive) {
        shown = axs_hg999_liveFilterRemoveObjects(data, ^BOOL(id item) {
            return axs_hg999_liveFilterSearchRoomCard(item);
        }, enabled, &found);
    }
    AxsHG999SearchLiveSource *source = nil;
    if (found) {
        source = [AxsHG999SearchLiveSource new];
        source.actor = actor;
        source.items = data;
        axs_hg999_liveFilterTrack(view, enabled);
    }
    objc_setAssociatedObject(view, &axs_hg999_searchLiveSourceKey, source,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    return shown;
}

%hook SSSearchMainActorCollectionView

- (void)setModel:(id)model {
    if ([NSThread isMainThread]) {
        objc_setAssociatedObject(self, &axs_hg999_searchLiveSourceKey, nil,
                                 OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    %orig;
}

- (void)loadDramaData:(id)data {
    id shown = axs_hg999_liveFilterSearchDramaData(self, data);
    AxsHG999SearchLiveSource *source = [NSThread isMainThread]
        ? objc_getAssociatedObject(self, &axs_hg999_searchLiveSourceKey) : nil;
    %orig(shown);
    if (source && source == objc_getAssociatedObject(self, &axs_hg999_searchLiveSourceKey) &&
        source.actor && self.model == source.actor) {
        NSArray *displayed = self.dramaList;
        source.displayedItems = [displayed isKindOfClass:NSArray.class] ? displayed : nil;
    }
}

%end
