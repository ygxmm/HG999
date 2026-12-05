#pragma once
#include <stdbool.h>

// 只追加否决，不把原生因清屏、弹层或溢出隐藏的元素强行显示。
static inline bool axs_hg999_homeElementShouldDisplay(bool nativeDisplay,
                                                       bool configured,
                                                       bool homeBound,
                                                       bool recognized) {
    return nativeDisplay && !(configured && homeBound && recognized);
}

typedef enum {
    AxsHG999HomeReasonOther,
    AxsHG999HomeReasonRank,
    AxsHG999HomeReasonCircle,
} AxsHG999HomeReasonRoute;

// 红果 7.4.7.32 的榜单与圈子入口分别匹配类型、路由和各自的开关。
static inline bool axs_hg999_homeReasonMatchesEnabledFilter(
    int recType, long long dataType, AxsHG999HomeReasonRoute route,
    bool hideRank, bool filterCircle) {
    return dataType == 1 &&
        ((hideRank && recType == 9 && route == AxsHG999HomeReasonRank) ||
         (filterCircle && recType == 53 && route == AxsHG999HomeReasonCircle));
}

// 推荐横条可没有自己的视频 ID，此时只接受当前卡片原生持有的同一模型。
static inline bool axs_hg999_homeReasonBelongsToCard(bool hasReasonVideoId,
                                                     bool sameVideoId,
                                                     bool cardOwnsReason) {
    return hasReasonVideoId ? sameVideoId : cardOwnsReason;
}

// 仅在相应原生刷新将被实际执行时消费；未就绪项保留待恢复位。
static inline unsigned long axs_hg999_homePendingAfterRefreshBegins(
    unsigned long pending, unsigned long element) {
    return pending & ~element;
}
