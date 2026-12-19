TARGET := iphone:clang:7.1:5.0
ARCHS := armv7

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = ZChat

ZChat_FILES = $(wildcard *.m)
ZChat_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore Security CFNetwork ImageIO
ZChat_CFLAGS = -fobjc-arc -fobjc-legacy-dispatch -fno-objc-exceptions -Wno-deprecated-declarations -Wno-unused-variable -Wno-unused-function
ZChat_LDFLAGS = -framework UIKit -framework Foundation -framework CoreGraphics -framework QuartzCore -framework Security -framework CFNetwork -framework ImageIO

include $(THEOS_MAKE_PATH)/application.mk
