#pragma once

#include <stdbool.h>

static inline bool hg999_systemStatusBarShouldHide(bool pluginEnabled,
                                                        bool optionEnabled) {
    return pluginEnabled && optionEnabled;
}
