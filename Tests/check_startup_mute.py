#!/usr/bin/env python3
"""Host contract and source-integration tests for startup mute events."""
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "Sources/AxsHG999StartupMute.m"
POLICY = ROOT / "Sources/AxsHG999StartupMutePolicy.h"
source = SOURCE.read_text(encoding="utf-8")
policy = POLICY.read_text(encoding="utf-8")


def fail(message):
    raise SystemExit(f"FAIL: {message}")


def body_after(signature):
    start = source.find(signature)
    if start < 0:
        fail(f"missing production entry {signature}")
    opening = source.find("{", start + len(signature))
    depth = 0
    quote = None
    escaped = False
    for index in range(opening, len(source)):
        char = source[index]
        if quote:
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == quote:
                quote = None
        elif char in ('"', "'"):
            quote = char
        elif char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                return source[opening + 1:index]
    fail(f"unterminated body for {signature}")


# The class-dump-confirmed native manager methods are the production path; old
# guessed private system-volume notifications must not be retained as a patch.
for token in (
    "- (void)postVolumeChangedWithVolume:(double)volume explicit:(BOOL)explicitChange;",
    "+ (void)startObservingSystemVolumeAsync;",
    "@selector(postVolumeChangedWithVolume:explicit:)",
    "@selector(startObservingSystemVolumeAsync)",
    "MSHookMessageEx(managerClass, postSelector",
    "MSHookMessageEx(managerMetaclass, startSelector",
    "axs_hg999_originalPostVolumeChanged",
    "axs_hg999_originalStartObservingSystemVolumeAsync",
):
    if token not in source:
        fail(f"native FQVVolumeManager integration missing {token}")
if "SystemVolumeDidChange" in source or "AVSystemController_" in source:
    fail("legacy guessed private-notification observer remains")

# Cold launch uses both switches exactly once. Dynamic gates allow immediate
# shutoff; released process state cannot re-arm after either switch is reopened.
if "axs_hg999_isStartupMuteEnabled()" not in source:
    fail("independent startup-mute preference is not wired")
if "axs_hg999_mute_snapshot_enabled(" not in source or "axs_hg999_mute_should_be_active(" not in source:
    fail("dual-switch startup snapshot policy is not used")
if "if (!masterEnabled || !featureEnabled) AxsHG999ReleaseStartupMute();" not in source:
    fail("turning either setting off does not immediately release")
if "static atomic_bool axs_hg999_released = false;" not in source:
    fail("release state is not initialized once per process")
if "atomic_exchange(&axs_hg999_released, true)" not in source:
    fail("release entry is not idempotent")
if re.search(r"atomic_(?:store|init)\s*\(\s*&axs_hg999_released", source):
    fail("production code resets release state")

kvo_start = body_after("static void axs_hg999_startKVOObservation(void)")
if "if (!axs_hg999_startupMuteSnapshot) return;" not in kvo_start:
    fail("disabled cold-start snapshot still activates audio observation")
if "AVAudioSessionRouteChangeNotification" not in source or "routeSignature" not in source:
    fail("KVO path does not guard route transitions")
if "UIApplicationWillResignActiveNotification" not in source or "UIApplicationDidBecomeActiveNotification" not in source:
    fail("KVO path does not track foreground transitions")
if "NSKeyValueObservingOptionInitial" in source:
    fail("initial outputVolume KVO value could falsely release startup mute")
if 'forKeyPath:@"outputVolume"' not in source or "session.outputVolume" not in source:
    fail("read-only AVAudioSession.outputVolume KVO fallback missing")
if "AVFoundation" not in (ROOT / "Makefile").read_text(encoding="utf-8"):
    fail("AVFoundation is not linked")
if re.search(r"\bset(?:System)?Volume\s*:|\boutputVolume\s*=", source):
    fail("startup mute writes system volume")

volume_hook = body_after("static void axs_hg999_hookPostVolumeChanged(")
if "axs_hg999_mute_native_volume_event_is_explicit" not in volume_hook or "AxsHG999ReleaseStartupMute();" not in volume_hook:
    fail("native explicit +/- event does not reach shared idempotent release")

# Compile the exact portable predicates used by the Objective-C implementation.
c_source = r'''#include <assert.h>
#include <stdbool.h>
#include <stdio.h>
#include "AxsHG999StartupMutePolicy.h"
static bool released;
static unsigned notifications;
static void release_once(void) {
    if (released) return;
    released = true;
    ++notifications;
}
static void native_event(bool explicit_change, bool active) {
    if (axs_hg999_mute_native_volume_event_is_explicit(explicit_change, active)) release_once();
}
static void output_event(bool has_baseline, float previous, float current,
                         bool active, bool same_route) {
    if (axs_hg999_mute_output_volume_changed(has_baseline, previous, current,
                                             active, same_route)) release_once();
}
int main(void) {
    bool snapshot = axs_hg999_mute_snapshot_enabled(true, true);
    assert(snapshot && axs_hg999_mute_should_be_active(snapshot, false, true, true));
    assert(!axs_hg999_mute_snapshot_enabled(false, true));
    assert(!axs_hg999_mute_snapshot_enabled(true, false));
    bool disabled_at_launch = axs_hg999_mute_snapshot_enabled(false, false);
    assert(!axs_hg999_mute_should_be_active(disabled_at_launch, false, true, true));

    native_event(true, false);               /* no background release */
    native_event(false, true);               /* implicit manager callback ignored */
    assert(notifications == 0);
    native_event(true, true);                /* either physical volume direction */
    assert(released && notifications == 1);
    native_event(true, true);                /* shared release remains idempotent */
    output_event(true, 0.50f, 0.51f, true, true);
    assert(notifications == 1);
    puts("PASS: active explicit FQV event releases once; background/implicit ignored");

    released = false; notifications = 0;    /* test isolation only */
    output_event(false, 0.0f, 0.8f, true, true); /* launch/first sample is baseline */
    output_event(true, 0.8f, 0.8f, true, true);
    output_event(true, 0.8f, 0.7f, true, false); /* route transition is baseline only */
    output_event(true, 0.7f, 0.6f, false, true); /* background keypress ignored */
    assert(notifications == 0);
    output_event(true, 0.6f, 0.7f, true, true);  /* foreground up */
    assert(released && notifications == 1);
    output_event(true, 0.7f, 0.6f, true, true);   /* foreground down */
    assert(notifications == 1);
    puts("PASS: outputVolume baseline, route, foreground and +/- deltas");

    assert(!axs_hg999_mute_should_be_active(snapshot, released, true, true));
    released = false; notifications = 0;
    assert(!axs_hg999_mute_should_be_active(snapshot, false, false, true));
    release_once();                               /* either preference switched off */
    assert(!axs_hg999_mute_should_be_active(snapshot, released, true, true));
    puts("PASS: dual setting gates, cold snapshot and no same-run re-arm");
    return 0;
}
'''
with tempfile.TemporaryDirectory(prefix="startup-mute-events-") as tmp:
    c_file = Path(tmp) / "contract.c"
    binary = Path(tmp) / "contract"
    c_file.write_text(c_source, encoding="utf-8")
    build = subprocess.run(["cc", "-std=c11", "-Wall", "-Wextra", "-Werror",
                           "-I", str(POLICY.parent), str(c_file), "-o", str(binary)],
                          text=True, capture_output=True)
    if build.returncode:
        fail("policy contract compilation failed:\n" + build.stdout + build.stderr)
    run = subprocess.run([str(binary)], text=True, capture_output=True)
    if run.returncode:
        fail("policy event contract failed:\n" + run.stdout + run.stderr)
    print(run.stdout, end="")
print("PASS: production source uses verified native selectors, guarded KVO, and no volume writes")
print("NOTE: host-side policy/event tests; iOS SDK and real-device behavior not exercised")
