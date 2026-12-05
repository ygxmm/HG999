"""首页元素 source contracts + actual production C + abstract events; NOT UIKit/device evidence."""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import weakref
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]


def read(path):
    file = ROOT / path
    return file.read_text(encoding="utf-8") if file.exists() else ""


def body(text, pattern):
    match = re.search(pattern, text, re.M)
    if not match:
        return ""
    start = text.find("{", match.start())
    depth = 1
    for end in range(start + 1, len(text)):
        depth += (text[end] == "{") - (text[end] == "}")
        if depth == 0:
            return text[start + 1:end]
    return ""


source = read("Hooks/AxsHG999HomeElements.xm")
private = read("Headers/AxsHG999Private.h")
settings = read("Sources/AxsHG999FullscreenSetting.m")
layout = read("Hooks/AxsHG999FullscreenLayout.xm")
allhooks = "\n".join(p.read_text(encoding="utf-8") for p in (ROOT / "Hooks").glob("*.xm"))
bridge = body(layout, r"BOOL\s+axs_hg999_homeElementContextIsSelected\s*\([^;{}]*\)\s*\{")
refresh = body(source, r"void\s+axs_hg999_refreshHomeElementVisibility\s*\([^;{}]*\)\s*\{")
functions = [body(source, re.escape(match.group(0))) for match in re.finditer(
    r"^static\s+[^;{}]+?\baxs_hg999_\w+\s*\([^;{}]*\)\s*\{", source, re.M)]
resolvers = [item for item in functions if ".infoViewHandler" in item and ".decorationViewManager" in item]
checks = {
    "production hook includes the tested C policy":
        '#import "AxsHG999HomeElementPolicy.h"' in source,
    "selected-home bridge reuses existing list ownership, independently of fullscreen":
        "axs_hg999_findActiveHomeFeedListController(" in bridge
        and "axs_hg999_homePortraitFeedController()" in bridge
        and "axs_hg999_listPlayerForController(" in bridge
        and "context ==" in bridge
        and "isVideoFullscreenEnabled" not in bridge and "isTabBarBackgroundTransparent" not in bridge,
    "bridge and refresh each have one centralized declaration":
        private.count("BOOL axs_hg999_homeElementContextIsSelected(id context);") == 1
        and private.count("void axs_hg999_refreshHomeElementVisibility(void);") == 1,
    "owner resolution compares both handler and owner against current control/context/model": any(
        "listVCContext" in item and ".decorationViewManager" in item
        and all(len(re.findall(r"\." + field + r"\s*!=\s*\w+", item)) >= 2
                for field in ("controlViewContext", "vcContext", "videoDataModel"))
        for item in resolvers),
    "below manager verifies author declaration container membership":
        bool(re.search(r"\.belowLeftContainerViewManager\s*!=\s*\w+", source))
        and "shouldAddAiUsageView" in source,
    "series subscribe bar resolves the exact appointmentBar and current video":
        "axs_hg999_boundHomeSeriesSubscribeOwner" in source
        and "owner.aboveLeftContainerViewManager != above" in source
        and "above.subscribeCardManager" in source
        and "subscribe.appointmentBar" in source
        and "bar.videoDataModel != owner.videoDataModel" in source,
    "rank manager branch verifies container membership and model identity":
        bool(re.search(r"\.rcmdReasonViewManager\s*!=\s*\w+", source))
        and bool(re.search(r"\.model\s*!=\s*\w+\.videoDataModel", source))
        and len(re.findall(r"\.vcContext\s*!=\s*\w+\.vcContext", source)) >= 2,
    "rank recognition calls production policy with typed fields":
        "axs_hg999_homeRankIsRecognized(" in source and ".recType" in source and ".dataType" in source,
    "rank route parses URL components with exact normalized scheme and host":
        "NSURLComponents" in source and "componentsWithString:" in source
        and ".scheme" in source and ".host" in source and "lowercaseString" in source
        and '@"sslocal"' in source and '@"mainrank"' in source
        and source.count("isEqualToString:") >= 2,
    "unknown rank is not inferred from label text or route substring":
        bool(source) and not re.search(r"containsString:|\.attributedText\b|\.text\b|textLabel|UILabel", source),
    "registered owners are weak and refresh is main-queue scheduled":
        "NSHashTable" in source and "weakObjectsHashTable" in source
        and "dispatch_get_main_queue()" in refresh,
    "native refresh APIs rebuild both elements and coordinate their layout":
        all(selector in source for selector in ("updateSubViews", "refreshRcmdReasonView",
                                               "requestCoordinatedLeftContainerLayoutRefresh")),
    "refresh exports one implementation and does not capture a stale model":
        len(re.findall(r"^void\s+axs_hg999_refreshHomeElementVisibility\s*\([^;{}]*\)\s*\{", allhooks, re.M)) == 1
        and not re.search(r"(?:videoDataModel|rcmdReasonModel|\bmodel\s*=)", refresh),
    "no direct element geometry, visibility, model mutation or view removal":
        bool(source) and not re.search(
            r"\.(?:hidden|alpha|frame|bounds|center|transform|model|videoDataModel|recType|dataType)\s*=(?!=)"
            r"|\bsetHidden:|\bsetAlpha:|\bsetFrame:|removeFromSuperview|NSLayoutConstraint|setItems:|setSelectedIndex:", source),
    "no broad UIView hook, text heuristic, timer or arbitrary runtime selector":
        bool(source) and not re.search(r"%hook\s+(?:UIView|UIViewController|UILabel)\b|dispatch_after|NSTimer|NSSelectorFromString|objc_msgSend", source),
}
for selector, setting in (("shouldAddAiUsageView", "axs_hg999_hideHomeAuthorDeclarationEnabled"),
                          ("subscribeCardIsShowing", "axs_hg999_hideHomeSeriesBannerEnabled"),
                          ("shouldDisplayRcmdReasonView", "axs_hg999_hideHomeRankBannerEnabled")):
    pattern = r"^-\s*\(BOOL\)\s*" + selector + r"\s*\{"
    gate = body(source, pattern)
    native = re.search(r"\bBOOL\s+(\w+)\s*=\s*%orig\s*;", gate)
    checks[selector + " has exactly one gate and reads native first"] = (
        len(re.findall(pattern, allhooks, re.M)) == 1 and bool(native)
        and gate.count("%orig") == 1
        and gate.find("%orig") < gate.find("axs_hg999_homeElementShouldDisplay("))
    checks[selector + " uses native-preserving policy and effective independent setting"] = (
        bool(native) and bool(re.search(r"axs_hg999_homeElementShouldDisplay\s*\(\s*" + native.group(1) + r"\b", gate))
        and setting + "()" in gate and "axs_hg999_homeElementContextIsSelected(" in gate)
    configured = re.search(r"\bBOOL\s+(\w+)\s*=\s*" + setting + r"\(\)\s*;", gate)
    checks[selector + " off/native-false paths return the exact native result"] = (
        bool(native and configured) and bool(re.search(
            r"if\s*\(\s*!" + native.group(1) + r"\s*\|\|\s*!" + configured.group(1)
            + r"\s*\)\s*return\s+" + native.group(1) + r"\s*;", gate)))
    effective = body(settings, r"BOOL\s+" + setting + r"\s*\([^;{}]*\)\s*\{")
    checks[selector + " includes master switch"] = "axs_hg999_isEnabled]" in effective and "&&" in effective

# Author declarations are per-video managers sharing the active home-list context.
author_gate = body(source, r"^-\s*\(BOOL\)\s*shouldAddAiUsageView\s*\{")
checks["author gate scopes by home-list context, not only currently playing video"] = (
    "axs_hg999_homeElementContextIsSelected(owner.vcContext)" in author_gate
    and not re.search(r"currentVideoDataModel|videoId|seriesId", author_gate))
checks["toggle refresh iterates every weakly registered per-video owner"] = (
    "for (SSShortVideoInsertDecorationViewManager *owner in axs_hg999_homeElementOwners().allObjects)" in refresh
    and "axs_hg999_refreshHomeElementOwner(owner)" in refresh)

# Locate native refresh work by behavior rather than imposing a private helper name.
workers = []
for match in re.finditer(r"(?:static\s+)?(?:void|BOOL)\s+(axs_hg999_\w+)\s*\([^;{}]*\)\s*\{", source):
    worker = body(source, re.escape(match.group(0)))
    if "updateSubViews" in worker and "refreshRcmdReasonView" in worker:
        workers.append(worker)
checks["native refresh worker re-reads owner model and context at execution"] = any(
    ".videoDataModel" in worker and ".vcContext" in worker and ".controlViewContext" in worker
    for worker in workers)
checks["refresh is coalesced with a queue flag cleared before native work"] = bool(
    re.search(r"if\s*\([^)]*\w+[^)]*\)\s*(?:\{\s*)?return\s*;", refresh)
    and re.search(r"=\s*YES\s*;", refresh) and re.search(r"=\s*NO\s*;", refresh))
checks["native refresh guard is released in finally and only old suppression triggers restore"] = any(
    "@try" in worker and "@finally" in worker and "objc_getAssociatedObject" in worker
    and "unsignedIntegerValue" in worker
    and len(re.findall(r"\(\w+\s*&\s*\w+\)", worker)) >= 2
    for worker in workers)
for selector in ("setShortVideoDataModel", "didDisplay"):
    lifecycle = body(source, r"^-\s*\(void\)\s*" + selector + r"[^;{}]*\{")
    checks[selector + " source hook refreshes after native binding/display"] = (
        lifecycle.count("%orig") == 1 and bool(re.search(r"%orig\s*;[\s\S]*axs_hg999_\w+\(self\)", lifecycle)))
checks["both new Python contracts are wired before native package build"] = all(
    0 <= read(".github/workflows/build.yml").find("run: python3 Tests/" + test)
    < read(".github/workflows/build.yml").find("- name: Build Package")
    for test in ("check_home_settings.py", "check_home_elements.py"))

rank_model = body(source, r"static BOOL axs_hg999_homeRankModelIsRecognized\([^;{}]*\)\s*\{")
checks["an ID-less badge must be the current card's native primary reason, by object identity"] = (
    "card.rcmdReasonModel == model" in rank_model and "currentVideoId.length == 0" in rank_model
    and "axs_hg999_homeRankBelongsToCard(" in rank_model
    and "[reasonVideoId isEqualToString:currentVideoId]" in rank_model
    and "self.rcmdReasonModel, owner.videoDataModel" in source)
checks["pending restoration is consumed per ready element before native call, never globally cleared"] = any(
    "&axs_hg999_homeSuppressedElementsKey, nil" not in worker
    and worker.count("axs_hg999_homePendingAfterRefreshBegins(") == 3
    and worker.find("pending.unsignedIntegerValue, AxsHG999HomeAuthorBit") < worker.find("[below updateSubViews]")
    and worker.find("pending.unsignedIntegerValue, AxsHG999HomeSeriesBannerBit") < worker.find("[above updateLayoutForContainerView]")
    and worker.find("pending.unsignedIntegerValue, AxsHG999HomeRankBit") < worker.find("[above refreshRcmdReasonView]")
    for worker in workers)
checks["series target gate is owner-bound to appointmentBar and current selected-home video"] = (
    "- (BOOL)subscribeCardIsShowing" in source
    and "axs_hg999_boundHomeSeriesSubscribeOwner(self)" in source
    and "subscribe.appointmentBar" in source
    and "bar.videoDataModel != owner.videoDataModel" in source
    and "axs_hg999_homeElementContextIsSelected(owner.vcContext)" in source
    and "AxsHG999HomeSeriesBannerBit" in source
    and "updateLayoutForContainerView" in source)
checks["existing list appearance and disappearance forward into the same coalesced refresh"] = all(
    "axs_hg999_refreshHomeElementVisibility();" in body(layout, r"^-\s*\(void\)\s*" + selector + r"[^;{}]*\{")
    for selector in ("viewDidAppear", "viewDidDisappear"))
source_contract_names = set(checks)
compiler = shutil.which("clang") or shutil.which("cc")
if not compiler:
    raise SystemExit("FAIL: no C compiler, production policy and event tests not run")
with tempfile.TemporaryDirectory(prefix="hg999-home-elements-") as work:
    binary = str(Path(work) / "home-policy")
    subprocess.run([compiler, "-std=c11", "-Wall", "-Wextra", "-Werror", "-I", str(ROOT / "Headers"),
                    str(ROOT / "Tests/check_home_element_policy.c"), "-o", binary], check=True)
    output = subprocess.check_output([binary, "--emit-tables"], text=True)
    displays, ranks = {}, {}
    for line in output.splitlines():
        fields = line.split()
        if fields[0] == "DISPLAY":
            values = list(map(int, fields[1:]))
            displays[tuple(map(bool, values[:4]))] = bool(values[4])
        elif fields[0] == "RANK":
            values = list(map(int, fields[1:]))
            ranks[tuple(values[:3])] = bool(values[3])
        else:
            print(line)
checks["all abstract display decisions use all 16 actual production outputs"] = len(displays) == 16


class Owner:
    """Abstract identity only, not an Objective-C/UIView substitute."""
    def __init__(self, model="A"):
        self.model = model
        self.context = "selected-home"
        self.handler_owned = True
        self.manager_binding = (self.context, weakref.ref(self), model)
        self.native = (True, True, True)
        self.rank = (9, 1, True)
        self.shown = self.native
        self.commits = []

    def bind(self, model, context="selected-home"):
        self.model, self.context = model, context
        self.manager_binding = (context, weakref.ref(self), model)


class Events:
    """Queue and reuse abstraction; decisions come from the compiled production table."""
    def __init__(self):
        self.master, self.author, self.rank, self.series = True, False, False, False
        self.selected = "selected-home"
        self.owners = weakref.WeakSet()
        self.pending = False
        self.transactions = 0

    def schedule(self):
        self.pending = True

    def drain(self):
        if not self.pending:
            return
        self.pending = False
        self.transactions += 1
        for owner in list(self.owners):
            # Same-owner current binding; invalid stale managers cannot update a new binding.
            if not owner.handler_owned or owner.manager_binding != (owner.context, weakref.ref(owner), owner.model):
                continue
            home_bound = owner.context == self.selected
            recognized = ranks[(owner.rank[0], owner.rank[1], int(owner.rank[2]))]
            owner.shown = (
                displays[(owner.native[0], self.master and self.author, home_bound, True)],
                displays[(owner.native[1], self.master and self.rank, home_bound, recognized)],
                displays[(owner.native[2], self.master and self.series, home_bound, True)],
            )
            owner.commits.append((owner.model, owner.context, owner.shown))


def route_is_rank(schema):
    """URL parsing abstraction only; source contract above checks NSURLComponents usage."""
    try:
        url = urlsplit(schema)
        return (url.scheme.lower() == "sslocal" and (url.hostname or "").lower() == "mainrank"
                and url.path in ("", "/"))
    except (TypeError, ValueError, AttributeError):
        return False


for schema, expected in (
    ("sslocal://mainRank", True), ("SSLOCAL://MAINRANK?rank_id=3", True),
    ("sslocal://mainRank/detail?title=hello", False), ("sslocal://mainRank/", True),
    ("https://mainRank", False), ("sslocal://mainRankExtra", False),
    ("sslocal://other?next=sslocal://mainRank", False),
    ("sslocal://other/mainRank", False), ("sslocal:///mainRank", False),
    ("sslocal://mainRank.evil", False), ("", False), (None, False),
):
    checks["route abstraction exact match: " + repr(schema)] = route_is_rank(schema) == expected

events, owner = Events(), Owner()
events.owners.add(owner)
events.schedule(); events.drain()
checks["events: default off preserves native"] = owner.shown == (True, True, True)
events.author = True; events.schedule(); events.drain()
checks["events: author toggle does not change rank or series banner"] = owner.shown == (False, True, True)
events.rank = True; events.schedule(); events.drain()
checks["events: author and rank toggles are independent of series banner"] = owner.shown == (False, False, True)
events.series = True; events.schedule(); events.drain()
checks["events: third toggle hides recognized series-follow banner independently"] = owner.shown == (False, False, False)
events.master = False; events.schedule(); events.drain()
checks["events: master off restores native, all raw toggles retained"] = (
    owner.shown == (True, True, True) and events.author and events.rank and events.series)
owner.native = (False, False, False); events.schedule(); events.drain()
checks["events: never force-show native clear-screen/overflow hidden elements"] = owner.shown == (False, False, False)
owner.native = (True, True, True); events.master = True; events.series = False
for rank in ((8, 1, True), (9, 0, True), (9, 1, False), (0, 0, False)):
    owner.rank = rank; events.schedule(); events.drain()
    checks["events: non-rank/unknown passthrough " + repr(rank)] = owner.shown == (False, True, True)
owner.rank = (9, 1, True)
owner.bind("detail", "non-home-detail"); events.schedule(); events.drain()
checks["events: non-home page preserves all native gates"] = owner.shown == (True, True, True)
owner.bind("A"); events.schedule()
owner.bind("B")
for _ in range(5):
    events.schedule()
before = events.transactions
events.drain()
checks["events: coalesced refresh commits latest B, never captured A"] = (
    events.transactions == before + 1 and owner.commits[-1][:2] == ("B", "selected-home"))
before = len(owner.commits)
events.schedule(); owner.bind("C"); owner.manager_binding = (owner.context, weakref.ref(owner), "B"); events.drain()
checks["events: late old manager/model binding cannot mutate reused owner"] = len(owner.commits) == before
owner.bind("C"); owner.handler_owned = False; events.schedule(); events.drain()
checks["events: detached handler/decoration owner rejected"] = len(owner.commits) == before
owner.handler_owned = True; events.schedule(); events.drain()
events.selected = "another-tab"; events.schedule(); events.drain()
checks["events: leaving home re-queries native to restore, no stored visibility replay"] = owner.shown == (True, True, True)
events.selected = "selected-home"; events.author = False; events.rank = False; events.series = False
events.schedule(); events.drain()
checks["events: reopening with all switches off preserves current native"] = owner.shown == (True, True, True)
multi = Events()
multi.author = True
video_a, video_b, non_home = Owner("video-A"), Owner("video-B"), Owner("detail-video")
non_home.bind("detail-video", "episode-detail")
for item in (video_a, video_b, non_home):
    multi.owners.add(item)
multi.schedule(); multi.drain()
checks["events: one author toggle hides every per-video owner in the home list"] = (
    video_a.shown[0] is False and video_b.shown[0] is False and non_home.shown[0] is True)
multi.master = False; multi.schedule(); multi.drain()
checks["events: master off restores every home-list declaration without touching detail"] = (
    video_a.shown[0] is True and video_b.shown[0] is True and non_home.shown[0] is True)
released = Owner("released")
events.owners.add(released)
reference = weakref.ref(released)
del released
checks["events: weak owner registry does not retain dead owner"] = reference() is None

for name, passed in checks.items():
    evidence = "source-contract:" if name in source_contract_names else "host:"
    print(("PASS" if passed else "FAIL"), evidence, name, flush=True)
print("NOTE: production C + source contracts + serial abstract events; NOT Objective-C/UIKit/device execution.")
print("NOT PROVEN: actual calls through all three native gates, exact live view binding for the series banner/AI text variant, NSURLComponents runtime parsing, or native layout restoration.")
if not all(checks.values()):
    raise SystemExit(1)
