TARGET := iphone:clang:16.5:15.0
ARCHS = arm64
INSTALL_TARGET_PROCESSES = Alza

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AlzaTweak

AlzaTweak_FILES = $(wildcard Sources/*.m)
AlzaTweak_CFLAGS = -fobjc-arc -Wall -Wno-unused-function
AlzaTweak_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk
