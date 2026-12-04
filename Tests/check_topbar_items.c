#include <assert.h>
#include <math.h>
#include <stdio.h>
#include "AxsHG999TopBarPolicy.h"

static AxsHG999TopBarMetrics metricsFor(int *types) {
    AxsHG999TopBarMetrics metrics = {.spacing = 24, .leading = 16, .trailing = 16};
    for (size_t i = 0; i < 5; ++i) metrics.widths[i] = types[i] == 39 ? 48 : 32;
    return metrics;
}

static void check(int *types, double bounds) {
    AxsHG999TopBarMetrics metrics = metricsFor(types);
    for (uint32_t mask = 0; mask <= 31; ++mask) {
        AxsHG999TopBarPlan plan = axs_hg999_topBarPlan(types, 5, mask);
        assert(plan.count == 5 && plan.visible > 0);
        double end = 0, found = 0, start = NAN;
        double extent = axs_hg999_topBarContentWidth(plan, metrics, bounds);
        for (size_t i = 0; i < 5; ++i) {
            double x, width;
            const bool visible = mask == 31 ? types[i] == 16 : !(mask & (1u << i));
            assert(axs_hg999_topBarSlot(plan, i, bounds, metrics, &x, &width));
            assert(visible == !axs_hg999_topBarHidden(plan, i));
            if (visible) {
                assert(width == metrics.widths[i]); // native widths, never stretched
                if (found) assert(fabs(x - end - metrics.spacing) < 1e-9);
                else start = x;
                ++found;
                end = x + width;
            } else assert(width == 0);
        }
        assert(found == plan.visible);
        assert(fabs(start + end - extent) < 1e-9); // equal empty space on both sides
    }
}

int main(void) {
    int native[] = {55,45,36,39,16};
    int reordered[] = {16,36,45,55,39};
    int duplicate[] = {16,16};
    int alternate[] = {55,39};
    assert(axs_hg999_topBarPlan(NULL, 5, 0).count == 0);
    assert(axs_hg999_topBarPlan(native, 0, 0).count == 0);
    assert(axs_hg999_topBarPlan(native, 17, 0).count == 0);
    assert(axs_hg999_topBarPlan(duplicate, 2, 2).count == 0);
    assert(axs_hg999_topBarPlan(alternate, 2, 3).hidden == 2);
    assert(axs_hg999_topBarPlan(native, 1, 1).hidden == 0);
    double x, width;
    AxsHG999TopBarMetrics metrics = metricsFor(native);
    assert(!axs_hg999_topBarSlot(axs_hg999_topBarPlan(native, 5, 3), 5, 273, metrics, &x, &width));
    assert(!axs_hg999_topBarSlot(axs_hg999_topBarPlan(native, 5, 3), 0, NAN, metrics, &x, &width));
    double testWidths[] = {180, 273, 373.25};
    for (size_t i = 0; i < sizeof(testWidths) / sizeof(testWidths[0]); ++i) {
        check(native, testWidths[i]);
        check(reordered, testWidths[i]);
    }
    // Reproduce the measured v58 state: content and viewport are both 273pt,
    // but the old five-tab native selection left contentOffset.x == 31pt.
    double offsets[] = {-31, 0, 31, 127, NAN, INFINITY};
    for (unsigned mask = 1; mask < 32; ++mask) {
        AxsHG999TopBarPlan plan = axs_hg999_topBarPlan(native, 5, mask);
        for (size_t k = 0; k < sizeof(offsets) / sizeof(offsets[0]); ++k) {
            double offset = axs_hg999_topBarOffset(offsets[k], 273, 273);
            assert(offset == 0);
            double previousEnd = NAN;
            for (size_t i = 0; i < plan.count; ++i) {
                if (axs_hg999_topBarHidden(plan, i)) continue;
                assert(axs_hg999_topBarSlot(plan, i, 273, metrics, &x, &width));
                assert(width == metrics.widths[i]);
                if (isfinite(previousEnd)) assert(fabs(x - previousEnd - metrics.spacing) < 1e-9);
                previousEnd = x + width - offset;
            }
            double groupWidth = (plan.visible - 1) * metrics.spacing;
            for (size_t i = 0; i < plan.count; ++i)
                if (!axs_hg999_topBarHidden(plan, i)) groupWidth += metrics.widths[i];
            assert(fabs(previousEnd - (273 + groupWidth) / 2) < 1e-9);
        }
    }
    assert(axs_hg999_topBarOffset(31, 273, 273) == 0);
    assert(axs_hg999_topBarOffset(31, 400, 273) == 31); // legitimate overflow can still scroll
    assert(axs_hg999_topBarOffset(999, 400, 273) == 127);
    assert(axs_hg999_topBarOffset(-31, 400, 273) == 0);
    // Unequal native edge insets must not bias the centered group. Exercise
    // hide/restore sequences including one visible item and overflow viewports.
    metrics.trailing = 26.75;
    uint32_t sequence[] = {1, 3, 7, 15, 7, 3, 1};
    for (size_t k = 0; k < sizeof(sequence) / sizeof(sequence[0]); ++k) {
        AxsHG999TopBarPlan p = axs_hg999_topBarPlan(native, 5, sequence[k]);
        double first = NAN, last = NAN;
        for (size_t i = 0; i < p.count; ++i) {
            if (axs_hg999_topBarHidden(p, i)) continue;
            assert(axs_hg999_topBarSlot(p, i, 273, metrics, &x, &width));
            if (!isfinite(first)) first = x;
            last = x + width;
        }
        assert(fabs(first + last - 273) < 1e-9);
    }
    puts("PASS top bar: 192 centered compact geometry combinations, hide/restore and residual-offset regressions");
}
