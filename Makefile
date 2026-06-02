THEOS_DEVICE_IP = localhost
THEOS_DEVICE_PORT = 2222
ARCHS = arm64
TARGET = iphone:latest:15.0

TWEAK_NAME = YouLyPlus

YouLyPlus_FILES = YouLyPlusTweak/YouLyPlus.m
YouLyPlus_CFLAGS = -fobjc-arc -Wno-unused-variable -Wno-unused-function
YouLyPlus_FRAMEWORKS = Foundation UIKit WebKit
YouLyPlus_LIBRARIES =

INSTALL_TARGET_PROCESSES = TIDAL

include $(THEOS)/makefiles/common.mk
include $(THEOS_MAKE_PATH)/tweak.mk
