#pragma once

#include <math.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

static inline double hg999_topBarOffset(double proposed, double contentWidth, double viewportWidth) {
    if (!isfinite(proposed)) return 0;
    if (!isfinite(contentWidth) || !isfinite(viewportWidth) || contentWidth < 0 || viewportWidth <= 0)
        return proposed;
    // 模块接管的顶部栏 adjusted insets 为零。内容区域宽度等于视口时，不应保留旧的原生滚动偏移（观测值：宽高均为 273pt 时偏移为 31pt）。
    double maximum = fmax(0, contentWidth - viewportWidth);
    return fmin(fmax(proposed, 0), maximum);
}

#define HG999_TOP_BAR_LIMIT 16
// 配置项身份，位于原生 int 类型之外，不代表或写入任何原生栏目编号。
#define HG999_TOP_BAR_NOVEL_OPTION INT64_MIN

static inline bool hg999_topBarOptionRequested(bool nativeHidden, bool novelMatch,
                                                bool novelConfigured, bool novelHidden) {
    return novelMatch && novelConfigured ? novelHidden : nativeHidden;
}

typedef struct {
    uint32_t hidden;
    size_t count;
    size_t visible;
} HG999TopBarPlan;

static inline HG999TopBarPlan hg999_topBarPlan(const int *types, size_t count,
                                                    uint32_t requested) {
    if (!types || count == 0 || count > HG999_TOP_BAR_LIMIT) return (HG999TopBarPlan){0, 0, 0};
    size_t fallback = 0, visible = 0;
    uint32_t hidden = requested & ((1u << count) - 1u);
    for (size_t i = 0; i < count; ++i) {
        for (size_t j = 0; j < i; ++j) if (types[j] == types[i]) return (HG999TopBarPlan){0, 0, 0};
        if (types[i] == 16) fallback = i;
        if (!(hidden & (1u << i))) ++visible;
    }
    if (!visible) { hidden &= ~(1u << fallback); visible = 1; }
    return (HG999TopBarPlan){hidden, count, visible};
}

static inline bool hg999_topBarHidden(HG999TopBarPlan plan, size_t index) {
    return index < plan.count && (plan.hidden & (1u << index));
}

static inline bool hg999_canWriteTopBarOption(HG999TopBarPlan plan, size_t index,
                                               bool known, bool hidden) {
    // 未下发的已知项只保存偏好，不影响当前页面；未知身份不接受盲写。
    if (index >= plan.count) return known;
    return !hidden || plan.visible > 1 || hg999_topBarHidden(plan, index);
}

typedef struct {
    double widths[HG999_TOP_BAR_LIMIT];
    double spacing;
    double leading;
    double trailing;
} HG999TopBarMetrics;

static inline double hg999_topBarContentWidth(HG999TopBarPlan plan,
                                                  HG999TopBarMetrics metrics,
                                                  double viewport) {
    if (!plan.visible || !plan.count || plan.count > HG999_TOP_BAR_LIMIT ||
        !isfinite(viewport) || viewport <= 0 || !isfinite(metrics.spacing) || metrics.spacing < 0 ||
        !isfinite(metrics.leading) || metrics.leading < 0 ||
        !isfinite(metrics.trailing) || metrics.trailing < 0) return NAN;
    double total = metrics.leading + metrics.trailing + (plan.visible - 1) * metrics.spacing;
    for (size_t i = 0; i < plan.count; ++i) {
        if (hg999_topBarHidden(plan, i)) continue;
        if (!isfinite(metrics.widths[i]) || metrics.widths[i] <= 0) return NAN;
        total += metrics.widths[i];
    }
    return fmax(viewport, total);
}

static inline bool hg999_topBarMetricsEqual(HG999TopBarMetrics a,
                                                HG999TopBarMetrics b, size_t count) {
    if (count > HG999_TOP_BAR_LIMIT || a.spacing != b.spacing ||
        a.leading != b.leading || a.trailing != b.trailing) return false;
    for (size_t i = 0; i < count; ++i) if (a.widths[i] != b.widths[i]) return false;
    return true;
}

static inline bool hg999_topBarSlot(HG999TopBarPlan plan, size_t index,
                                       double viewport, HG999TopBarMetrics metrics,
                                       double *x, double *length) {
    double extent = hg999_topBarContentWidth(plan, metrics, viewport);
    if (!isfinite(extent) || index >= plan.count || !x || !length) return false;
    // 保持已确认的原生顺序、宽度和间距；将紧凑组整体居中，而不是把每个项目分别放进扩展后的等宽槽位中。
    double groupWidth = (plan.visible - 1) * metrics.spacing;
    for (size_t i = 0; i < plan.count; ++i)
        if (!hg999_topBarHidden(plan, i)) groupWidth += metrics.widths[i];
    double cursor = (extent + groupWidth) / 2;
    for (size_t end = plan.count; end > 0; --end) {
        size_t i = end - 1;
        bool hidden = hg999_topBarHidden(plan, i);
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
