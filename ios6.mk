# Shared settings for every iOS 6 tweak here. Include this first in a tweak's Makefile.

TWEAKS_ROOT := $(patsubst %/,%,$(dir $(abspath $(lastword $(MAKEFILE_LIST)))))
export THEOS ?= $(HOME)/theos

# SDK version, then the oldest iOS the tweak runs on (scripts/install-sdk.sh).
# armv7 alone covers every iOS 6 device, including the armv7s iPhone 5 and iPad 4.
export TARGET := iphone:clang:6.0:6.0
export ARCHS := armv7

# Compile with Apple's clang, but link with classic ld64 (scripts/build-ld64.sh).
# The linker in Xcode 27 and later makes armv7 binaries that crash on iOS 6.
SDKBINPATH := $(THEOS)/toolchain/macosx/iphone/bin
_THEOS_TARGET_SDK_BIN_PREFIX := armv7-apple-darwin11-
IOS6_TOOL := $(SDKBINPATH)/$(_THEOS_TARGET_SDK_BIN_PREFIX)

ifeq ($(wildcard $(IOS6_TOOL)ld),)
$(error Classic ld64 is missing. Run $(TWEAKS_ROOT)/scripts/build-ld64.sh)
endif

TARGET_CC := $(shell xcrun -f clang)
TARGET_CXX := $(shell xcrun -f clang++)
TARGET_LD := $(TARGET_CC)
TARGET_LIPO := $(IOS6_TOOL)lipo
TARGET_STRIP := $(IOS6_TOOL)strip
TARGET_LIBTOOL := $(IOS6_TOOL)libtool
TARGET_CODESIGN_ALLOCATE := $(IOS6_TOOL)codesign_allocate
TARGET_DSYMUTIL := $(shell xcrun -f dsymutil)

# Theos only links Substrate by itself when the SDK is new enough for clang modules.
ADDITIONAL_LDFLAGS += -framework CydiaSubstrate

# @available() looks for this newer function at run time and manages without it on iOS 6.
ADDITIONAL_LDFLAGS += -Wl,-U,__availability_version_check

# The dpkg on iOS 6 can't read xz. gzip always works.
THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip

# Device settings live in ssh_config, which also turns on the old SSH algorithms.
export THEOS_DEVICE_IP ?= -F$(TWEAKS_ROOT)/ssh_config ios6

# Cydia only shows an icon that is a file on the phone, so every package carries its icon.png.
# Its control file gets a matching Icon line, unless it already has one.
IOS6_NAME = $(notdir $(THEOS_PROJECT_DIR))
IOS6_ICON_DIR = $(THEOS_STAGING_DIR)/Library/Application Support/$(IOS6_NAME)
IOS6_ICON_LINE = Icon: file:///Library/Application%20Support/$(IOS6_NAME)/icon.png
IOS6_CONTROL = $(THEOS_STAGING_DIR)/DEBIAN/control

# The rules below come before Theos's own, and make would otherwise run the first one by default.
.DEFAULT_GOAL := all

after-stage::
	$(ECHO_NOTHING)[ ! -f icon.png ] || { mkdir -p "$(IOS6_ICON_DIR)" && cp icon.png "$(IOS6_ICON_DIR)/icon.png"; }$(ECHO_END)

internal-package::
	$(ECHO_NOTHING)[ ! -f icon.png ] || grep -q '^Icon:' "$(IOS6_CONTROL)" || echo "$(IOS6_ICON_LINE)" >> "$(IOS6_CONTROL)"$(ECHO_END)
