#pragma once

#include <stdint.h>

typedef struct {
    double x;
    double y;
    double width;
    double height;
} HG999MuteRect;

typedef struct {
    double x;
    double y;
} HG999MutePoint;

static inline HG999MuteRect hg999_muteButtonFrame(
    HG999MuteRect anchor, double gap, double side) {
    HG999MuteRect frame;
    frame.x = anchor.x + (anchor.width - side) * 0.5;
    frame.y = anchor.y - gap - side;
    frame.width = side;
    frame.height = side;
    return frame;
}

static inline int hg999_muteButtonContainsPoint(
    HG999MuteRect frame, HG999MutePoint point) {
    return point.x >= frame.x && point.y >= frame.y &&
        point.x < frame.x + frame.width && point.y < frame.y + frame.height;
}

static inline int hg999_muteSelectAnchor(
    int avatarValid, HG999MuteRect avatar, int collectValid,
    HG999MuteRect collect, HG999MuteRect *selected) {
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

static inline int hg999_muteBindingMatches(uintptr_t eventOwner, uintptr_t liveOwner) {
    return eventOwner != 0 && eventOwner == liveOwner;
}

static inline int hg999_muteButtonShouldShow(
    int startupMuted, int bindingCurrent, int infoVisible,
    int interactionVisible, int likeVisible, int anchorValid) {
    return startupMuted && bindingCurrent && infoVisible && interactionVisible &&
        likeVisible && anchorValid;
}
