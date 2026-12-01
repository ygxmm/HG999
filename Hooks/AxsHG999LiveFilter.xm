#import <objc/message.h>
#import <objc/runtime.h>

#import "AxsHG999Private.h"
#import "AxsHG999LiveFilterPolicy.h"

static BOOL axs_hg999_liveFilterIsKind(id object, const char *name) {
    Class cls = objc_lookUpClass(name);
    return cls && [object isKindOfClass:cls];
}

static id axs_hg999_liveFilterRead(id object, SEL selector) {
    return [object respondsToSelector:selector]
        ? ((id (*)(id, SEL))objc_msgSend)(object, selector) : nil;
}

static BOOL axs_hg999_liveFilterFlag(id object, SEL selector) {
    return [object respondsToSelector:selector] &&
        ((BOOL (*)(id, SEL))objc_msgSend)(object, selector);
}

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

static BOOL axs_hg999_liveFilterOwnsRoomList(id adapter) {
    return axs_hg999_liveFilterIsKind(adapter, "IGListAdapter") &&
        axs_hg999_liveFilterIsKind(axs_hg999_liveFilterRead(adapter, @selector(viewController)),
                                  "IESLiveSaaSFeedListViewController") &&
        axs_hg999_liveFilterIsKind(axs_hg999_liveFilterRead(adapter, @selector(dataSource)),
                                  "IESLiveSaaSFeedListViewModel");
}

static void axs_hg999_liveFilterRefreshTarget(id target) {
    if (axs_hg999_liveFilterOwnsRoomList(target)) {
        SEL reload = NSSelectorFromString(@"reloadDataWithCompletion:");
        if (axs_hg999_liveFilterRead(target, @selector(collectionView)) &&
            [target respondsToSelector:reload]) {
            ((void (*)(id, SEL, id))objc_msgSend)(target, reload, nil);
        }
        return;
    }
    if (axs_hg999_liveFilterIsKind(target, "SSSearchMainActorCollectionView")) {
        AxsHG999SearchLiveSource *source = objc_getAssociatedObject(target, &axs_hg999_searchLiveSourceKey);
        id actor = source.actor;
        NSArray *displayed = source.displayedItems;
        SEL load = NSSelectorFromString(@"loadDramaData:");
        if (actor && axs_hg999_liveFilterRead(target, @selector(model)) == actor &&
            displayed && axs_hg999_liveFilterRead(target, NSSelectorFromString(@"dramaList")) == displayed &&
            [target respondsToSelector:load]) {
            ((void (*)(id, SEL, id))objc_msgSend)(target, load, source.items);
        }
        return;
    }
    if (axs_hg999_liveFilterIsKind(target, "SSMyUser621BaseViewController") ||
        axs_hg999_liveFilterIsKind(target, "SSMyUser330CollectionViewController")) {
        SEL update = NSSelectorFromString(@"myUserLiveFollowCellShouldUpdate");
        if ([(UIViewController *)target isViewLoaded] && [target respondsToSelector:update]) {
            ((void (*)(id, SEL))objc_msgSend)(target, update);
        }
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
            if (queued) {
                return;
            }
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
    if (![objects isKindOfClass:[NSArray class]] || (!enabled && !found)) {
        return objects;
    }
    NSArray *native = (NSArray *)objects;
    NSMutableIndexSet *hidden = nil;
    for (NSUInteger i = 0; i < native.count; ++i) {
        if (!match(native[i])) {
            continue;
        }
        if (found) {
            *found = YES;
        }
        if (!axs_hg999_liveFilterShouldHide(enabled, true)) {
            return objects;
        }
        if (!hidden) {
            hidden = [NSMutableIndexSet indexSet];
        }
        [hidden addIndex:i];
    }
    if (!hidden) {
        return objects;
    }
    NSMutableArray *visible = [native mutableCopy];
    [visible removeObjectsAtIndexes:hidden];
    return [native isKindOfClass:[NSMutableArray class]] ? visible : [visible copy];
}

static BOOL axs_hg999_liveFilterHasPreviewRoom(id room) {
    Class liveRoomClass = objc_lookUpClass("SSLiveRoomModel");
    if (!liveRoomClass || [room class] != liveRoomClass) {
        return NO;
    }
    id identifier = axs_hg999_liveFilterRead(room, NSSelectorFromString(@"roomId"));
    id stream = axs_hg999_liveFilterRead(room, NSSelectorFromString(@"rawStreamData"));
    return [identifier isKindOfClass:[NSNumber class]] && [identifier longLongValue] > 0 &&
        [stream isKindOfClass:[NSString class]] && [stream length] > 0;
}

static BOOL axs_hg999_liveFilterPreviewModel(id model, const char *className) {
    return axs_hg999_liveFilterIsKind(model, className) &&
        axs_hg999_liveFilterHasPreviewRoom(axs_hg999_liveFilterRead(model, NSSelectorFromString(@"roomModel")));
}

static BOOL axs_hg999_liveFilterMixedPage(id model) {
    return axs_hg999_liveFilterIsKind(model, "FQVShortVideoListFeedPageModel") &&
        axs_hg999_liveFilterFlag(model, NSSelectorFromString(@"isFeedPageModel")) &&
        axs_hg999_liveFilterPreviewModel(axs_hg999_liveFilterRead(model, NSSelectorFromString(@"contentModel")),
                                         "SSShortVideoFeedLiveContentModel");
}

static id axs_hg999_liveFilterMixedModels(id viewModel, id objects) {
    BOOL enabled = axs_hg999_liveFilterEffective();
    if (!enabled || ![objects isKindOfClass:[NSArray class]]) {
        return objects;
    }
    id entry = axs_hg999_liveFilterRead(viewModel, NSSelectorFromString(@"initialModel"));
    id active = axs_hg999_liveFilterRead(
        axs_hg999_liveFilterRead(viewModel, NSSelectorFromString(@"listVCContext")),
        NSSelectorFromString(@"currentModel"));
    // 保留原生正在进入或播放的项，不让初始定位和连续播放失去锚点。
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
            axs_hg999_liveFilterPreviewModel(model, "SSShortVideoFeedLiveInsertModel"))) {
        %orig;
    }
}

%end

// 只在直播房间专用模型上读取新版声明的字段，不猜测 status 枚举。
static BOOL axs_hg999_liveFilterHasRoomStream(id room) {
    BOOL standalone = axs_hg999_liveFilterIsKind(room, "SSLiveRoomData") ||
        axs_hg999_liveFilterIsKind(room, "SSLiveData");
    SEL identifier = NSSelectorFromString(@"roomId");
    if (!standalone || ![room respondsToSelector:identifier] ||
        ((long long (*)(id, SEL))objc_msgSend)(room, identifier) <= 0) {
        return NO;
    }
    id stream = axs_hg999_liveFilterRead(room, NSSelectorFromString(@"rawStreamData"));
    return [stream isKindOfClass:[NSString class]] && [stream length] > 0;
}

static BOOL axs_hg999_liveFilterTwoColumnRoom(id item) {
    return axs_hg999_liveFilterIsKind(item, "SSVDLiveRoom2ColumnModel") &&
        axs_hg999_liveFilterHasRoomStream(axs_hg999_liveFilterRead(item, NSSelectorFromString(@"liveData")));
}

%hook SSVDLiveRoom2ColumnModel

+ (id)modelsWithUnlimitedCellViewData:(id)data {
    id native = %orig;
    return axs_hg999_liveFilterRemoveObjects(native, ^BOOL(id item) {
        return axs_hg999_liveFilterTwoColumnRoom(item);
    }, axs_hg999_liveFilterEffective(), NULL);
}

%end

static BOOL axs_hg999_liveFilterShopRoomColumn(id item) {
    if (!axs_hg999_liveFilterIsKind(item, "SSBizShopLiveColumnCellData")) {
        return NO;
    }
    id card = axs_hg999_liveFilterRead(item, NSSelectorFromString(@"card"));
    id rooms = axs_hg999_liveFilterRead(card, NSSelectorFromString(@"liveData"));
    if (!axs_hg999_liveFilterIsKind(card, "SSContainerColumnLiveSquare") ||
        ![rooms isKindOfClass:[NSArray class]] || [rooms count] == 0) {
        return NO;
    }
    for (id room in (NSArray *)rooms) {
        if (!axs_hg999_liveFilterHasRoomStream(room)) {
            return NO;
        }
    }
    return YES;
}

// 只修改刚创建的区块；用原生按 ID 删除路径维护区块内部索引。
static void axs_hg999_liveFilterShopSection(id section) {
    SEL remove = NSSelectorFromString(@"deleteCellDatasByCellIds:");
    id objects = axs_hg999_liveFilterRead(section, NSSelectorFromString(@"datas"));
    if (![section respondsToSelector:remove] || ![objects isKindOfClass:[NSArray class]]) {
        return;
    }
    NSCountedSet *counts = [NSCountedSet new];
    NSMutableArray *candidates = [NSMutableArray array];
    SEL identifier = NSSelectorFromString(@"cellId");
    for (id item in (NSArray *)objects) {
        id key = axs_hg999_liveFilterRead(item, identifier);
        if (![key isKindOfClass:[NSString class]] || [key length] == 0) {
            continue;
        }
        [counts addObject:key];
        if (axs_hg999_liveFilterShopRoomColumn(item)) {
            [candidates addObject:key];
        }
    }
    NSMutableArray *unique = [NSMutableArray array];
    for (NSString *key in candidates) {
        if ([counts countForObject:key] == 1) {
            [unique addObject:key];
        }
    }
    if (unique.count > 0) {
        ((id (*)(id, SEL, id))objc_msgSend)(section, remove, unique);
    }
}

%hook FQDynamicCellSection

- (id)initWithSectionData:(id)data sceneId:(id)scene {
    id section = %orig;
    if (axs_hg999_liveFilterEffective()) {
        axs_hg999_liveFilterShopSection(section);
    }
    return section;
}

%end

static BOOL axs_hg999_liveFilterRoomItem(id item) {
    if (!axs_hg999_liveFilterIsKind(item, "IESLiveSaaSFeedRoomItem") ||
        ![item respondsToSelector:@selector(isLiveEnd)] ||
        axs_hg999_liveFilterFlag(item, @selector(isLiveEnd))) {
        return NO;
    }
    id room = axs_hg999_liveFilterRead(item, NSSelectorFromString(@"room"));
    return axs_hg999_liveFilterIsKind(room, "HTSLiveRoom") &&
        [room respondsToSelector:@selector(isReplay)] && [room respondsToSelector:@selector(replay)] &&
        !axs_hg999_liveFilterFlag(room, @selector(isReplay)) &&
        !axs_hg999_liveFilterFlag(room, @selector(replay));
}

static id axs_hg999_liveFilterObjectsForRoomList(id owner, id adapter, id nativeObjects) {
    if (![NSThread isMainThread] || !axs_hg999_liveFilterOwnsRoomList(adapter) ||
        axs_hg999_liveFilterRead(adapter, @selector(dataSource)) != owner) {
        return nativeObjects;
    }
    BOOL enabled = axs_hg999_liveFilterEffective();
    BOOL found = NO;
    id shown = axs_hg999_liveFilterRemoveObjects(nativeObjects, ^BOOL(id item) {
        return axs_hg999_liveFilterRoomItem(item);
    }, enabled, &found);
    if (found) {
        axs_hg999_liveFilterTrack(adapter, enabled);
    }
    return shown;
}

%hook IESLiveSaaSFeedListViewModel

- (id)objectsForListAdapter:(id)adapter {
    id nativeObjects = %orig;
    return axs_hg999_liveFilterObjectsForRoomList(self, adapter, nativeObjects);
}

%end

static BOOL axs_hg999_liveFilterShowProfileModule(id profile, BOOL original) {
    if (!original || ![NSThread isMainThread]) {
        return original;
    }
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

static BOOL axs_hg999_liveFilterSearchRoomCard(id item) {
    return axs_hg999_liveFilterIsKind(item, "SSSearchMainActorCollectionViewModel") &&
        [item respondsToSelector:@selector(isSubscribeCard)] &&
        !axs_hg999_liveFilterFlag(item, @selector(isSubscribeCard)) &&
        axs_hg999_liveFilterFlag(item, @selector(isLiveRoomCard)) &&
        !axs_hg999_liveFilterRead(item, NSSelectorFromString(@"video")) &&
        axs_hg999_liveFilterHasPreviewRoom(axs_hg999_liveFilterRead(item, NSSelectorFromString(@"roomModel")));
}

static id axs_hg999_liveFilterSearchDramaData(id view, id data) {
    if (![NSThread isMainThread]) {
        return data;
    }
    id actor = axs_hg999_liveFilterRead(view, @selector(model));
    BOOL enabled = axs_hg999_liveFilterEffective();
    BOOL found = NO;
    id shown = data;
    if (axs_hg999_liveFilterIsKind(actor, "SSSearchMainActorModel") &&
        axs_hg999_liveFilterFlag(actor, NSSelectorFromString(@"hasRoomOnlive"))) {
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
        source.actor && axs_hg999_liveFilterRead(self, @selector(model)) == source.actor) {
        id displayed = axs_hg999_liveFilterRead(self, NSSelectorFromString(@"dramaList"));
        source.displayedItems = [displayed isKindOfClass:[NSArray class]] ? displayed : nil;
    }
}

%end
