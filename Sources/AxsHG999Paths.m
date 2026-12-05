#import "AxsHG999Private.h"

// 返回红果应用容器内偏好文件的可写路径，不使用系统全局偏好目录。
NSString *axs_hg999_preferencesPath(void) {
    NSURL *url = [[NSFileManager defaultManager] URLsForDirectory:NSApplicationSupportDirectory
                                                        inDomains:NSUserDomainMask].firstObject;
    if (!url) {
        return nil;
    }
    return [[url URLByAppendingPathComponent:@"HG999" isDirectory:YES]
            URLByAppendingPathComponent:@"preferences.plist"].path;
}
