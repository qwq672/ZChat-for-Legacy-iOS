TARGET := iphone:clang:10.3:6.0
ARCHS := armv7

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = ZChat

ZChat_FILES = $(wildcard *.m)
ZChat_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore Security CFNetwork
ZChat_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-variable -Wno-unused-function
ZChat_LDFLAGS = -framework UIKit -framework Foundation -framework CoreGraphics -framework QuartzCore -framework Security -framework CFNetwork -lgcc_s.1

include $(THEOS_MAKE_PATH)/application.mk
