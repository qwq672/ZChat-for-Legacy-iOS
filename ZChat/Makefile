TARGET := iphone:clang:7.1:4.0
ARCHS := armv7

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = ZChat

ZChat_FILES = $(wildcard *.m) ZCARCCompat.c $(wildcard mbedtls/library/*.c)
ZChat_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore Security CFNetwork ImageIO AVFoundation
ZChat_CFLAGS = -fobjc-arc -fobjc-legacy-dispatch -fno-objc-exceptions -Wno-deprecated-declarations -Wno-unused-variable -Wno-unused-function -Imbedtls/include -D_FORTIFY_SOURCE=0
ZChat_CCFLAGS = -Imbedtls/include -Wno-unused-function -Wno-unused-variable -D_FORTIFY_SOURCE=0
ZChat_LDFLAGS = -framework UIKit -framework Foundation -framework CoreGraphics -framework QuartzCore -framework Security -framework CFNetwork -framework ImageIO -framework AVFoundation

include $(THEOS_MAKE_PATH)/application.mk
