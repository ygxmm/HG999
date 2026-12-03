#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <math.h>

// 纯决策入口：不删除原生条目，不改 type/选择下标，只重排当前原生可见按钮。
// count 为原生物理顺序；调用方保留每项的 y/height 与原生点击处理。
static inline bool axs_hg999_tabItemSlots(double x, double width,
    const bool *nativeHidden, const bool *requestedHidden, size_t count,
    bool enabled, bool *hidden, double *origins, double *widths) {
    if (!nativeHidden || !requestedHidden || !hidden || !origins || !widths ||
        count == 0 || !isfinite(x) || !isfinite(width) || width <= 0.0) return false;
    size_t visible = 0;
    bool changed = false;
    for (size_t i = 0; i < count; ++i) {
        hidden[i] = nativeHidden[i] || (enabled && requestedHidden[i]);
        changed |= !nativeHidden[i] && hidden[i];
        if (!hidden[i]) ++visible;
    }
    if (!changed) return false; // 未隐藏任何原生可见项时完全使用原生布局。
    size_t position = 0;
    for (size_t i = 0; i < count; ++i) {
        if (hidden[i]) continue;
        double left = x + width * (double)position / (double)visible;
        double right = x + width * (double)(position + 1) / (double)visible;
        origins[i] = left;
        widths[i] = right - left;
        ++position;
    }
    return true; // 全部隐藏时 visible=0，没有除法，也不改变栏高。
}
