"""首页元素源码契约 + 实际生产 C 策略 + 抽象事件；不是 UIKit/真机证据。"""
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import weakref
from urllib.parse import parse_qsl, urlsplit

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


source = read("Hooks/HG999HomeElements.xm")
private = read("Headers/HG999Private.h")
settings = read("Sources/HG999FullscreenSetting.m")
layout = read("Hooks/HG999FullscreenLayout.xm")
allhooks = "\n".join(p.read_text(encoding="utf-8") for p in (ROOT / "Hooks").glob("*.xm"))
bridge = body(layout, r"BOOL\s+hg999_homeElementContextIsSelected\s*\([^;{}]*\)\s*\{")
refresh = body(source, r"void\s+hg999_refreshHomeElementVisibility\s*\([^;{}]*\)\s*\{")
functions = [body(source, re.escape(match.group(0))) for match in re.finditer(
    r"^static\s+[^;{}]+?\bhg999_\w+\s*\([^;{}]*\)\s*\{", source, re.M)]
resolvers = [item for item in functions if ".infoViewHandler" in item and ".decorationViewManager" in item]
checks = {
    "production hook includes the tested C policy":
        '#import "HG999HomeElementPolicy.h"' in source,
    "selected-home bridge reuses existing list ownership, independently of fullscreen":
        "hg999_findActiveHomeFeedListController(" in bridge
        and "hg999_homePortraitFeedController()" in bridge
        and "hg999_listPlayerForController(" in bridge
        and "context ==" in bridge
        and "isVideoFullscreenEnabled" not in bridge and "isTabBarBackgroundTransparent" not in bridge,
    "bridge and refresh each have one centralized declaration":
        private.count("BOOL hg999_homeElementContextIsSelected(id context);") == 1
        and private.count("void hg999_refreshHomeElementVisibility(void);") == 1,
    "owner resolution compares both handler and owner against current control/context/model": any(
        "listVCContext" in item and ".decorationViewManager" in item
        and all(len(re.findall(r"\." + field + r"\s*!=\s*\w+", item)) >= 2
                for field in ("controlViewContext", "vcContext", "videoDataModel"))
        for item in resolvers),
    "below manager verifies author declaration container membership":
        bool(re.search(r"\.belowLeftContainerViewManager\s*!=\s*\w+", source))
        and "shouldAddAiUsageView" in source,
    "there is no longer a subscribe-card hook for series banners":
        not any(k in allhooks for k in ("subscribeCardIsShowing", "appointmentBar", "boundHomeSeriesSubscribeOwner")),
    "rank manager branch verifies container membership through the native reason model":
        bool(re.search(r"\.rcmdReasonViewManager\s*!=\s*\w+", source))
        and "FQVShortVideoListVCDataModel *reasonDataModel = manager.model;" in source
        and "reasonDataModel.rcmdReasonModel != reasonModel" in source
        and "((FQVShortVideoDataModel *)owner.videoDataModel).rcmdReasonModel != reasonModel" in source
        and "manager.model != owner.videoDataModel" not in source
        and len(re.findall(r"\.vcContext\s*!=\s*\w+\.vcContext", source)) >= 2,
    "recommendation recognition calls production policy with typed fields":
        "hg999_homeReasonMatchesEnabledFilter(model.recType, model.dataType" in source,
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
        len(re.findall(r"^void\s+hg999_refreshHomeElementVisibility\s*\([^;{}]*\)\s*\{", allhooks, re.M)) == 1
        and not re.search(r"(?:videoDataModel|rcmdReasonModel|\bmodel\s*=)", refresh),
    "no direct element geometry, visibility, model mutation or view removal":
        bool(source) and not re.search(
            r"\.(?:hidden|alpha|frame|bounds|center|transform|model|videoDataModel|recType|dataType)\s*=(?!=)"
            r"|\bsetHidden:|\bsetAlpha:|\bsetFrame:|removeFromSuperview|NSLayoutConstraint|setItems:|setSelectedIndex:", source),
    "no broad UIView hook, text heuristic, timer or arbitrary runtime selector":
        bool(source) and not re.search(r"%hook\s+(?:UIView|UIViewController|UILabel)\b|dispatch_after|NSTimer|NSSelectorFromString|objc_msgSend", source),
}
for selector, setting in (("shouldAddAiUsageView", "hg999_hideHomeAuthorDeclarationEnabled"),
                          ("shouldDisplayRcmdReasonView", "hg999_hideHomeRankBannerEnabled")):
    pattern = r"^-\s*\(BOOL\)\s*" + selector + r"\s*\{"
    gate = body(source, pattern)
    native = re.search(r"\bBOOL\s+(\w+)\s*=\s*%orig\s*;", gate)
    checks[selector + " has exactly one gate and reads native first"] = (
        len(re.findall(pattern, allhooks, re.M)) == 1 and bool(native)
        and gate.count("%orig") == 1
        and gate.find("%orig") < gate.find("hg999_homeElementShouldDisplay("))
    checks[selector + " uses native-preserving policy and effective independent setting"] = (
        bool(native) and bool(re.search(r"hg999_homeElementShouldDisplay\s*\(\s*" + native.group(1) + r"\b", gate))
        and setting + "()" in gate and "hg999_homeElementContextIsSelected(" in gate)
    activation = (r"hideRank\s*\|\|\s*filterCircle\s*\|\|\s*hideCircle\s*\|\|\s*hideSeries" if selector == "shouldDisplayRcmdReasonView"
                  else setting + r"\(\)")
    configured = re.search(r"\bBOOL\s+(\w+)\s*=\s*" + activation + r"\s*;", gate)
    checks[selector + " off/native-false paths return the exact native result"] = (
        bool(native and configured) and bool(re.search(
            r"if\s*\(\s*!" + native.group(1) + r"\s*\|\|\s*!" + configured.group(1)
            + r"\s*\)\s*return\s+" + native.group(1) + r"\s*;", gate)))
    effective = body(settings, r"BOOL\s+" + setting + r"\s*\([^;{}]*\)\s*\{")
    checks[selector + " includes master switch"] = "hg999_isEnabled]" in effective and "&&" in effective

# 作者声明对应按视频归属的管理器；各管理器共享当前首页列表上下文。
author_gate = body(source, r"^-\s*\(BOOL\)\s*shouldAddAiUsageView\s*\{")
checks["author gate scopes by home-list context, not only currently playing video"] = (
    "hg999_homeElementContextIsSelected(owner.vcContext)" in author_gate
    and not re.search(r"currentVideoDataModel|videoId|seriesId", author_gate))
checks["toggle refresh iterates every weakly registered per-video owner"] = (
    "for (SSShortVideoInsertDecorationViewManager *owner in hg999_homeElementOwners().allObjects)" in refresh
    and "hg999_refreshHomeElementOwner(owner)" in refresh)

# 按行为定位原生刷新逻辑，不强制要求私有 helper 名称。
workers = []
for match in re.finditer(r"(?:static\s+)?(?:void|BOOL)\s+(hg999_\w+)\s*\([^;{}]*\)\s*\{", source):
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
        lifecycle.count("%orig") == 1 and bool(re.search(r"%orig\s*;[\s\S]*hg999_\w+\(self\)", lifecycle)))
checks["both new Python contracts are wired before native package build"] = all(
    0 <= read(".github/workflows/build.yml").find("run: python3 Tests/" + test)
    < read(".github/workflows/build.yml").find("- name: Build Package")
    for test in ("check_home_settings.py", "check_home_elements.py"))

reason_model = body(source, r"static BOOL hg999_homeReasonMatchesFilters\([^;{}]*\)\s*\{")
checks["an ID-less badge must be the current card's native primary reason, by object identity"] = (
    "card.rcmdReasonModel == model" in reason_model and "currentVideoId.length == 0" in reason_model
    and "hg999_homeReasonBelongsToCard(" in reason_model
    and "[reasonVideoId isEqualToString:currentVideoId]" in reason_model
    and "self.rcmdReasonModel, owner.videoDataModel" in source)
checks["pending restoration is consumed per ready element before native call, never globally cleared"] = any(
    "&hg999_homeSuppressedElementsKey, nil" not in worker
    and worker.count("hg999_homePendingAfterRefreshBegins(") == 2
    and 0 <= worker.find("pending.unsignedIntegerValue, HG999HomeAuthorBit") < worker.find("[below updateSubViews]")
    and 0 <= worker.find("pending.unsignedIntegerValue, HG999HomeReasonBit") < worker.find("[above refreshRcmdReasonView]")
    for worker in workers)
reason_gate = body(source, r"^-\s*\(BOOL\)\s*shouldDisplayRcmdReasonView\s*\{")
checks["series banner uses the bound recommendation and its own switch"] = (
    "hg999_boundHomeReasonOwner(self)" in reason_gate
    and "hideSeries = hg999_hideHomeSeriesBannerEnabled()" in reason_gate
    and "schema.length == 0" in reason_model and "contentSchema.length == 0" in reason_model
    and "HG999HomeReasonNoRoute" in reason_model
    and "hideRank, filterCircle, hideCircle, hideSeries" in reason_gate)
checks["circle entry has an independent homepage switch alongside legacy ad filtering"] = (
    "hideCircle = hg999_hideHomeCircleEntryEnabled()" in reason_gate
    and "filterCircle = hg999_isShortVideoAdFilterEnabled()" in reason_gate
    and "hideRank || filterCircle || hideCircle || hideSeries" in reason_gate
    and "hg999_homeCircleFilterEnabled(filterCircle, hideCircle)" in reason_model
    and "hideHomeCircleEntry" in private)
checks["existing list appearance and disappearance forward into the same coalesced refresh"] = all(
    "hg999_refreshHomeElementVisibility();" in body(layout, r"^-\s*\(void\)\s*" + selector + r"[^;{}]*\{")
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
    displays, reasons = {}, {}
    for line in output.splitlines():
        fields = line.split()
        if fields[0] == "DISPLAY":
            values = list(map(int, fields[1:]))
            displays[tuple(map(bool, values[:4]))] = bool(values[4])
        elif fields[0] == "REASON":
            rec, data, route, rank, ads, series, outcome = map(int, fields[1:])
            reasons[(rec, data, route, bool(rank), bool(ads), bool(series))] = bool(outcome)
        else:
            print(line)
checks["all abstract display decisions use all 16 actual production outputs"] = len(displays) == 16


class Owner:
    """仅抽象对象身份，不替代 Objective-C/UIView。"""
    def __init__(self, model="A"):
        self.model = model
        self.context = "selected-home"
        self.handler_owned = True
        self.manager_binding = (self.context, weakref.ref(self), model)
        self.native = (True, True)
        self.reason = (9, 1, ROUTE_RANK)
        self.shown = self.native
        self.commits = []

    def bind(self, model, context="selected-home"):
        self.model, self.context = model, context
        self.manager_binding = (context, weakref.ref(self), model)


class Events:
    """队列与复用抽象；决策来自已编译的生产表。"""
    def __init__(self):
        self.master, self.author, self.rank, self.series = True, False, False, False
        self.ads = False
        self.circle = False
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
            # 同一 owner 的当前绑定；无效的陈旧管理器不得更新新绑定。
            if not owner.handler_owned or owner.manager_binding != (owner.context, weakref.ref(owner), owner.model):
                continue
            home_bound = owner.context == self.selected
            hide_rank = self.master and self.rank
            hide_circle = self.master and (self.ads or self.circle)
            hide_series = self.master and self.series
            matched = reasons[(*owner.reason, hide_rank, hide_circle, hide_series)]
            owner.shown = (
                displays[(owner.native[0], self.master and self.author, home_bound, True)],
                displays[(owner.native[1], hide_rank or hide_circle or hide_series, home_bound, matched)],
            )
            owner.commits.append((owner.model, owner.context, owner.shown))


ROUTE_OTHER, ROUTE_RANK, ROUTE_CIRCLE, ROUTE_NONE = range(4)


def reason_route(schema):
    """仅为 URL 解析抽象；生产实现使用 NSURLComponents。"""
    try:
        url = urlsplit(schema)
        if url.scheme.lower() != "sslocal" or url.path not in ("", "/"):
            return ROUTE_OTHER
        if url.hostname == "mainrank":
            return ROUTE_RANK
        if url.hostname == "guest_profile" and url.username is None and url.port is None:
            tabs = [value for key, value in parse_qsl(url.query, keep_blank_values=True)
                    if key == "hightlight_tab_type"]
            if tabs == ["7"]:
                return ROUTE_CIRCLE
    except (TypeError, ValueError, AttributeError):
        pass
    return ROUTE_OTHER


for schema, expected in (
    ("sslocal://mainRank", ROUTE_RANK), ("SSLOCAL://MAINRANK?rank_id=3", ROUTE_RANK),
    ("sslocal://mainRank/detail?title=hello", ROUTE_OTHER), ("sslocal://mainRank/", ROUTE_RANK),
    ("https://mainRank", ROUTE_OTHER), ("sslocal://mainRankExtra", ROUTE_OTHER),
    ("sslocal://other?next=sslocal://mainRank", ROUTE_OTHER),
    ("sslocal://other/mainRank", ROUTE_OTHER), ("sslocal:///mainRank", ROUTE_OTHER),
    ("sslocal://mainRank.evil", ROUTE_OTHER), ("", ROUTE_OTHER), (None, ROUTE_OTHER),
    ("sslocal://guest_profile?uid=1&hightlight_tab_type=7", ROUTE_CIRCLE),
    ("sslocal://guest_profile?hightlight_tab_type=7&uid=2", ROUTE_CIRCLE),
    ("sslocal://guest_profile?uid=3", ROUTE_OTHER),
    ("sslocal://guest_profile?hightlight_tab_type=6", ROUTE_OTHER),
    ("sslocal://guest_profile?hightlight_tab_type=7&hightlight_tab_type=7", ROUTE_OTHER),
    ("sslocal://guest_profile?hightlight_tab_type=7&hightlight_tab_type=2", ROUTE_OTHER),
    ("sslocal://guest_profile.evil?hightlight_tab_type=7", ROUTE_OTHER),
    ("sslocal://guest_profile:443?hightlight_tab_type=7", ROUTE_OTHER),
    ("sslocal://guest_profile/detail?hightlight_tab_type=7", ROUTE_OTHER),
    ("https://guest_profile?hightlight_tab_type=7", ROUTE_OTHER),
):
    checks["route abstraction exact match: " + repr(schema)] = reason_route(schema) == expected

events, owner = Events(), Owner()
events.owners.add(owner)
events.schedule(); events.drain()
checks["events: default off preserves native"] = owner.shown == (True, True)
events.author = True; events.schedule(); events.drain()
checks["events: author toggle does not change rank or series banner"] = owner.shown == (False, True)
events.rank = True; events.schedule(); events.drain()
checks["events: author and rank toggles are independent of series banner"] = owner.shown == (False, False)
events.series = True; events.schedule(); events.drain()
checks["events: enabling the series switch keeps an independently hidden rank hidden"] = owner.shown == (False, False)
events.master = False; events.schedule(); events.drain()
checks["events: master off restores native, all raw toggles retained"] = (
    owner.shown == (True, True) and events.author and events.rank and events.series)
owner.native = (False, False); events.schedule(); events.drain()
checks["events: never force-show native clear-screen/overflow hidden elements"] = owner.shown == (False, False)
owner.native = (True, True); events.master = True; events.series = False
for reason in ((8, 1, ROUTE_RANK), (9, 0, ROUTE_RANK), (9, 1, ROUTE_OTHER), (0, 0, ROUTE_OTHER)):
    owner.reason = reason; events.schedule(); events.drain()
    checks["events: non-rank/unknown passthrough " + repr(reason)] = owner.shown == (False, True)
owner.reason = (9, 1, ROUTE_RANK)

circle_only = Events()
circle_target, ordinary_profile = Owner("circle-target"), Owner("ordinary-profile")
circle_target.reason = (53, 1, ROUTE_CIRCLE)
ordinary_profile.reason = (53, 1, ROUTE_OTHER)
circle_only.circle = True
circle_only.owners.add(circle_target); circle_only.owners.add(ordinary_profile)
circle_only.schedule(); circle_only.drain()
checks["events: dedicated homepage circle setting hides only the exact circle card"] = (
    circle_target.shown[1] is False and ordinary_profile.shown[1] is True)
circle_only.master = False; circle_only.schedule(); circle_only.drain()
checks["events: master-off restores circle reason while retaining its raw preference"] = (
    circle_target.shown[1] is True and ordinary_profile.shown[1] is True and circle_only.circle)

filters = Events()
monthly, promo, series_a, series_b, profile, detail, other_category = (
    Owner(name) for name in ("rank", "promo", "series-a", "series-b", "profile", "detail", "real-drama"))
promo.reason = (53, 1, ROUTE_CIRCLE)
series_a.reason = series_b.reason = detail.reason = other_category.reason = (15, 1, ROUTE_NONE)
profile.reason = (53, 1, ROUTE_OTHER)
detail.bind("detail", "episode-detail")
other_category.bind("real-drama", "home-real-drama")
cards = (monthly, promo, series_a, series_b, profile, detail, other_category)
for card in cards:
    filters.owners.add(card)
for rank, ads, series, expected in (
    (False, True, False, (True, False, True, True, True, True, True)),
    (True, True, True, (False, False, False, False, True, True, True)),
    (True, False, True, (False, True, False, False, True, True, True)),
    (False, False, True, (True, True, False, False, True, True, True)),
    (False, False, False, (True, True, True, True, True, True, True)),
):
    filters.rank, filters.ads, filters.series = rank, ads, series
    filters.schedule(); filters.drain()
    checks[f"events: rank={rank} ads={ads} series={series} independently refresh eligible cards"] = (
        tuple(card.shown[1] for card in cards) == expected)
filters.series = True
filters.selected = "home-real-drama"
filters.schedule(); filters.drain()
checks["events: selection applies to another home list and preserves episode detail"] = (
    other_category.shown[1] is False and series_a.shown[1] is True and detail.shown[1] is True)
filters.master = False
filters.schedule(); filters.drain()
checks["events: plugin master restores series eligibility and preserves preference"] = (
    other_category.shown[1] is True and filters.series)

owner.bind("detail", "non-home-detail"); events.schedule(); events.drain()
checks["events: non-home page preserves all native gates"] = owner.shown == (True, True)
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
checks["events: leaving home re-queries native to restore, no stored visibility replay"] = owner.shown == (True, True)
events.selected = "selected-home"; events.author = False; events.rank = False; events.series = False
events.schedule(); events.drain()
checks["events: reopening with all switches off preserves current native"] = owner.shown == (True, True)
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
print("UIKit call ordering and device behavior require separate validation.")
if not all(checks.values()):
    raise SystemExit(1)
