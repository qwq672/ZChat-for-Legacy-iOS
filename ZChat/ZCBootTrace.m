#import "ZCBootTrace.h"
#import <signal.h>
#import <unistd.h>
#import <fcntl.h>
#import <stdio.h>

static int gZCBootTraceFD = -1;

static void ZCBootTraceWriteRaw(const char *bytes, size_t length) {
    if (gZCBootTraceFD >= 0 && bytes != NULL && length > 0) {
        write(gZCBootTraceFD, bytes, length);
    }
}

static void ZCBootTraceUncaughtExceptionHandler(NSException *exception) {
    NSString *text = [NSString stringWithFormat:@"[ZChatBoot] EXCEPTION %@: %@\n%@\n",
                      exception.name ?: @"?",
                      exception.reason ?: @"?",
                      [exception.callStackSymbols componentsJoinedByString:@"\n"]];
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    if (data.length > 0) {
        ZCBootTraceWriteRaw((const char *)data.bytes, data.length);
    }
    if (gZCBootTraceFD >= 0) {
        fsync(gZCBootTraceFD);
    }
}

static void ZCBootTraceSignalHandler(int signalNumber) {
    char buffer[64];
    int length = snprintf(buffer, sizeof(buffer), "[ZChatBoot] SIGNAL %d\n", signalNumber);
    if (length > 0) {
        ZCBootTraceWriteRaw(buffer, (size_t)length);
    }
    if (gZCBootTraceFD >= 0) {
        fsync(gZCBootTraceFD);
    }
    signal(signalNumber, SIG_DFL);
    raise(signalNumber);
}

static void ZCBootTraceOpenIfNeeded(void) {
    if (gZCBootTraceFD >= 0) {
        return;
    }
    NSArray *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *directory = documents.count > 0 ? documents[0] : NSTemporaryDirectory();
    if (directory.length == 0) {
        directory = @"/tmp";
    }
    NSString *path = [directory stringByAppendingPathComponent:@"zchat_boot.log"];
    const char *filePath = [path fileSystemRepresentation];
    if (filePath != NULL) {
        gZCBootTraceFD = open(filePath, O_WRONLY | O_CREAT | O_APPEND, 0644);
    }
}

void ZCBootTraceSetup(void) {
    ZCBootTraceOpenIfNeeded();
    // 老系统上部分 CFStream/socket 写入关闭连接时可能产生 SIGPIPE，默认动作会直接终止进程。
    signal(SIGPIPE, SIG_IGN);
    NSSetUncaughtExceptionHandler(&ZCBootTraceUncaughtExceptionHandler);
    signal(SIGABRT, ZCBootTraceSignalHandler);
    signal(SIGSEGV, ZCBootTraceSignalHandler);
    signal(SIGBUS, ZCBootTraceSignalHandler);
    signal(SIGILL, ZCBootTraceSignalHandler);
    signal(SIGTRAP, ZCBootTraceSignalHandler);
}

void ZCEventTrace(NSString *stage) {
    static dispatch_queue_t eventQueue = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        eventQueue = dispatch_queue_create("lat.awa.zchat.event-trace", DISPATCH_QUEUE_SERIAL);
    });
    NSString *captured = [stage copy] ?: @"";
    dispatch_async(eventQueue, ^{
        @autoreleasepool {
            ZCBootTraceOpenIfNeeded();
            NSData *data = [[NSString stringWithFormat:@"[ZChatEvent] %@\n", captured]
                            dataUsingEncoding:NSUTF8StringEncoding];
            ZCBootTraceWriteRaw((const char *)data.bytes, data.length);
        }
    });
}

void ZCBootTrace(NSString *stage) {
    @autoreleasepool {
        ZCBootTraceOpenIfNeeded();
        NSString *line = [NSString stringWithFormat:@"[ZChatBoot] %@\n", stage ?: @""];
        NSData *data = [line dataUsingEncoding:NSUTF8StringEncoding];
        ZCBootTraceWriteRaw((const char *)data.bytes, data.length);
        if (gZCBootTraceFD >= 0) {
            fsync(gZCBootTraceFD);
        }
        NSLog(@"[ZChatBoot] %@", stage ?: @"");
    }
}
