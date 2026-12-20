#import <Foundation/Foundation.h>

// Lightweight ring-buffer log for the mbedTLS transport, viewable from
// Settings -> 网络诊断. One line per request with result summary.
@interface ZCTransportLog : NSObject

+ (NSString *)logFilePath;
+ (void)appendLine:(NSString *)line;
+ (NSString *)content;
+ (void)clear;

@end
