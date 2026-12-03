#pragma once
#include <stdbool.h>

typedef enum {
    AxsHG999DistributionRestore,
    AxsHG999DistributionClear,
    AxsHG999DistributionDefer,
} AxsHG999DistributionAction;

static inline AxsHG999DistributionAction axs_hg999_distributionBackgroundAction(
    bool mounted, bool enabled, bool fullscreen, unsigned long nativeUpdateDepth) {
    if (nativeUpdateDepth != 0) return AxsHG999DistributionDefer;
    return mounted && enabled && fullscreen ? AxsHG999DistributionClear : AxsHG999DistributionRestore;
}
