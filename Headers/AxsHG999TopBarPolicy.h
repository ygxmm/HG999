#pragma once

#include <math.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define AXS_HG999_TOP_BAR_LIMIT 16

typedef struct {
    uint32_t hidden;
    size_t count;
    size_t visible;
} AxsHG999TopBarPlan;

static inline AxsHG999TopBarPlan axs_hg999_topBarPlan(const int *types, size_t count,
                                                    uint32_t requested) {
    if (!types || count == 0 || count > AXS_HG999_TOP_BAR_LIMIT) return (AxsHG999TopBarPlan){0, 0, 0};
    size_t fallback = 0, visible = 0;
    uint32_t hidden = requested & ((1u << count) - 1u);
    for (size_t i = 0; i < count; ++i) {
        for (size_t j = 0; j < i; ++j) if (types[j] == types[i]) return (AxsHG999TopBarPlan){0, 0, 0};
        if (types[i] == 16) fallback = i;
        if (!(hidden & (1u << i))) ++visible;
    }
    if (!visible) { hidden &= ~(1u << fallback); visible = 1; }
    return (AxsHG999TopBarPlan){hidden, count, visible};
}

static inline bool axs_hg999_topBarHidden(AxsHG999TopBarPlan plan, size_t index) {
    return index < plan.count && (plan.hidden & (1u << index));
}

static inline bool axs_hg999_topBarSlot(AxsHG999TopBarPlan plan, size_t index,
                                       double width, double minimum, double *x, double *length) {
    if (!plan.visible || index >= plan.count || !isfinite(width) || width <= 0 ||
        !isfinite(minimum) || minimum < 0) return false;
    const double slot = fmax(width / plan.visible, minimum);
    size_t rank = 0;
    for (size_t i = 0; i < index; ++i) if (!axs_hg999_topBarHidden(plan, i)) ++rank;
    *x = rank * slot;
    *length = axs_hg999_topBarHidden(plan, index) ? 0 : slot;
    return true;
}
