#include <assert.h>
#include <stdio.h>
#include "AxsHG999TabBarItemPolicy.h"

int main(void) {
    unsigned cases = 0;
    const double sizes[] = {320.0, 375.0, 393.0, 852.0, 1194.5};
    for (size_t count = 1; count <= 5; ++count) {
        unsigned combinations = 1u << count;
        for (unsigned native = 0; native < combinations; ++native)
        for (unsigned wanted = 0; wanted < combinations; ++wanted)
        for (unsigned enabled = 0; enabled < 2; ++enabled)
        for (size_t size = 0; size < sizeof(sizes)/sizeof(sizes[0]); ++size) {
            bool nh[5], req[5], hidden[5]; double xs[5], ws[5];
            unsigned visible = 0; bool changed = false;
            for (size_t i = 0; i < count; ++i) {
                nh[i] = (native & (1u << i)) != 0;
                req[i] = (wanted & (1u << i)) != 0;
                xs[i] = ws[i] = -999;
                bool expected = nh[i] || (enabled && req[i]);
                visible += !expected;
                changed |= !nh[i] && expected;
            }
            bool apply = axs_hg999_tabItemSlots(11.5, sizes[size], nh, req,
                count, enabled, hidden, xs, ws);
            assert(apply == changed);
            unsigned slot = 0;
            double sum = 0.0;
            for (size_t i = 0; i < count; ++i) {
                assert(hidden[i] == (nh[i] || (enabled && req[i])));
                if (!apply || hidden[i]) { assert(xs[i] == -999 && ws[i] == -999); continue; }
                double center = 11.5 + sizes[size] * ((double)slot + 0.5) / visible;
                assert(fabs(xs[i] + ws[i] * 0.5 - center) < 1e-9);
                assert(ws[i] > 0.0 && fabs(ws[i] - sizes[size] / visible) < 1e-9);
                if (slot == 0) assert(fabs(xs[i] - 11.5) < 1e-9);
                sum += ws[i]; ++slot;
            }
            if (apply && visible) assert(fabs(sum - sizes[size]) < 1e-9);
            ++cases;
        }
    }
    bool nh[4] = {0}, req[4] = {true, true, true, true}, out[4];
    double xs[4] = {0}, ws[4] = {0};
    assert(!axs_hg999_tabItemSlots(0, 0, nh, req, 4, true, out, xs, ws));
    assert(!axs_hg999_tabItemSlots(0, NAN, nh, req, 4, true, out, xs, ws));
    assert(!axs_hg999_tabItemSlots(INFINITY, 393, nh, req, 4, true, out, xs, ws));
    assert(!axs_hg999_tabItemSlots(0, 393, nh, req, 0, true, out, xs, ws));
    assert(!axs_hg999_tabItemSlots(0, 393, NULL, req, 4, true, out, xs, ws));
    assert(axs_hg999_tabItemSlots(0, 393, nh, req, 4, true, out, xs, ws));
    for (size_t i=0; i<4; ++i) assert(out[i]); // 全隐藏安全，无除零。
    req[1] = false; // 未知类型默认保留也参与居中。
    assert(axs_hg999_tabItemSlots(0, 393, nh, req, 4, true, out, xs, ws));
    assert(!out[1] && xs[1] == 0 && ws[1] == 393);
    puts("PASS invalid/empty/all-hidden/unknown-preserved");
    printf("PASS %u production policy combinations (1-5 tabs, native visibility, toggles, widths)\n", cases);
    return 0;
}
