#include <assert.h>
#include <stdio.h>
#include "../Headers/HG999DistributionBackgroundPolicy.h"

int main(void) {
    for (int mask = 0; mask < 8; ++mask) {
        bool mounted = (mask & 1) != 0;
        bool enabled = (mask & 2) != 0;
        bool fullscreen = (mask & 4) != 0;
        assert(hg999_distributionBackgroundAction(mounted, enabled, fullscreen, 0) ==
               (mask == 7 ? HG999DistributionClear : HG999DistributionRestore));
        assert(hg999_distributionBackgroundAction(mounted, enabled, fullscreen, 1) ==
               HG999DistributionDefer);
    }

    // 原生重绘期间，重入布局和关闭通知不得提交。
    assert(hg999_distributionBackgroundAction(true, true, true, 2) == HG999DistributionDefer);
    assert(hg999_distributionBackgroundAction(true, true, false, 1) == HG999DistributionDefer);
    assert(hg999_distributionBackgroundAction(true, true, false, 0) == HG999DistributionRestore);
    assert(hg999_distributionBackgroundAction(false, true, true, 0) == HG999DistributionRestore);
    assert(hg999_distributionBackgroundAction(true, true, true, 0) == HG999DistributionClear);
    puts("PASS distribution: mounted, close, reuse, nested repaint");
    return 0;
}
