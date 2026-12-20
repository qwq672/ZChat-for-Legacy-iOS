#import <Foundation/Foundation.h>

// Lightweight diagnostics for old iOS launches. The trace is appended to
// Documents/zchat_boot.log inside the app container and also goes to NSLog.
void ZCBootTraceSetup(void);
void ZCBootTrace(NSString *stage);
// Routine network/UI events: serial asynchronous write, no fsync on caller.
void ZCEventTrace(NSString *stage);
