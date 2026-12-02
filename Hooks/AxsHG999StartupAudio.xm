#import <objc/runtime.h>
#import <substrate.h>

#import "AxsHG999Private.h"

#import "AxsHG999StartupMute.h"

@interface AxsHG999StartupAudioMuteState : NSObject
@property (nonatomic, assign) BOOL intendedMuted;
@end

@implementation AxsHG999StartupAudioMuteState
@end

static char axs_hg999_startupAudioMuteStateKey;
static NSRecursiveLock *axs_hg999_startupAudioLock;
static NSHashTable *axs_hg999_startupAudioEngines;
static id axs_hg999_startupAudioMuteObserver;
static IMP axs_hg999_originalSetMuted;
static IMP axs_hg999_originalPrepareToPlay;
static IMP axs_hg999_originalPlay;

static void axs_hg999_startupAudioInitializeState(void) {
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        axs_hg999_startupAudioLock = [[NSRecursiveLock alloc] init];
        axs_hg999_startupAudioEngines = [NSHashTable weakObjectsHashTable];
    });
}

// 调用方持有启动静音锁；弱集合避免播放器复用/销毁时延长引擎生命周期。
static AxsHG999StartupAudioMuteState *axs_hg999_audioStateForEngine(id engine,
                                                                    BOOL create,
                                                                    BOOL initialIntent) {
    AxsHG999StartupAudioMuteState *state = objc_getAssociatedObject(
        engine, &axs_hg999_startupAudioMuteStateKey);
    if (!state && create) {
        state = [[AxsHG999StartupAudioMuteState alloc] init];
        state.intendedMuted = initialIntent;
        objc_setAssociatedObject(engine, &axs_hg999_startupAudioMuteStateKey,
                                 state, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (state) [axs_hg999_startupAudioEngines addObject:engine];
    return state;
}

// 每次 prepare/play 都重施静音；直接调用原 IMP，避免 setter Hook 重入。
static void axs_hg999_enforceStartupMute(TTVideoEngine *engine) {
    axs_hg999_startupAudioInitializeState();
    [axs_hg999_startupAudioLock lock];
    @try {
        if (!AxsHG999StartupMuted()) return;
        (void)axs_hg999_audioStateForEngine(engine, YES, engine.muted);
        ((void (*)(id, SEL, BOOL))axs_hg999_originalSetMuted)(
            engine, @selector(setMuted:), YES);
    } @finally {
        [axs_hg999_startupAudioLock unlock];
    }
}

static void axs_hg999_restoreStartupAudioIntent(void) {
    axs_hg999_startupAudioInitializeState();
    [axs_hg999_startupAudioLock lock];
    @try {
        NSArray *engines = [axs_hg999_startupAudioEngines.allObjects copy];
        for (TTVideoEngine *engine in engines) {
            AxsHG999StartupAudioMuteState *state = objc_getAssociatedObject(
                engine, &axs_hg999_startupAudioMuteStateKey);
            if (!state) continue;
            BOOL intendedMuted = state.intendedMuted;
            objc_setAssociatedObject(engine, &axs_hg999_startupAudioMuteStateKey,
                                     nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [axs_hg999_startupAudioEngines removeObject:engine];
            // 直接使用原 setter，保持原生 mute 请求并避免 Hook 重入。
            ((void (*)(id, SEL, BOOL))axs_hg999_originalSetMuted)(
                engine, @selector(setMuted:), intendedMuted);
        }
    } @finally {
        [axs_hg999_startupAudioLock unlock];
    }
}

static void axs_hg999_hookSetMuted(TTVideoEngine *engine, SEL selector, BOOL muted) {
    axs_hg999_startupAudioInitializeState();
    [axs_hg999_startupAudioLock lock];
    @try {
        if (AxsHG999StartupMuted()) {
            AxsHG999StartupAudioMuteState *state = axs_hg999_audioStateForEngine(
                engine, YES, muted);
            // 捕获原生请求后强制静音；原 setter 直调，不再次进入本 Hook。
            state.intendedMuted = muted;
            ((void (*)(id, SEL, BOOL))axs_hg999_originalSetMuted)(engine, selector, YES);
            return;
        }

        if (objc_getAssociatedObject(engine, &axs_hg999_startupAudioMuteStateKey)) {
            objc_setAssociatedObject(engine, &axs_hg999_startupAudioMuteStateKey,
                                     nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            [axs_hg999_startupAudioEngines removeObject:engine];
        }
        ((void (*)(id, SEL, BOOL))axs_hg999_originalSetMuted)(engine, selector, muted);
    } @finally {
        [axs_hg999_startupAudioLock unlock];
    }
}

static void axs_hg999_hookPrepareToPlay(TTVideoEngine *engine, SEL selector) {
    axs_hg999_enforceStartupMute(engine);
    ((void (*)(id, SEL))axs_hg999_originalPrepareToPlay)(engine, selector);
}

static void axs_hg999_hookPlay(TTVideoEngine *engine, SEL selector) {
    axs_hg999_enforceStartupMute(engine);
    ((void (*)(id, SEL))axs_hg999_originalPlay)(engine, selector);
}

static void axs_hg999_installStartupAudioHooks(void) {
    Class engineClass = objc_lookUpClass("TTVideoEngine");
    SEL setMutedSelector = @selector(setMuted:);
    SEL prepareSelector = @selector(prepareToPlay);
    SEL playSelector = @selector(play);
    // 全量预检：任一必需入口缺失即不安装，避免播放器处于半 Hook 状态。
    if (!engineClass || !class_getInstanceMethod(engineClass, setMutedSelector) ||
        !class_getInstanceMethod(engineClass, prepareSelector) ||
        !class_getInstanceMethod(engineClass, playSelector)) return;

    MSHookMessageEx(engineClass, setMutedSelector,
                    (IMP)axs_hg999_hookSetMuted, &axs_hg999_originalSetMuted);
    MSHookMessageEx(engineClass, prepareSelector,
                    (IMP)axs_hg999_hookPrepareToPlay, &axs_hg999_originalPrepareToPlay);
    MSHookMessageEx(engineClass, playSelector,
                    (IMP)axs_hg999_hookPlay, &axs_hg999_originalPlay);
}

__attribute__((constructor)) static void axs_hg999_startupAudioConstructor(void) {
    @autoreleasepool {
        axs_hg999_startupAudioInitializeState();
        axs_hg999_installStartupAudioHooks();
        axs_hg999_startupAudioMuteObserver = [[NSNotificationCenter defaultCenter]
            addObserverForName:AxsHG999StartupMuteDidEnd
                        object:nil
                         queue:nil
                    usingBlock:^(__unused NSNotification *note) {
            axs_hg999_restoreStartupAudioIntent();
        }];
    }
}
