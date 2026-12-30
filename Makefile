TARGET := iphone:clang:latest:14.0
ARCHS ?= arm64 arm64e
PO_SDK_VERSION ?= 15.6
FINALPACKAGE ?= 1

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AliNfcTap

AliNfcTap_FILES = Tweak.xm
AliNfcTap_FRAMEWORKS = Foundation UIKit UserNotifications CoreFoundation
AliNfcTap_CFLAGS = -fobjc-arc -Wno-unused-variable -Wno-deprecated-declarations -Wno-arc-performSelector-leaks

ADDITIONAL_CFLAGS += $(EXTRA_CFLAGS)
AliNfcTap_CFLAGS += $(ADDITIONAL_CFLAGS)

include $(THEOS_MAKE_PATH)/tweak.mk

# filter 以 XML 落盘（roothide Patcher 只认 XML/二进制）
before-package::
	@mkdir -p "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries"
	@cp AliNfcTap.plist "$(THEOS_STAGING_DIR)/Library/MobileSubstrate/DynamicLibraries/AliNfcTap.plist"

# 暂存区权限正规化（Windows/VM 往返可能丢可执行位）
after-stage::
	@find "$(THEOS_STAGING_DIR)" -type d -exec chmod 0755 {} + 2>/dev/null || true
	@find "$(THEOS_STAGING_DIR)" -type f -exec chmod 0644 {} + 2>/dev/null || true
	@find "$(THEOS_STAGING_DIR)" \( -name '*.dylib' -o -name 'AliNfcTapPrefs' -o -path '*/DEBIAN/*' \) -type f -exec chmod 0755 {} + 2>/dev/null || true

SUBPROJECTS += prefs
include $(THEOS_MAKE_PATH)/aggregate.mk
