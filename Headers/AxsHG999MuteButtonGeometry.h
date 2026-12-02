#pragma once

#include <stdint.h>

typedef struct {
    double x;
    double y;
    double width;
    double height;
} AxsHG999MuteRect;

typedef struct {
    double x;
    double y;
} AxsHG999MutePoint;

static inline AxsHG999MuteRect axs_hg999_muteButtonFrame(
    AxsHG999MuteRect anchor, double gap, double side) {
    AxsHG999MuteRect frame;
    frame.x = anchor.x + (anchor.width - side) * 0.5;
    frame.y = anchor.y - gap - side;
    frame.width = side;
    frame.height = side;
    return frame;
}

static inline int axs_hg999_muteButtonContainsPoint(
    AxsHG999MuteRect frame, AxsHG999MutePoint point) {
    return point.x >= frame.x && point.y >= frame.y &&
        point.x < frame.x + frame.width && point.y < frame.y + frame.height;
}

static inline int axs_hg999_muteSelectAnchor(
    int avatarValid, AxsHG999MuteRect avatar, int collectValid,
    AxsHG999MuteRect collect, AxsHG999MuteRect *selected) {
    if (avatarValid) {
        *selected = avatar;
        return 1;
    }
    if (collectValid) {
        *selected = collect;
        return 1;
    }
    return 0;
}

static inline int axs_hg999_muteBindingMatches(uintptr_t eventOwner, uintptr_t liveOwner) {
    return eventOwner != 0 && eventOwner == liveOwner;
}

static inline int axs_hg999_muteButtonShouldShow(
    int startupMuted, int bindingCurrent, int infoVisible,
    int interactionVisible, int likeVisible, int anchorValid) {
    return startupMuted && bindingCurrent && infoVisible && interactionVisible &&
        likeVisible && anchorValid;
}
