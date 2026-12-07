#include <assert.h>
#include <math.h>
#include <stdio.h>
#include "HG999TopBarPolicy.h"

static HG999TopBarMetrics metricsFor(int *types) {
    HG999TopBarMetrics metrics = {.spacing = 24, .leading = 16, .trailing = 16};
    for (size_t i = 0; i < 5; ++i) metrics.widths[i] = types[i] == 39 ? 48 : 32;
    return metrics;
}

static void check(int *types, double bounds) {
    HG999TopBarMetrics metrics = metricsFor(types);
    for (uint32_t mask = 0; mask <= 31; ++mask) {
        HG999TopBarPlan plan = hg999_topBarPlan(types, 5, mask);
        assert(plan.count == 5 && plan.visible > 0);
        double end = 0, found = 0, start = NAN;
        double extent = hg999_topBarContentWidth(plan, metrics, bounds);
        for (size_t i = 0; i < 5; ++i) {
            double x, width;
            const bool visible = mask == 31 ? types[i] == 16 : !(mask & (1u << i));
            assert(hg999_topBarSlot(plan, i, bounds, metrics, &x, &width));
            assert(visible == !hg999_topBarHidden(plan, i));
            if (visible) {
                assert(width == metrics.widths[i]); // 原生宽度，不拉伸
                if (found) assert(fabs(x - end - metrics.spacing) < 1e-9);
                else start = x;
                ++found;
                end = x + width;
            } else assert(width == 0);
        }
        assert(found == plan.visible);
        assert(fabs(start + end - extent) < 1e-9); // 两侧留白相等
    }
}

int main(void) {
    int native[] = {55,45,36,39,16};
    int reordered[] = {16,36,45,55,39};
    int duplicate[] = {16,16};
    int alternate[] = {55,39};
    assert(hg999_topBarPlan(NULL, 5, 0).count == 0);
    assert(hg999_topBarPlan(native, 0, 0).count == 0);
    assert(hg999_topBarPlan(native, 17, 0).count == 0);
    assert(hg999_topBarPlan(duplicate, 2, 2).count == 0);
    assert(hg999_topBarPlan(alternate, 2, 3).hidden == 2);
    assert(hg999_topBarPlan(native, 1, 1).hidden == 0);
    assert(HG999_TOP_BAR_NOVEL_OPTION < INT32_MIN);
    // 小说仅覆盖唯一命中的原生模型；未配置时沿用已有按类型保存的偏好。
    for (int original = 0; original < 2; ++original)
        for (int matched = 0; matched < 2; ++matched)
            for (int configured = 0; configured < 2; ++configured)
                for (int requested = 0; requested < 2; ++requested)
                    assert(hg999_topBarOptionRequested(original, matched, configured, requested) ==
                        (matched && configured ? requested : original));
    // 缺席的已知项可预存，陌生编号不可盲写；已加载项至少保留一个。
    HG999TopBarPlan absent = hg999_topBarPlan(NULL, 0, 0);
    assert(hg999_canWriteTopBarOption(absent, SIZE_MAX, true, true));
    assert(hg999_canWriteTopBarOption(absent, SIZE_MAX, true, false));
    assert(!hg999_canWriteTopBarOption(absent, SIZE_MAX, false, true));
    assert(!hg999_canWriteTopBarOption(absent, SIZE_MAX, false, false));
    for (uint32_t mask = 0; mask < 32; ++mask) {
        HG999TopBarPlan plan = hg999_topBarPlan(native, 5, mask);
        for (size_t index = 0; index < plan.count; ++index) {
            assert(hg999_canWriteTopBarOption(plan, index, false, false));
            bool mayHide = plan.visible > 1 || hg999_topBarHidden(plan, index);
            assert(hg999_canWriteTopBarOption(plan, index, true, true) == mayHide);
            assert(hg999_canWriteTopBarOption(plan, index, false, true) == mayHide);
        }
        assert(hg999_canWriteTopBarOption(plan, SIZE_MAX, true, true));
        assert(!hg999_canWriteTopBarOption(plan, SIZE_MAX, false, true));
    }
    double x, width;
    HG999TopBarMetrics metrics = metricsFor(native);
    assert(!hg999_topBarSlot(hg999_topBarPlan(native, 5, 3), 5, 273, metrics, &x, &width));
    assert(!hg999_topBarSlot(hg999_topBarPlan(native, 5, 3), 0, NAN, metrics, &x, &width));
    double testWidths[] = {180, 273, 373.25};
    for (size_t i = 0; i < sizeof(testWidths) / sizeof(testWidths[0]); ++i) {
        check(native, testWidths[i]);
        check(reordered, testWidths[i]);
    }
    // 重现测得的 v58 状态：内容宽度和视口宽度均为 273pt，
    // 但旧的五标签原生选择使 contentOffset.x 保持为 31pt.
    double offsets[] = {-31, 0, 31, 127, NAN, INFINITY};
    for (unsigned mask = 1; mask < 32; ++mask) {
        HG999TopBarPlan plan = hg999_topBarPlan(native, 5, mask);
        for (size_t k = 0; k < sizeof(offsets) / sizeof(offsets[0]); ++k) {
            double offset = hg999_topBarOffset(offsets[k], 273, 273);
            assert(offset == 0);
            double previousEnd = NAN;
            for (size_t i = 0; i < plan.count; ++i) {
                if (hg999_topBarHidden(plan, i)) continue;
                assert(hg999_topBarSlot(plan, i, 273, metrics, &x, &width));
                assert(width == metrics.widths[i]);
                if (isfinite(previousEnd)) assert(fabs(x - previousEnd - metrics.spacing) < 1e-9);
                previousEnd = x + width - offset;
            }
            double groupWidth = (plan.visible - 1) * metrics.spacing;
            for (size_t i = 0; i < plan.count; ++i)
                if (!hg999_topBarHidden(plan, i)) groupWidth += metrics.widths[i];
            assert(fabs(previousEnd - (273 + groupWidth) / 2) < 1e-9);
        }
    }
    assert(hg999_topBarOffset(31, 273, 273) == 0);
    assert(hg999_topBarOffset(31, 400, 273) == 31); // 合法的溢出仍可滚动
    assert(hg999_topBarOffset(999, 400, 273) == 127);
    assert(hg999_topBarOffset(-31, 400, 273) == 0);
    // 原生两侧 inset 不相等时，不能因此偏移居中组。测试
    // 隐藏/恢复序列，包括仅一项可见及视口溢出的情况。
    metrics.trailing = 26.75;
    uint32_t sequence[] = {1, 3, 7, 15, 7, 3, 1};
    for (size_t k = 0; k < sizeof(sequence) / sizeof(sequence[0]); ++k) {
        HG999TopBarPlan p = hg999_topBarPlan(native, 5, sequence[k]);
        double first = NAN, last = NAN;
        for (size_t i = 0; i < p.count; ++i) {
            if (hg999_topBarHidden(p, i)) continue;
            assert(hg999_topBarSlot(p, i, 273, metrics, &x, &width));
            if (!isfinite(first)) first = x;
            last = x + width;
        }
        assert(fabs(first + last - 273) < 1e-9);
    }
    puts("PASS top bar: 192 centered compact geometry combinations, hide/restore and residual-offset regressions");
}
