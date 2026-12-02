#pragma once

#include <stdbool.h>

// Pure predicates shared with the host-side event contract test.
static inline bool axs_hg999_mute_snapshot_enabled(bool masterEnabled,
                                                    bool featureEnabled) {
    return masterEnabled && featureEnabled;
}

static inline bool axs_hg999_mute_should_be_active(bool launchSnapshot,
                                                    bool released,
                                                    bool masterEnabled,
                                                    bool featureEnabled) {
    return launchSnapshot && !released && masterEnabled && featureEnabled;
}

static inline bool axs_hg999_mute_native_volume_event_is_explicit(bool explicitChange,
                                                                    bool appActive) {
    return explicitChange && appActive;
}

static inline bool axs_hg999_mute_output_volume_changed(bool hasBaseline,
                                                         float previousVolume,
                                                         float currentVolume,
                                                         bool appActive,
                                                         bool sameRoute) {
    if (!hasBaseline || !appActive || !sameRoute) return false;
    const float delta = currentVolume - previousVolume;
    return delta > 0.0001f || delta < -0.0001f;
}
