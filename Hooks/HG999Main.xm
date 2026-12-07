#import "HG999Private.h"

%ctor {
    @autoreleasepool {
        // 启动配置模块并载入当前偏好快照。
        (void)[[HG999Config hg999_shared] hg999_isEnabled];
    }
}
