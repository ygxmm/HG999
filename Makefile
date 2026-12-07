DEBUG = 0
FINALPACKAGE = 1

ARCHS = arm64 arm64e

# 编译工具包与部署目标由主插件和设置面板共用。
include HG999Build.mk
include $(THEOS)/makefiles/common.mk

TWEAK_NAME = HG999
HG999_FILES = $(wildcard Hooks/*.xm Sources/*.m)
HG999_CFLAGS = -fobjc-arc -I./Headers -I./Sources -DHG999_PACKAGE_VERSION=$(THEOS_PACKAGE_BASE_VERSION)
HG999_FRAMEWORKS = UIKit Foundation CoreFoundation QuartzCore AVFoundation MediaPlayer
HG999_LIBRARIES = substrate

include $(THEOS_MAKE_PATH)/tweak.mk
