include ../ios6.mk

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = SwipeBack

SwipeBack_FILES = Tweak.x
SwipeBack_CFLAGS = -fobjc-arc
SwipeBack_FRAMEWORKS = UIKit QuartzCore CoreGraphics

include $(THEOS_MAKE_PATH)/tweak.mk

# Cydia only shows an icon that is a file on the phone. "Icon" in control points here.
after-stage::
	$(ECHO_NOTHING)mkdir -p "$(THEOS_STAGING_DIR)/Library/Application Support/$(TWEAK_NAME)"$(ECHO_END)
	$(ECHO_NOTHING)cp icon.png "$(THEOS_STAGING_DIR)/Library/Application Support/$(TWEAK_NAME)/icon.png"$(ECHO_END)
