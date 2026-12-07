#include <assert.h>
#include <stdio.h>
#include "../Headers/HG999MuteButtonGeometry.h"

static HG999MuteRect rect(double x, double y, double w, double h) {
    HG999MuteRect r = {x, y, w, h}; return r;
}
int main(void) {
    HG999MuteRect avatar = rect(338, 364, 40, 40), collect = rect(354, 500, 32, 32), anchor;
    HG999MuteRect frame = hg999_muteButtonFrame(avatar, 8, 44);
    assert(frame.x == 336 && frame.y == 312 && frame.width == 44 && frame.height == 44);
    assert(hg999_muteSelectAnchor(1, avatar, 1, collect, &anchor) && anchor.y == 364);
    assert(hg999_muteSelectAnchor(0, avatar, 1, collect, &anchor) && anchor.y == 500);
    assert(!hg999_muteSelectAnchor(0, avatar, 0, collect, &anchor));
    frame = hg999_muteButtonFrame(anchor, 8, 44);
    assert(frame.x == 348 && frame.y == 448);
    HG999MuteRect afterParent = rect(338, 454, 40, 40);
    HG999MuteRect late = hg999_muteButtonFrame(afterParent, 8, 44);
    assert(late.y == 402 && late.y == afterParent.y - 52);
    assert(!hg999_muteButtonShouldShow(0,1,1,1,1,1));
    assert(hg999_muteButtonShouldShow(1,1,1,1,1,1));
    assert(!hg999_muteButtonShouldShow(1,0,1,1,1,1));
    assert(!hg999_muteButtonShouldShow(1,1,1,1,1,0));
    HG999MutePoint inside = {frame.x + 1, frame.y + 1}, outside = {frame.x - .01, frame.y + 1};
    assert(hg999_muteButtonContainsPoint(frame, inside));
    assert(!hg999_muteButtonContainsPoint(frame, outside));
    uintptr_t oldBinding = 11, currentBinding = 22;
    assert(!hg999_muteBindingMatches(oldBinding, currentBinding));
    assert(hg999_muteBindingMatches(currentBinding, currentBinding));
    puts("PASS production C: avatar/collect priority, missing collect, late geometry, mute/owner gates, exact button hit bounds");
    return 0;
}
