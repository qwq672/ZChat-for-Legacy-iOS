#import <UIKit/UIKit.h>
#import "ZCAppDelegate.h"
#import "ZCBootTrace.h"

int main(int argc, char *argv[]) {
    @autoreleasepool {
        ZCBootTraceSetup();
        ZCBootTrace(@"main_enter");
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([ZCAppDelegate class]));
    }
}
