#import <Foundation/Foundation.h>

@class ZCWebSocket;

@protocol ZCWebSocketDelegate <NSObject>
@optional
- (void)webSocketDidOpen:(ZCWebSocket *)webSocket;
- (void)webSocket:(ZCWebSocket *)webSocket didReceiveText:(NSString *)text;
- (void)webSocket:(ZCWebSocket *)webSocket didFailWithError:(NSError *)error;
- (void)webSocket:(ZCWebSocket *)webSocket didCloseWithCode:(NSInteger)code reason:(NSString *)reason;
@end

@interface ZCWebSocket : NSObject

@property (nonatomic, assign) id<ZCWebSocketDelegate> delegate;
@property (nonatomic, strong, readonly) NSURL *URL;
@property (nonatomic, assign, readonly) BOOL isOpen;

- (instancetype)initWithURL:(NSURL *)URL;
- (void)connect;
- (void)close;
- (BOOL)sendText:(NSString *)text;

@end
