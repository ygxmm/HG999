#pragma once

#include <stdbool.h>

typedef enum {
    AxsHG999DynamicIslandNoChange,
    AxsHG999DynamicIslandBlock,
    AxsHG999DynamicIslandResume,
} AxsHG999DynamicIslandTransition;

static inline bool axs_hg999_dynamicIslandShouldBlock(bool pluginEnabled, bool optionEnabled) {
    return pluginEnabled && optionEnabled;
}

static inline AxsHG999DynamicIslandTransition axs_hg999_dynamicIslandTransition(bool *applied,
                                                                                 bool requested) {
    if (*applied == requested) return AxsHG999DynamicIslandNoChange;
    *applied = requested;
    return requested ? AxsHG999DynamicIslandBlock : AxsHG999DynamicIslandResume;
}
