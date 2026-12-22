include ../ios6.mk

INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = 6Switch

6Switch_FILES = Tweak.x SXTray.m SXCard.m SXPages.m SXGlyphs.m SXMaterials.m SXShots.m SXSystem.m SXLayout.c
6Switch_CFLAGS = -fobjc-arc
6Switch_FRAMEWORKS = UIKit CoreGraphics QuartzCore
6Switch_PRIVATE_FRAMEWORKS = BackBoardServices

include $(THEOS_MAKE_PATH)/tweak.mk
