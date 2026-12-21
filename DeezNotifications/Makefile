include ../ios6.mk

INSTALL_TARGET_PROCESSES = SpringBoard Preferences

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = DeezNotifications DeezNotificationsPrefs
TWEAK_NAME = DeezNotificationsLoader

# The widget. iOS 6 only loads widgets from this folder.
DeezNotifications_FILES = DeezNotificationsController.m DNCore.m DNGlyphs.m DNIcons.m DNSystem.m DNTileView.m
DeezNotifications_CFLAGS = -fobjc-arc
DeezNotifications_FRAMEWORKS = UIKit CoreGraphics QuartzCore AVFoundation CoreLocation
DeezNotifications_INSTALL_PATH = /System/Library/WeeAppPlugins

# The page in Settings.
DeezNotificationsPrefs_FILES = Prefs/DeezNotificationsPrefsController.m DNCore.m
DeezNotificationsPrefs_CFLAGS = -fobjc-arc -I.
DeezNotificationsPrefs_FRAMEWORKS = UIKit CoreGraphics
DeezNotificationsPrefs_PRIVATE_FRAMEWORKS = Preferences
DeezNotificationsPrefs_RESOURCE_DIRS = Prefs/Resources
DeezNotificationsPrefs_INSTALL_PATH = /Library/PreferenceBundles

# Switches the widget on after installing.
DeezNotificationsLoader_FILES = Loader.x DNCore.m
DeezNotificationsLoader_CFLAGS = -fobjc-arc
DeezNotificationsLoader_FRAMEWORKS = CoreGraphics

include $(THEOS_MAKE_PATH)/bundle.mk
include $(THEOS_MAKE_PATH)/tweak.mk
