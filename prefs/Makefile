TARGET := iphone:clang:latest:14.0
ARCHS ?= arm64 arm64e
PO_SDK_VERSION ?= 15.6

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME = AliNfcTapPrefs

AliNfcTapPrefs_FILES = ANTapRootListController.m
AliNfcTapPrefs_FRAMEWORKS = UIKit Foundation
AliNfcTapPrefs_PRIVATE_FRAMEWORKS = Preferences
AliNfcTapPrefs_INSTALL_PATH = /Library/PreferenceBundles
AliNfcTapPrefs_BUNDLE_INFO_PLIST = Info.plist
AliNfcTapPrefs_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-variable
ADDITIONAL_CFLAGS += $(EXTRA_CFLAGS)

include $(THEOS_MAKE_PATH)/bundle.mk
