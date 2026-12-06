#pragma once

#include <stdbool.h>

static inline bool axs_hg999_systemStatusBarShouldHide(bool pluginEnabled,
                                                        bool optionEnabled) {
    return pluginEnabled && optionEnabled;
}
