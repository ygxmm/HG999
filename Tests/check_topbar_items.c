#include <assert.h>
#include <math.h>
#include <stdio.h>
#include "AxsHG999TopBarPolicy.h"

static void check(int *types, double bounds, double minimum) {
    for (uint32_t mask = 0; mask <= 31; ++mask) {
        AxsHG999TopBarPlan plan = axs_hg999_topBarPlan(types, 5, mask);
        assert(plan.count == 5 && plan.visible > 0);
        double end = 0, found = 0;
        for (size_t i = 0; i < 5; ++i) {
            double x, width;
            const bool visible = mask == 31 ? types[i] == 16 : !(mask & (1u << i));
            assert(axs_hg999_topBarSlot(plan, i, bounds, minimum, &x, &width));
            assert(fabs(x - end) < 1e-9);
            assert(visible == !axs_hg999_topBarHidden(plan, i));
            if (visible) {
                assert(fabs(width - fmax(bounds / plan.visible, minimum)) < 1e-9);
                ++found;
                end = x + width;
            } else assert(width == 0);
        }
        assert(found == plan.visible);
        assert(fabs(end - fmax(bounds, minimum * found)) < 1e-9);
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
    assert(!axs_hg999_topBarSlot(axs_hg999_topBarPlan(native, 5, 3), 5, 273, 48, &x, &width));
    assert(!axs_hg999_topBarSlot(axs_hg999_topBarPlan(native, 5, 3), 0, NAN, 48, &x, &width));
    double testWidths[] = {180, 273, 373.25};
    for (size_t i = 0; i < sizeof(testWidths) / sizeof(testWidths[0]); ++i) {
        check(native, testWidths[i], 48);
        check(reordered, testWidths[i], 48);
    }
    puts("PASS top bar: 192 combinations; hidden items retain native indices, remaining slots packed, at least one item visible");
}
