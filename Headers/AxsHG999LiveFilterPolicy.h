#pragma once

#include <stdbool.h>

// 配置和正向类型确认必须同时成立，未知项目始终保留。
static inline bool axs_hg999_liveFilterShouldHide(bool enabled, bool confirmedLive) {
    return enabled && confirmedLive;
}
