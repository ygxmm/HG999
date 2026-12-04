#pragma once

#include <math.h>

// 页槽大小和素材方向不是一回事；原生 section/container 和跳页必须使用同一页高。
static inline double axs_hg999_feedPageHeight(int enabled, int activeHomeList,
                                               double nativeWidth, double nativeHeight,
                                               double viewportWidth, double viewportHeight) {
    if (!enabled || !activeHomeList ||
        !isfinite(nativeWidth) || !isfinite(nativeHeight) ||
        !isfinite(viewportWidth) || !isfinite(viewportHeight) ||
        nativeWidth <= 0.0 || nativeHeight <= 0.0 ||
        viewportWidth <= 0.0 || viewportHeight <= viewportWidth ||
        fabs(nativeWidth - viewportWidth) > 0.5 || nativeHeight > viewportHeight + 0.5) {
        return nativeHeight;
    }
    return viewportHeight;
}
