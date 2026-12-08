#pragma once
#include <stdbool.h>

// 只追加否决，不把原生因清屏、弹层或溢出隐藏的元素强行显示。
static inline bool hg999_homeElementShouldDisplay(bool nativeDisplay,
                                                       bool configured,
                                                       bool homeBound,
                                                       bool recognized) {
    return nativeDisplay && !(configured && homeBound && recognized);
}

typedef enum {
    HG999HomeReasonOther,
    HG999HomeReasonRank,
    HG999HomeReasonCircle,
    HG999HomeReasonNoRoute,
} HG999HomeReasonRoute;

// 圈子入口可由旧广告过滤或首页专用开关独立隐藏。
static inline bool hg999_homeCircleFilterEnabled(bool filterFeaturedAds, bool hideHomeCircle) {
    return filterFeaturedAds || hideHomeCircle;
}

// 红果 7.4.7.32 的三类推荐横条复用同一显示入口，各自读取独立开关。
static inline bool hg999_homeReasonMatchesEnabledFilter(
    int recType, long long dataType, HG999HomeReasonRoute route,
    bool hideRank, bool filterCircle, bool hideSeries) {
    return dataType == 1 &&
        ((hideRank && recType == 9 && route == HG999HomeReasonRank) ||
         (filterCircle && recType == 53 && route == HG999HomeReasonCircle) ||
         (hideSeries && recType == 15 && route == HG999HomeReasonNoRoute));
}

// 推荐横条可没有自己的视频 ID，此时只接受当前卡片原生持有的同一模型。
static inline bool hg999_homeReasonBelongsToCard(bool hasReasonVideoId,
                                                     bool sameVideoId,
                                                     bool cardOwnsReason) {
    return hasReasonVideoId ? sameVideoId : cardOwnsReason;
}

// 仅在相应原生刷新将被实际执行时消费；未就绪项保留待恢复位。
static inline unsigned long hg999_homePendingAfterRefreshBegins(
    unsigned long pending, unsigned long element) {
    return pending & ~element;
}
