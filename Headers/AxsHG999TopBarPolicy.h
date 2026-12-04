#pragma once

#include <math.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

static inline double axs_hg999_topBarOffset(double proposed, double contentWidth, double viewportWidth) {
    if (!isfinite(proposed)) return 0;
    if (!isfinite(contentWidth) || !isfinite(viewportWidth) || contentWidth < 0 || viewportWidth <= 0)
        return proposed;
    // The owned top bar has zero adjusted insets. A viewport-sized content area
    // must not retain the old native scroll offset (observed: 31pt with 273pt/273pt).
    double maximum = fmax(0, contentWidth - viewportWidth);
    return fmin(fmax(proposed, 0), maximum);
}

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

typedef struct {
    double widths[AXS_HG999_TOP_BAR_LIMIT];
    double spacing;
    double leading;
    double trailing;
} AxsHG999TopBarMetrics;

static inline double axs_hg999_topBarContentWidth(AxsHG999TopBarPlan plan,
                                                  AxsHG999TopBarMetrics metrics,
                                                  double viewport) {
    if (!plan.visible || !plan.count || plan.count > AXS_HG999_TOP_BAR_LIMIT ||
        !isfinite(viewport) || viewport <= 0 || !isfinite(metrics.spacing) || metrics.spacing < 0 ||
        !isfinite(metrics.leading) || metrics.leading < 0 ||
        !isfinite(metrics.trailing) || metrics.trailing < 0) return NAN;
    double total = metrics.leading + metrics.trailing + (plan.visible - 1) * metrics.spacing;
    for (size_t i = 0; i < plan.count; ++i) {
        if (axs_hg999_topBarHidden(plan, i)) continue;
        if (!isfinite(metrics.widths[i]) || metrics.widths[i] <= 0) return NAN;
        total += metrics.widths[i];
    }
    return fmax(viewport, total);
}

static inline bool axs_hg999_topBarMetricsEqual(AxsHG999TopBarMetrics a,
                                                AxsHG999TopBarMetrics b, size_t count) {
    if (count > AXS_HG999_TOP_BAR_LIMIT || a.spacing != b.spacing ||
        a.leading != b.leading || a.trailing != b.trailing) return false;
    for (size_t i = 0; i < count; ++i) if (a.widths[i] != b.widths[i]) return false;
    return true;
}

static inline bool axs_hg999_topBarSlot(AxsHG999TopBarPlan plan, size_t index,
                                       double viewport, AxsHG999TopBarMetrics metrics,
                                       double *x, double *length) {
    double extent = axs_hg999_topBarContentWidth(plan, metrics, viewport);
    if (!isfinite(extent) || index >= plan.count || !x || !length) return false;
    // Keep the accepted native order, widths and spacing; center the compact
    // group as a whole, not each item in an expanded equal-width slot.
    double groupWidth = (plan.visible - 1) * metrics.spacing;
    for (size_t i = 0; i < plan.count; ++i)
        if (!axs_hg999_topBarHidden(plan, i)) groupWidth += metrics.widths[i];
    double cursor = (extent + groupWidth) / 2;
    for (size_t end = plan.count; end > 0; --end) {
        size_t i = end - 1;
        bool hidden = axs_hg999_topBarHidden(plan, i);
        if (!hidden) cursor -= metrics.widths[i];
        if (i == index) {
            *x = cursor;
            *length = hidden ? 0 : metrics.widths[i];
            return true;
        }
        if (!hidden) cursor -= metrics.spacing;
    }
    return false;
}
