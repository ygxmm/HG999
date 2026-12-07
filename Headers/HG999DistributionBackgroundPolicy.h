#pragma once
#include <stdbool.h>

typedef enum {
    HG999DistributionRestore,
    HG999DistributionClear,
    HG999DistributionDefer,
} HG999DistributionAction;

static inline HG999DistributionAction hg999_distributionBackgroundAction(
    bool mounted, bool enabled, bool fullscreen, unsigned long nativeUpdateDepth) {
    if (nativeUpdateDepth != 0) return HG999DistributionDefer;
    return mounted && enabled && fullscreen ? HG999DistributionClear : HG999DistributionRestore;
}
