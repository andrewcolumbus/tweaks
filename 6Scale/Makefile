include ../ios6.mk

INSTALL_TARGET_PROCESSES = Preferences SpringBoard

include $(THEOS)/makefiles/common.mk

ifeq ($(wildcard vendor/mbedtls/library/ssl_tls.c),)
$(error mbedTLS is missing. Run ./fetch-mbedtls.sh)
endif

# The daemon, which is also the 6scale command
TOOL_NAME = 6scaled
6scaled_FILES = $(filter-out daemon/plat_test.c,$(wildcard daemon/*.c)) $(wildcard vendor/mbedtls/library/*.c) \
	vendor/cjson/cJSON.c vendor/wireguard-lwip/crypto.c $(wildcard vendor/wireguard-lwip/crypto/refc/*.c)
6scaled_CFLAGS = -std=gnu11 -O2 -Ivendor/mbedtls/include -DMBEDTLS_CONFIG_FILE='"$(CURDIR)/vendor/mbedtls_config.h"'
6scaled_FRAMEWORKS = CoreFoundation SystemConfiguration
6scaled_LDFLAGS = -Wl,-dead_strip_dylibs
6scaled_INSTALL_PATH = /usr/libexec

# The status bar symbol
TWEAK_NAME = 6Scale
6Scale_FILES = Tweak.x
6Scale_CFLAGS = -fobjc-arc
6Scale_FRAMEWORKS = UIKit

# The Settings pane
BUNDLE_NAME = 6ScalePrefs
6ScalePrefs_FILES = $(wildcard prefs/*.m) daemon/ipc_client.c daemon/util.c vendor/qrcodegen/qrcodegen.c
6ScalePrefs_CFLAGS = -fobjc-arc
6ScalePrefs_RESOURCE_DIRS = prefs/Resources
6ScalePrefs_FRAMEWORKS = UIKit CoreGraphics QuartzCore
6ScalePrefs_PRIVATE_FRAMEWORKS = Preferences
6ScalePrefs_INSTALL_PATH = /Library/PreferenceBundles

include $(THEOS_MAKE_PATH)/tool.mk
include $(THEOS_MAKE_PATH)/tweak.mk
include $(THEOS_MAKE_PATH)/bundle.mk

internal-stage::
	$(ECHO_NOTHING)mkdir -p $(THEOS_STAGING_DIR)/usr/bin && ln -sf ../libexec/6scaled $(THEOS_STAGING_DIR)/usr/bin/6scale$(ECHO_END)
