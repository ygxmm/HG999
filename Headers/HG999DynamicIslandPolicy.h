#pragma once

#include <stdbool.h>

typedef enum {
    HG999DynamicIslandNoChange,
    HG999DynamicIslandBlock,
    HG999DynamicIslandResume,
} HG999DynamicIslandTransition;

static inline bool hg999_dynamicIslandShouldBlock(bool pluginEnabled, bool optionEnabled) {
    return pluginEnabled && optionEnabled;
}

static inline HG999DynamicIslandTransition hg999_dynamicIslandTransition(bool *applied,
                                                                                 bool requested) {
    if (*applied == requested) return HG999DynamicIslandNoChange;
    *applied = requested;
    return requested ? HG999DynamicIslandBlock : HG999DynamicIslandResume;
}
