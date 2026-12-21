include ../../ios6.mk

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = LiveClockPrefs

LiveClockPrefs_FILES = LCSettingsPane.m
LiveClockPrefs_CFLAGS = -fobjc-arc
LiveClockPrefs_FRAMEWORKS = UIKit
LiveClockPrefs_PRIVATE_FRAMEWORKS = Preferences
LiveClockPrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/bundle.mk
