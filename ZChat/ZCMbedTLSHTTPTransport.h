#import <Foundation/Foundation.h>

// Blocking HTTPS transport implemented on raw sockets + mbedTLS.
// Used on systems where SecureTransport is too old (iOS 5/6) and as a
// fallback when the system TLS stack fails an SSL handshake.
// API mirrors ZCHTTPClient's request pipeline: it consumes a fully-built
// NSURLRequest (headers + body included) and returns NSHTTPURLResponse.

typedef void (^ZCMbedTLSCompletion)(NSData *data, NSHTTPURLResponse *response, NSError *error);

@interface ZCMbedTLSHTTPTransport : NSObject

+ (instancetype)sharedTransport;

// Whether the embedded CA bundle is available and the transport can run.
+ (BOOL)isAvailable;

// Executes the request on a background queue (blocking I/O internally),
// completion is invoked on the main queue. Follows up to 5 redirects,
// reads/writes NSHTTPCookieStorage like NSURLConnection does.
- (void)performRequest:(NSURLRequest *)request completion:(ZCMbedTLSCompletion)completion;

@end
