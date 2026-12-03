#include <assert.h>
#include <stdio.h>
#include "../Headers/AxsHG999DistributionBackgroundPolicy.h"

int main(void) {
    for (int mask = 0; mask < 8; ++mask) {
        bool mounted = (mask & 1) != 0;
        bool enabled = (mask & 2) != 0;
        bool fullscreen = (mask & 4) != 0;
        assert(axs_hg999_distributionBackgroundAction(mounted, enabled, fullscreen, 0) ==
               (mask == 7 ? AxsHG999DistributionClear : AxsHG999DistributionRestore));
        assert(axs_hg999_distributionBackgroundAction(mounted, enabled, fullscreen, 1) ==
               AxsHG999DistributionDefer);
    }

    // Reentrant layout and close notifications must not commit during native repaint.
    assert(axs_hg999_distributionBackgroundAction(true, true, true, 2) == AxsHG999DistributionDefer);
    assert(axs_hg999_distributionBackgroundAction(true, true, false, 1) == AxsHG999DistributionDefer);
    assert(axs_hg999_distributionBackgroundAction(true, true, false, 0) == AxsHG999DistributionRestore);
    assert(axs_hg999_distributionBackgroundAction(false, true, true, 0) == AxsHG999DistributionRestore);
    assert(axs_hg999_distributionBackgroundAction(true, true, true, 0) == AxsHG999DistributionClear);
    puts("PASS distribution: mounted, close, reuse, nested repaint");
    return 0;
}
