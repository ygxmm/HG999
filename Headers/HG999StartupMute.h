#pragma once
#import <Foundation/Foundation.h>
FOUNDATION_EXPORT BOOL HG999StartupMuted(void);
FOUNDATION_EXPORT void HG999ReleaseStartupMute(void);
FOUNDATION_EXPORT NSNotificationName const HG999StartupMuteDidEnd;
