include ../ios6.mk

INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = Dark6

Dark6_FILES = Tweak.x D6Theme.m D6Surface.m D6Color.c
Dark6_CFLAGS = -fobjc-arc
Dark6_FRAMEWORKS = UIKit CoreGraphics QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
