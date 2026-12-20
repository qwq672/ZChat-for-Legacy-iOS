#import "ZCTransportLog.h"

static const unsigned long long ZCTransportLogMaxBytes = 256 * 1024;

@implementation ZCTransportLog

+ (NSString *)logFilePath {
    static NSString *path = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSArray *dirs = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
        NSString *dir = dirs.count > 0 ? dirs[0] : NSTemporaryDirectory();
        path = [[dir stringByAppendingPathComponent:@"zchat-transport.log"] copy];
    });
    return path;
}

+ (void)appendLine:(NSString *)line {
    if (line.length == 0) {
        return;
    }
    @synchronized (self) {
        NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
        [formatter setDateFormat:@"MM-dd HH:mm:ss"];
        NSString *entry = [NSString stringWithFormat:@"[%@] %@\n", [formatter stringFromDate:[NSDate date]], line];

        NSString *path = [self logFilePath];
        NSFileManager *fileManager = [NSFileManager defaultManager];
        if (![fileManager fileExistsAtPath:path]) {
            [entry writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
            return;
        }
        NSDictionary *attributes = [fileManager attributesOfItemAtPath:path error:NULL];
        unsigned long long size = [[attributes objectForKey:NSFileSize] unsignedLongLongValue];
        if (size > ZCTransportLogMaxBytes) {
            // Keep the tail half to stay bounded.
            NSData *data = [NSData dataWithContentsOfFile:path];
            if (data.length > ZCTransportLogMaxBytes / 2) {
                NSData *tail = [data subdataWithRange:NSMakeRange(data.length - ZCTransportLogMaxBytes / 2, ZCTransportLogMaxBytes / 2)];
                [tail writeToFile:path atomically:NO];
            }
        }
        NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
        if (handle) {
            [handle seekToEndOfFile];
            [handle writeData:[entry dataUsingEncoding:NSUTF8StringEncoding]];
            [handle closeFile];
        }
    }
}

+ (NSString *)content {
    @synchronized (self) {
        NSData *data = [NSData dataWithContentsOfFile:[self logFilePath]];
        if (data.length == 0) {
            return @"";
        }
        NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        return text.length > 0 ? text : @"";
    }
}

+ (void)clear {
    @synchronized (self) {
        [[NSFileManager defaultManager] removeItemAtPath:[self logFilePath] error:NULL];
    }
}

@end
