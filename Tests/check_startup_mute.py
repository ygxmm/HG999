#!/usr/bin/env python3
"""Execute the startup-mute state contract using production-extracted C conditions.

This host-only fixture does not compile or link UIKit/iOS code.  It extracts the
atomic load/exchange and observer gates from Sources/AxsHG999StartupMute.m,
substitutes only the unavailable Foundation/config inputs, then compiles the
resulting small C11 harness with the host compiler.
"""
from pathlib import Path
import re
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
SOURCE_PATH = ROOT / "Sources/AxsHG999StartupMute.m"
source = SOURCE_PATH.read_text(encoding="utf-8")


def fail(message):
    raise SystemExit(f"FAIL {message}")


def braced_body(text, opening_brace):
    """Return contents of a C/Obj-C brace block, respecting quoted strings."""
    depth = 0
    quote = None
    escaped = False
    for index in range(opening_brace, len(text)):
        char = text[index]
        if quote:
            if escaped:
                escaped = False
            elif char == "\\":
                escaped = True
            elif char == quote:
                quote = None
            continue
        if char in ('"', "'"):
            quote = char
        elif char == "{":
            depth += 1
        elif char == "}":
            depth -= 1
            if depth == 0:
                return text[opening_brace + 1:index]
    fail("unterminated source block")


def function_body(signature):
    start = source.find(signature)
    if start < 0:
        fail(f"missing production entry {signature}")
    brace = source.find("{", start + len(signature))
    if brace < 0:
        fail(f"missing body for {signature}")
    return braced_body(source, brace)


def observer_body(anchor):
    start = source.find(anchor)
    if start < 0:
        fail(f"missing observer {anchor}")
    block = source.find("usingBlock:^(NSNotification *note) {", start)
    if block < 0:
        fail(f"missing observer block for {anchor}")
    brace = source.find("{", block)
    return braced_body(source, brace)


def if_condition(body, required_text):
    for match in re.finditer(r"\bif\s*\(", body):
        opening = body.find("(", match.start())
        depth = 0
        quote = None
        escaped = False
        for index in range(opening, len(body)):
            char = body[index]
            if quote:
                if escaped:
                    escaped = False
                elif char == "\\":
                    escaped = True
                elif char == quote:
                    quote = None
                continue
            if char in ('"', "'"):
                quote = char
            elif char == "(":
                depth += 1
            elif char == ")":
                depth -= 1
                if depth == 0:
                    condition = body[opening + 1:index].strip()
                    if required_text in condition:
                        tail = body[index + 1:].lstrip()
                        return condition, tail
                    break
    fail(f"missing if condition containing {required_text}")


config_expr = r"\[\[AxsHG999Config axs_hg999_shared\] axs_hg999_isEnabled\]"
config_call = "[[AxsHG999Config axs_hg999_shared] axs_hg999_isEnabled]"

# Extract the actual production entry conditions; compile those exact atomic
# expressions after replacing only the unavailable config getter.
muted_body = function_body("BOOL AxsHG999StartupMuted(void)")
muted_match = re.search(
    rf"return\s+(!\s*atomic_load\s*\(\s*&axs_hg999_released\s*\))\s*&&\s*({config_expr})\s*;",
    muted_body,
)
if not muted_match:
    fail("startup-muted getter no longer exposes the expected atomic read and master gate")
read_condition = muted_match.group(1).replace(" ", "") + " && master_enabled"

release_body = function_body("void AxsHG999ReleaseStartupMute(void)")
release_match = re.search(
    r"if\s*\(\s*(atomic_exchange\s*\(\s*&axs_hg999_released\s*,\s*true\s*\))\s*\)\s*return\s*;",
    release_body,
)
if not release_match:
    fail("release entry no longer uses atomic exchange as its once guard")
exchange_guard = release_match.group(1)
if "postNotificationName:AxsHG999StartupMuteDidEnd" not in release_body:
    fail("release entry no longer posts the mute-ended notification")
if release_body.count("postNotificationName:AxsHG999StartupMuteDidEnd") != 1 or release_body.find(
    "postNotificationName:AxsHG999StartupMuteDidEnd"
) < release_match.end():
    fail("notification is not uniquely sequenced after the atomic once guard")

# The preferences-off callback is another real route into the shared release entry.
prefs_body = observer_body("addObserverForName:AxsHG999PreferencesChanged")
prefs_condition, prefs_tail = if_condition(prefs_body, "axs_hg999_isEnabled")
if re.sub(r"\s+", "", prefs_condition) != re.sub(r"\s+", "", f"!{config_call}"):
    fail("preferences observer no longer releases specifically when master is off")
if not prefs_tail.startswith("AxsHG999ReleaseStartupMute();"):
    fail("master-off condition no longer calls the production release entry")
prefs_c_condition = prefs_condition.replace(config_call, "master_enabled")
prefs_c_tail = prefs_tail.replace("AxsHG999ReleaseStartupMute();", "release_startup_mute();", 1)

# Extract and translate only the volume/foreground predicate. Runtime/UI
# framework objects are represented by portable input values in the fixture.
volume_body = observer_body("addObserverForName:name")
volume_condition, volume_tail = if_condition(volume_body, '"ExplicitVolumeChange"')
if not volume_tail.startswith("AxsHG999ReleaseStartupMute();"):
    fail("explicit-volume observer condition no longer calls the production release entry")
volume_c_condition = volume_condition
substitutions = [
    (r'\[reason\s+isEqual:\s*@"ExplicitVolumeChange"\]', "reason_explicit"),
    (r'\(\s*!category\s*\|\|\s*\[category\s+isEqual:\s*@"Audio/Video"\]\s*\)', "category_allowed"),
    (r"UIApplication\.sharedApplication\.applicationState\s*==\s*UIApplicationStateActive", "app_active"),
]
for pattern, replacement in substitutions:
    volume_c_condition, count = re.subn(pattern, replacement, volume_c_condition)
    if count != 1:
        fail(f"volume predicate missing or changed expected gate: {replacement}")
if re.sub(r"\s+", "", volume_c_condition) != "reason_explicit&&category_allowed&&app_active":
    fail("volume release predicate has an unexpected extra or missing gate")

# Confirm a process-lifetime state: initialized once, no production reset/store.
if source.count("static atomic_bool axs_hg999_released = false;") != 1:
    fail("release state is not initialized once at process startup")
if re.search(r"atomic_(?:store|init)\s*\(\s*&axs_hg999_released", source):
    fail("production source resets the release state")
assignments = re.findall(r"\baxs_hg999_released\s*=(?!=)", source)
if len(assignments) != 1:
    fail("unexpected direct assignment/reset of process-lifetime release state")

# This component is a mute gate only; it must never write the device volume.
volume_writes = re.findall(
    r"\bset(?:System)?Volume\s*:|\b(?:outputVolume|systemVolume)\s*=", source
)
if volume_writes:
    fail("startup mute implementation writes system volume")

c_source = r'''#include <assert.h>
#include <stdbool.h>
#include <stdatomic.h>
#include <stdio.h>
#include <string.h>

static atomic_bool axs_hg999_released = false;
static bool master_enabled = true;
static bool app_active = true;
static unsigned notification_count = 0;

static bool startup_muted(void) {
    return __READ_CONDITION__;
}
static void release_startup_mute(void) {
    if (__EXCHANGE_GUARD__) return;
    ++notification_count;
}
static void preferences_changed(void) {
    if (__PREF_CONDITION__) __PREF_RELEASE__
}
static void explicit_volume_event(const char *reason, const char *category) {
    const bool reason_explicit = reason && strcmp(reason, "ExplicitVolumeChange") == 0;
    const bool category_allowed = !category || strcmp(category, "Audio/Video") == 0;
    if (__VOLUME_CONDITION__) release_startup_mute();
}
static void reset_fixture(void) {
    atomic_store(&axs_hg999_released, false); /* test isolation only; absent in production */
    master_enabled = true;
    app_active = true;
    notification_count = 0;
}
int main(void) {
    reset_fixture();
    assert(startup_muted());
    app_active = false;
    assert(startup_muted());                 /* background does not reset state */
    explicit_volume_event("ExplicitVolumeChange", "Audio/Video");
    assert(startup_muted() && notification_count == 0); /* foreground gate */
    app_active = true;
    explicit_volume_event("ImplicitVolumeChange", "Audio/Video");
    explicit_volume_event("ExplicitVolumeChange", "Other");
    assert(startup_muted() && notification_count == 0); /* explicit + category gates */
    explicit_volume_event("ExplicitVolumeChange", "Audio/Video"); /* active explicit change */
    assert(!startup_muted() && notification_count == 1);
    master_enabled = false;
    preferences_changed();                  /* second release route is deduplicated */
    assert(!startup_muted() && notification_count == 1);
    master_enabled = true;
    app_active = false;
    assert(!startup_muted());
    app_active = true;
    assert(!startup_muted());               /* foreground return does not re-arm */
    puts("PASS: active explicit-volume route; duplicate master-off release notifies once");
    puts("PASS: foreground/background transitions never reset process release state");

    reset_fixture();
    master_enabled = false;
    assert(!startup_muted());
    preferences_changed();                  /* master off alone releases startup mute */
    assert(!startup_muted() && notification_count == 1);
    master_enabled = true;
    explicit_volume_event("ExplicitVolumeChange", "Audio/Video");
    assert(!startup_muted() && notification_count == 1); /* reverse route order */
    puts("PASS: master-off route; later explicit-volume release still notifies once");
    return 0;
}
'''
replacements = {
    "__READ_CONDITION__": read_condition,
    "__EXCHANGE_GUARD__": exchange_guard,
    "__PREF_CONDITION__": prefs_c_condition,
    "__PREF_RELEASE__": prefs_c_tail,
    "__VOLUME_CONDITION__": volume_c_condition,
}
for token, value in replacements.items():
    if c_source.count(token) != 1:
        fail(f"internal fixture placeholder error: {token}")
    c_source = c_source.replace(token, value)

with tempfile.TemporaryDirectory(prefix="startup-mute-contract-") as tmp:
    c_file = Path(tmp) / "startup_mute_fixture.c"
    binary = Path(tmp) / "startup_mute_fixture"
    c_file.write_text(c_source, encoding="utf-8")
    build = subprocess.run(
        ["cc", "-std=c11", "-Wall", "-Wextra", "-Werror", str(c_file), "-o", str(binary)],
        text=True,
        capture_output=True,
    )
    if build.returncode:
        fail("portable C11 fixture did not compile:\n" + build.stdout + build.stderr)
    run = subprocess.run([str(binary)], text=True, capture_output=True)
    if run.returncode:
        fail("portable C11 fixture failed:\n" + run.stdout + run.stderr)
    print(run.stdout, end="")

print("PASS: production atomic load/exchange conditions extracted and executed")
print("PASS: source has no production release-state reset or system-volume write")
print("NOTE: host C11 contract fixture only; no UIKit/iOS build or SDK used")
