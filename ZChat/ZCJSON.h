#import <Foundation/Foundation.h>

// Small JSON adapter for systems predating NSJSONSerialization (iOS 5).
// Accepts and produces the same Foundation object graph used by ZChat.
id ZCJSONParseData(NSData *data);
NSData *ZCJSONSerializeObject(id object);
BOOL ZCJSONIsValidObject(id object);
