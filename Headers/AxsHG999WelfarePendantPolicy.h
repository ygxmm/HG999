#pragma once
#include <stdbool.h>

typedef struct {
    bool suppressed;
    bool nativeHidden;
} AxsHG999WelfarePendantVisibility;

// 重算时保留拦截前的值。原生再次设置显隐时，以它最新的请求为准。
static inline bool axs_hg999_welfarePendantHidden(AxsHG999WelfarePendantVisibility *state,
    bool suppress, bool fromNativeSetter, bool hidden) {
    if (fromNativeSetter || !state->suppressed) state->nativeHidden = hidden;
    state->suppressed = suppress;
    return suppress || state->nativeHidden;
}
