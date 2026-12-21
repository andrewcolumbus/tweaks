include ../ios6.mk

INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = SlimBanners

SlimBanners_FILES = Tweak.x TestBanner.m
SlimBanners_CFLAGS = -fobjc-arc
SlimBanners_FRAMEWORKS = UIKit QuartzCore CoreGraphics

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
