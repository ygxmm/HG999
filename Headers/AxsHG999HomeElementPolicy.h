#pragma once
#include <stdbool.h>

// 只追加否决，不把原生因清屏、弹层或溢出隐藏的元素强行显示。
static inline bool axs_hg999_homeElementShouldDisplay(bool nativeDisplay,
                                                       bool configured,
                                                       bool homeBound,
                                                       bool recognized) {
    return nativeDisplay && !(configured && homeBound && recognized);
}

// Eggplant 7.4.7.32 同一可见榜单的 typed model：recType=9、dataType=1。
// 同时要求已解析的 mainRank 路由；未知推荐理由保持原生。
static inline bool axs_hg999_homeRankIsRecognized(int recType, long long dataType,
                                                  bool rankRoute) {
    return recType == 9 && dataType == 1 && rankRoute;
}

// 收藏月榜可没有自己的视频 ID，此时只接受当前卡片原生持有的同一模型。
static inline bool axs_hg999_homeRankBelongsToCard(bool hasReasonVideoId,
                                                   bool sameVideoId,
                                                   bool cardOwnsReason) {
    return hasReasonVideoId ? sameVideoId : cardOwnsReason;
}

// 仅在相应原生刷新将被实际执行时消费；未就绪项保留待恢复位。
static inline unsigned long axs_hg999_homePendingAfterRefreshBegins(
    unsigned long pending, unsigned long element) {
    return pending & ~element;
}
