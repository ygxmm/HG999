#import <objc/runtime.h>
#import <substrate.h>

#import "HG999Private.h"

#import "HG999StartupMute.h"

@interface HG999StartupAudioMuteState : NSObject
@property (nonatomic, assign) BOOL intendedMuted;
@end

@implementation HG999StartupAudioMuteState
@end

static char hg999_startupAudioMuteStateKey;
static NSRecursiveLock *hg999_startupAudioLock;
static NSHashTable *hg999_startupAudioEngines;
static id hg999_startupAudioMuteObserver;
static IMP hg999_originalSetMuted;
static IMP hg999_originalPrepareToPlay;
static IMP hg999_originalPlay;

static void hg999_startupAudioInitializeState(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        hg999_startupAudioLock = [[NSRecursiveLock alloc] init];
        hg999_startupAudioEngines = [NSHashTable weakObjectsHashTable];
    });
}

// 调用方持有启动静音锁；弱集合避免播放器复用/销毁时延长引擎生命周期。
static HG999StartupAudioMuteState *hg999_audioStateForEngine(id engine,
                                                                    BOOL create,
                                                                    BOOL initialIntent) {
    HG999StartupAudioMuteState *state = objc_getAssociatedObject(
        engine, &hg999_startupAudioMuteStateKey);
    if (!state && create) {
        state = [[HG999StartupAudioMuteState alloc] init];
        state.intendedMuted = initialIntent;
        objc_setAssociatedObject(engine, &hg999_startupAudioMuteStateKey,
                                 state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (state) [hg999_startupAudioEngines addObject:engine];
    return state;
}

// 每次 prepare/play 都重施静音；直接调用原 IMP，避免 setter Hook 重入。
static void hg999_enforceStartupMute(TTVideoEngine *engine) {
    hg999_startupAudioInitializeState();
    [hg999_startupAudioLock lock];
    @try {
        if (!HG999StartupMuted()) return;
        (void)hg999_audioStateForEngine(engine, YES, engine.muted);
        ((void (*)(id, SEL, BOOL))hg999_originalSetMuted)(
            engine, @selector(setMuted:), YES);
    } @finally {
        [hg999_startupAudioLock unlock];
    }
}

static void hg999_restoreStartupAudioIntent(void) {
    hg999_startupAudioInitializeState();
    [hg999_startupAudioLock lock];
    @try {
        NSArray *engines = [hg999_startupAudioEngines.allObjects copy];
        for (TTVideoEngine *engine in engines) {
            HG999StartupAudioMuteState *state = objc_getAssociatedObject(
                engine, &hg999_startupAudioMuteStateKey);
            if (!state) continue;
            BOOL intendedMuted = state.intendedMuted;
            objc_setAssociatedObject(engine, &hg999_startupAudioMuteStateKey,
                                     nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [hg999_startupAudioEngines removeObject:engine];
            // 直接使用原 setter，保持原生 mute 请求并避免 Hook 重入。
            ((void (*)(id, SEL, BOOL))hg999_originalSetMuted)(
                engine, @selector(setMuted:), intendedMuted);
        }
    } @finally {
        [hg999_startupAudioLock unlock];
    }
}

static void hg999_hookSetMuted(TTVideoEngine *engine, SEL selector, BOOL muted) {
    hg999_startupAudioInitializeState();
    [hg999_startupAudioLock lock];
    @try {
        if (HG999StartupMuted()) {
            HG999StartupAudioMuteState *state = hg999_audioStateForEngine(
                engine, YES, muted);
            // 捕获原生请求后强制静音；原 setter 直调，不再次进入本 Hook。
            state.intendedMuted = muted;
            ((void (*)(id, SEL, BOOL))hg999_originalSetMuted)(engine, selector, YES);
            return;
        }

        if (objc_getAssociatedObject(engine, &hg999_startupAudioMuteStateKey)) {
            objc_setAssociatedObject(engine, &hg999_startupAudioMuteStateKey,
                                     nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [hg999_startupAudioEngines removeObject:engine];
        }
        ((void (*)(id, SEL, BOOL))hg999_originalSetMuted)(engine, selector, muted);
    } @finally {
        [hg999_startupAudioLock unlock];
    }
}

static void hg999_hookPrepareToPlay(TTVideoEngine *engine, SEL selector) {
    hg999_enforceStartupMute(engine);
    ((void (*)(id, SEL))hg999_originalPrepareToPlay)(engine, selector);
}

static void hg999_hookPlay(TTVideoEngine *engine, SEL selector) {
    hg999_enforceStartupMute(engine);
    ((void (*)(id, SEL))hg999_originalPlay)(engine, selector);
}

static void hg999_installStartupAudioHooks(void) {
    Class engineClass = objc_lookUpClass("TTVideoEngine");
    SEL setMutedSelector = @selector(setMuted:);
    SEL prepareSelector = @selector(prepareToPlay);
    SEL playSelector = @selector(play);
    // 全量预检：任一必需入口缺失即不安装，避免播放器处于半 Hook 状态。
    if (!engineClass || !class_getInstanceMethod(engineClass, setMutedSelector) ||
        !class_getInstanceMethod(engineClass, prepareSelector) ||
        !class_getInstanceMethod(engineClass, playSelector)) return;

    MSHookMessageEx(engineClass, setMutedSelector,
                    (IMP)hg999_hookSetMuted, &hg999_originalSetMuted);
    MSHookMessageEx(engineClass, prepareSelector,
                    (IMP)hg999_hookPrepareToPlay, &hg999_originalPrepareToPlay);
    MSHookMessageEx(engineClass, playSelector,
                    (IMP)hg999_hookPlay, &hg999_originalPlay);
}

__attribute__((constructor)) static void hg999_startupAudioConstructor(void) {
    @autoreleasepool {
        hg999_startupAudioInitializeState();
        hg999_installStartupAudioHooks();
        hg999_startupAudioMuteObserver = [[NSNotificationCenter defaultCenter]
            addObserverForName:HG999StartupMuteDidEnd
                        object:nil
                         queue:nil
                    usingBlock:^(__unused NSNotification *note) {
            hg999_restoreStartupAudioIntent();
        }];
    }
}
