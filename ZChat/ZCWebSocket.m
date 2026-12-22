#import "ZCWebSocket.h"
#import "ZCUtil.h"
#import "ZCSecurity.h"
#import "ZCBootTrace.h"
#import <CFNetwork/CFNetwork.h>
#import <Security/Security.h>
#import <CoreFoundation/CoreFoundation.h>

static NSString * const ZCWebSocketGUID = @"258EAFA5-E914-47DA-95CA-C5AB0DC85B11";
static const NSUInteger ZCWebSocketMaxFrameSize = 4 * 1024 * 1024;

@interface ZCWebSocket () <NSStreamDelegate>
@property (nonatomic, strong, readwrite) NSURL *URL;
@property (nonatomic, assign, readwrite) BOOL isOpen;
@property (nonatomic, strong) NSInputStream *inputStream;
@property (nonatomic, strong) NSOutputStream *outputStream;
@property (nonatomic, strong) NSMutableData *rxBuffer;
@property (nonatomic, strong) NSMutableData *txBuffer;
@property (nonatomic, strong) NSMutableData *fragmentData;
@property (nonatomic, assign) BOOL readStreamOpen;
@property (nonatomic, assign) BOOL writeStreamOpen;
@property (nonatomic, assign) BOOL transportReady;
@property (nonatomic, assign) BOOL handshakeComplete;
@property (nonatomic, assign) BOOL finished;
@property (nonatomic, assign) BOOL closingByUser;
@property (nonatomic, assign) BOOL trustDeferred;
@property (nonatomic, assign) uint8_t fragmentOpcode;
@property (nonatomic, copy) NSString *host;
@property (nonatomic, assign) NSUInteger port;
@property (nonatomic, assign) BOOL secure;
@property (nonatomic, copy) NSString *hostHeader;
@property (nonatomic, copy) NSString *pathAndQuery;
@property (nonatomic, copy) NSString *handshakeKey;
@property (nonatomic, copy) NSString *expectedAccept;
@property (nonatomic, strong) NSTimer *connectTimer;
@end

@implementation ZCWebSocket

- (instancetype)initWithURL:(NSURL *)URL {
    self = [super init];
    if (self) {
        _URL = URL;
        _rxBuffer = [NSMutableData data];
        _txBuffer = [NSMutableData data];
    }
    return self;
}

- (void)dealloc {
    [self.connectTimer invalidate];
    self.connectTimer = nil;
    if (self.inputStream) {
        self.inputStream.delegate = nil;
        [self.inputStream removeFromRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
        [self.inputStream close];
    }
    if (self.outputStream) {
        self.outputStream.delegate = nil;
        [self.outputStream removeFromRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
        [self.outputStream close];
    }
}

- (void)parseURL {
    NSURL *url = self.URL;
    self.secure = [[url.scheme lowercaseString] isEqualToString:@"wss"];
    self.host = url.host ?: @"";
    NSNumber *portNumber = url.port;
    self.port = portNumber ? [portNumber unsignedIntegerValue] : (self.secure ? 443 : 80);
    NSUInteger defaultPort = self.secure ? 443 : 80;
    self.hostHeader = self.port == defaultPort ? self.host : [NSString stringWithFormat:@"%@:%lu", self.host, (unsigned long)self.port];

    NSString *absolute = url.absoluteString ?: @"";
    NSRange schemeRange = [absolute rangeOfString:@"://"];
    NSString *rest = schemeRange.location != NSNotFound ? [absolute substringFromIndex:NSMaxRange(schemeRange)] : absolute;
    NSRange slashRange = [rest rangeOfString:@"/"];
    self.pathAndQuery = slashRange.location != NSNotFound ? [rest substringFromIndex:slashRange.location] : @"/";
}

- (void)connect {
    if (self.finished) {
        return;
    }
    if (self.inputStream || self.outputStream) {
        return;
    }
    if (self.URL == nil) {
        [self failWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadURL userInfo:@{NSLocalizedDescriptionKey: @"无效的 WebSocket 地址"}]];
        return;
    }
    [self parseURL];
    ZCEventTrace([NSString stringWithFormat:@"ws_connect host=%@ port=%lu secure=%d", self.host ?: @"", (unsigned long)self.port, self.secure ? 1 : 0]);
    if (self.host.length == 0) {
        [self failWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadURL userInfo:@{NSLocalizedDescriptionKey: @"无效的服务器地址"}]];
        return;
    }
    self.handshakeKey = ZCBase64Encode(ZCRandomBytes(16));
    NSString *acceptSource = [self.handshakeKey stringByAppendingString:ZCWebSocketGUID];
    self.expectedAccept = ZCBase64Encode(ZCSHA1([acceptSource dataUsingEncoding:NSUTF8StringEncoding]));

    CFReadStreamRef readStream = NULL;
    CFWriteStreamRef writeStream = NULL;
    CFStreamCreatePairWithSocketToHost(NULL, (__bridge CFStringRef)self.host, (UInt32)self.port, &readStream, &writeStream);
    if (readStream == NULL || writeStream == NULL) {
        if (readStream) CFRelease(readStream);
        if (writeStream) CFRelease(writeStream);
        [self failWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorCannotConnectToHost userInfo:@{NSLocalizedDescriptionKey: @"无法创建网络连接"}]];
        return;
    }
    if (self.secure) {
        NSDictionary *settings = @{
            (__bridge id)kCFStreamSSLLevel: (__bridge id)kCFStreamSocketSecurityLevelNegotiatedSSL,
            (__bridge id)kCFStreamSSLPeerName: self.host,
            (__bridge id)kCFStreamSSLValidatesCertificateChain: @NO
        };
        CFReadStreamSetProperty(readStream, kCFStreamPropertySSLSettings, (__bridge CFDictionaryRef)settings);
        CFWriteStreamSetProperty(writeStream, kCFStreamPropertySSLSettings, (__bridge CFDictionaryRef)settings);
    }
    self.inputStream = (__bridge_transfer NSInputStream *)readStream;
    self.outputStream = (__bridge_transfer NSOutputStream *)writeStream;
    self.inputStream.delegate = self;
    self.outputStream.delegate = self;
    [self.inputStream scheduleInRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    [self.outputStream scheduleInRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
    [self.inputStream open];
    [self.outputStream open];

    [self.connectTimer invalidate];
    self.connectTimer = [NSTimer scheduledTimerWithTimeInterval:20.0 target:self selector:@selector(handleConnectTimeout) userInfo:nil repeats:NO];
}

- (void)handleConnectTimeout {
    self.connectTimer = nil;
    if (self.handshakeComplete || self.finished) {
        return;
    }
    [self failWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorTimedOut userInfo:@{NSLocalizedDescriptionKey: @"连接服务器超时"}]];
}

- (void)verifyPeerTrust {
    if (!self.secure) {
        return;
    }
    CFTypeRef trustRef = CFReadStreamCopyProperty((__bridge CFReadStreamRef)self.inputStream, kCFStreamPropertySSLPeerTrust);
    BOOL ok = NO;
    BOOL hadMaterial = NO;
    if (trustRef != NULL) {
        hadMaterial = YES;
        ok = ZCEvaluateServerTrust((SecTrustRef)trustRef, self.host);
        CFRelease(trustRef);
    }
    if (!ok) {
        CFArrayRef certificates = CFReadStreamCopyProperty((__bridge CFReadStreamRef)self.inputStream, kCFStreamPropertySSLPeerCertificates);
        if (certificates != NULL) {
            hadMaterial = YES;
            SecPolicyRef policy = SecPolicyCreateSSL(true, (__bridge CFStringRef)self.host);
            SecTrustRef fallbackTrust = NULL;
            if (policy != NULL && SecTrustCreateWithCertificates(certificates, policy, &fallbackTrust) == errSecSuccess && fallbackTrust != NULL) {
                ok = ZCEvaluateServerTrust(fallbackTrust, self.host);
                CFRelease(fallbackTrust);
            }
            if (policy != NULL) {
                CFRelease(policy);
            }
            CFRelease(certificates);
        }
    }
    if (!hadMaterial) {
        // OpenCompleted can fire before the SSL trust object is populated on
        // older iOS. Defer the check until the server sends handshake bytes.
        self.trustDeferred = YES;
        ZCEventTrace(@"ws_trust_deferred");
        return;
    }
    ZCEventTrace(ok ? @"ws_trust_ok" : @"ws_trust_fail");
    if (!ok) {
        [self failWithError:[NSError errorWithDomain:NSURLErrorDomain
                                                code:NSURLErrorServerCertificateUntrusted
                                            userInfo:@{NSLocalizedDescriptionKey: @"服务器证书校验失败"}]];
        return;
    }
}

- (void)handleTransportIfStreamsReady {
    if (self.transportReady || self.finished) {
        return;
    }
    if (self.inputStream.streamStatus == NSStreamStatusOpen &&
        self.outputStream.streamStatus == NSStreamStatusOpen) {
        [self handleTransportReady];
    }
}

- (void)handleTransportReady {
    if (self.transportReady || self.finished) {
        return;
    }
    self.transportReady = YES;
    ZCEventTrace(@"ws_transport_ready");
    [self verifyPeerTrust];
    if (self.finished) {
        return;
    }
    NSString *request = [NSString stringWithFormat:
        @"GET %@ HTTP/1.1\r\nHost: %@\r\nUpgrade: websocket\r\nConnection: Upgrade\r\nSec-WebSocket-Key: %@\r\nSec-WebSocket-Version: 13\r\n\r\n",
        self.pathAndQuery, self.hostHeader, self.handshakeKey];
    [self.txBuffer appendData:[request dataUsingEncoding:NSUTF8StringEncoding]];
    [self flushWrite];
}

- (void)flushWrite {
    if (self.finished || self.outputStream == nil) {
        return;
    }
    while (self.txBuffer.length > 0 && self.outputStream.streamStatus == NSStreamStatusOpen && [self.outputStream hasSpaceAvailable]) {
        NSInteger written = [self.outputStream write:self.txBuffer.bytes maxLength:self.txBuffer.length];
        if (written > 0) {
            [self.txBuffer replaceBytesInRange:NSMakeRange(0, (NSUInteger)written) withBytes:NULL length:0];
        } else if (written < 0) {
            [self failWithError:self.outputStream.streamError ?: [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNetworkConnectionLost userInfo:@{NSLocalizedDescriptionKey: @"发送数据失败"}]];
            return;
        } else {
            break;
        }
    }
}

- (void)appendMaskedFrameWithOpcode:(uint8_t)opcode payload:(NSData *)payload {
    NSMutableData *frame = [NSMutableData dataWithCapacity:payload.length + 14];
    uint8_t b0 = (uint8_t)(0x80 | (opcode & 0x0F));
    [frame appendBytes:&b0 length:1];
    NSUInteger length = payload.length;
    if (length <= 125) {
        uint8_t b1 = (uint8_t)(0x80 | length);
        [frame appendBytes:&b1 length:1];
    } else if (length <= 65535) {
        uint8_t b1 = 0x80 | 126;
        uint8_t ext[2] = {(uint8_t)((length >> 8) & 0xFF), (uint8_t)(length & 0xFF)};
        [frame appendBytes:&b1 length:1];
        [frame appendBytes:ext length:2];
    } else {
        uint8_t b1 = 0x80 | 127;
        uint8_t ext[8];
        uint64_t len64 = (uint64_t)length;
        for (int i = 0; i < 8; i++) {
            ext[i] = (uint8_t)((len64 >> (56 - 8 * i)) & 0xFF);
        }
        [frame appendBytes:&b1 length:1];
        [frame appendBytes:ext length:8];
    }
    NSData *maskData = ZCRandomBytes(4);
    const uint8_t *mask = (const uint8_t *)maskData.bytes;
    [frame appendData:maskData];
    const uint8_t *src = (const uint8_t *)payload.bytes;
    NSMutableData *masked = [NSMutableData dataWithLength:length];
    uint8_t *dst = (uint8_t *)masked.mutableBytes;
    for (NSUInteger i = 0; i < length; i++) {
        dst[i] = src[i] ^ mask[i % 4];
    }
    [frame appendData:masked];
    [self.txBuffer appendData:frame];
}

- (BOOL)sendText:(NSString *)text {
    if (!self.isOpen || self.finished || text == nil) {
        return NO;
    }
    NSData *data = [text dataUsingEncoding:NSUTF8StringEncoding];
    if (!data) {
        return NO;
    }
    [self appendMaskedFrameWithOpcode:0x1 payload:data];
    [self flushWrite];
    return YES;
}

- (void)sendPongWithPayload:(NSData *)payload {
    if (self.finished) {
        return;
    }
    [self appendMaskedFrameWithOpcode:0xA payload:payload ?: [NSData data]];
    [self flushWrite];
}

- (void)sendCloseFrame {
    uint8_t payload[2] = {0x03, 0xE8};
    [self appendMaskedFrameWithOpcode:0x8 payload:[NSData dataWithBytes:payload length:2]];
    [self flushWrite];
}

- (void)close {
    ZCWebSocket *keepAlive = self;
    (void)keepAlive;
    if (self.finished) {
        return;
    }
    self.closingByUser = YES;
    if (self.isOpen) {
        [self sendCloseFrame];
    }
    [self finishWithCloseCode:1000 reason:nil];
}

- (void)cleanupStreams {
    [self.connectTimer invalidate];
    self.connectTimer = nil;
    if (self.inputStream) {
        self.inputStream.delegate = nil;
        [self.inputStream removeFromRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
        [self.inputStream close];
        self.inputStream = nil;
    }
    if (self.outputStream) {
        self.outputStream.delegate = nil;
        [self.outputStream removeFromRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
        [self.outputStream close];
        self.outputStream = nil;
    }
    self.readStreamOpen = NO;
    self.writeStreamOpen = NO;
    self.transportReady = NO;
}

- (void)finishWithCloseCode:(NSInteger)code reason:(NSString *)reason {
    ZCWebSocket *keepAlive = self;
    (void)keepAlive;
    if (self.finished) {
        return;
    }
    self.finished = YES;
    self.isOpen = NO;
    [self cleanupStreams];
    id<ZCWebSocketDelegate> delegate = self.delegate;
    if ([delegate respondsToSelector:@selector(webSocket:didCloseWithCode:reason:)]) {
        [delegate webSocket:self didCloseWithCode:code reason:reason];
    }
}

- (void)failWithError:(NSError *)error {
    ZCWebSocket *keepAlive = self;
    (void)keepAlive;
    if (self.finished) {
        return;
    }
    ZCEventTrace([NSString stringWithFormat:@"ws_fail %@", error.localizedDescription ?: @"?"]);
    self.finished = YES;
    self.isOpen = NO;
    [self cleanupStreams];
    if (self.closingByUser) {
        return;
    }
    id<ZCWebSocketDelegate> delegate = self.delegate;
    if ([delegate respondsToSelector:@selector(webSocket:didFailWithError:)]) {
        [delegate webSocket:self didFailWithError:error];
    }
}

- (void)stream:(NSStream *)aStream handleEvent:(NSStreamEvent)eventCode {
    // The delegate may release this socket from inside the callback below.
    // Keep `self` alive for the entire callback stack.
    ZCWebSocket *keepAlive = self;
    (void)keepAlive;
    if (self.finished && eventCode != NSStreamEventErrorOccurred) {
        return;
    }
    if (eventCode == NSStreamEventOpenCompleted) {
        if (aStream == self.inputStream) {
            self.readStreamOpen = YES;
        } else if (aStream == self.outputStream) {
            self.writeStreamOpen = YES;
        }
        if (self.readStreamOpen && self.writeStreamOpen) {
            [self handleTransportReady];
        } else {
            [self handleTransportIfStreamsReady];
        }
    } else if (eventCode == NSStreamEventHasSpaceAvailable) {
        if (aStream == self.outputStream) {
            if (!self.transportReady) {
                [self handleTransportIfStreamsReady];
            }
            [self flushWrite];
        }
    } else if (eventCode == NSStreamEventHasBytesAvailable) {
        if (aStream == self.inputStream) {
            [self handleBytesAvailable];
        }
    } else if (eventCode == NSStreamEventErrorOccurred) {
        NSError *streamError = aStream.streamError;
        if (!streamError) {
            streamError = [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNetworkConnectionLost userInfo:@{NSLocalizedDescriptionKey: @"网络连接错误"}];
        }
        [self failWithError:streamError];
    } else if (eventCode == NSStreamEventEndEncountered) {
        [self finishWithCloseCode:1006 reason:@"连接已断开"];
    }
}

- (void)handleBytesAvailable {
    if (self.trustDeferred) {
        self.trustDeferred = NO;
        [self verifyPeerTrust];
        if (self.finished) {
            return;
        }
        if (self.trustDeferred) {
            ZCEventTrace(@"ws_trust_unavailable");
            [self failWithError:[NSError errorWithDomain:NSURLErrorDomain
                                                    code:NSURLErrorServerCertificateUntrusted
                                                userInfo:@{NSLocalizedDescriptionKey: @"无法校验服务器证书"}]];
            return;
        }
    }
    uint8_t buffer[4096];
    while ([self.inputStream hasBytesAvailable]) {
        NSInteger bytesRead = [self.inputStream read:buffer maxLength:sizeof(buffer)];
        if (bytesRead > 0) {
            [self.rxBuffer appendBytes:buffer length:(NSUInteger)bytesRead];
        } else if (bytesRead < 0) {
            [self failWithError:self.inputStream.streamError ?: [NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorNetworkConnectionLost userInfo:@{NSLocalizedDescriptionKey: @"读取数据失败"}]];
            return;
        } else {
            break;
        }
    }
    [self processReceiveBuffer];
}

- (void)processReceiveBuffer {
    if (!self.handshakeComplete) {
        [self processHandshake];
        if (!self.handshakeComplete || self.finished) {
            return;
        }
    }
    [self processFrames];
}

- (void)processHandshake {
    NSData *marker = [@"\r\n\r\n" dataUsingEncoding:NSASCIIStringEncoding];
    NSRange headerRange = [self.rxBuffer rangeOfData:marker options:0 range:NSMakeRange(0, self.rxBuffer.length)];
    if (headerRange.location == NSNotFound) {
        if (self.rxBuffer.length > 32768) {
            [self failWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadServerResponse userInfo:@{NSLocalizedDescriptionKey: @"服务器响应异常"}]];
        }
        return;
    }
    NSData *headerData = [self.rxBuffer subdataWithRange:NSMakeRange(0, headerRange.location)];
    NSString *headerString = [[NSString alloc] initWithData:headerData encoding:NSUTF8StringEncoding];
    NSArray *lines = [headerString componentsSeparatedByString:@"\r\n"];
    if (lines.count == 0 || [lines[0] rangeOfString:@" 101"].location == NSNotFound) {
        [self failWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadServerResponse userInfo:@{NSLocalizedDescriptionKey: @"WebSocket 握手失败"}]];
        return;
    }
    NSString *accept = nil;
    for (NSUInteger i = 1; i < lines.count; i++) {
        NSString *line = lines[i];
        NSRange colon = [line rangeOfString:@":"];
        if (colon.location == NSNotFound) {
            continue;
        }
        NSString *name = [[[line substringToIndex:colon.location] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] lowercaseString];
        if ([name isEqualToString:@"sec-websocket-accept"]) {
            accept = [[line substringFromIndex:NSMaxRange(colon)] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            break;
        }
    }
    if (![accept isEqualToString:self.expectedAccept]) {
        [self failWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadServerResponse userInfo:@{NSLocalizedDescriptionKey: @"WebSocket 握手校验失败"}]];
        return;
    }
    [self.rxBuffer replaceBytesInRange:NSMakeRange(0, NSMaxRange(headerRange)) withBytes:NULL length:0];
    self.handshakeComplete = YES;
    [self.connectTimer invalidate];
    self.connectTimer = nil;
    self.isOpen = YES;
    ZCEventTrace(@"ws_handshake_ok");
    id<ZCWebSocketDelegate> delegate = self.delegate;
    if ([delegate respondsToSelector:@selector(webSocketDidOpen:)]) {
        [delegate webSocketDidOpen:self];
    }
}

- (void)processFrames {
    while (self.handshakeComplete && !self.finished) {
        if (self.rxBuffer.length < 2) {
            return;
        }
        const uint8_t *bytes = (const uint8_t *)self.rxBuffer.bytes;
        uint8_t b0 = bytes[0];
        uint8_t b1 = bytes[1];
        BOOL fin = (b0 & 0x80) != 0;
        uint8_t opcode = b0 & 0x0F;
        BOOL masked = (b1 & 0x80) != 0;
        uint64_t payloadLength = (uint64_t)(b1 & 0x7F);
        NSUInteger offset = 2;
        if (payloadLength == 126) {
            if (self.rxBuffer.length < 4) {
                return;
            }
            bytes = (const uint8_t *)self.rxBuffer.bytes;
            payloadLength = ((uint64_t)bytes[2] << 8) | (uint64_t)bytes[3];
            offset = 4;
        } else if (payloadLength == 127) {
            if (self.rxBuffer.length < 10) {
                return;
            }
            bytes = (const uint8_t *)self.rxBuffer.bytes;
            payloadLength = 0;
            for (int i = 0; i < 8; i++) {
                payloadLength = (payloadLength << 8) | (uint64_t)bytes[2 + i];
            }
            offset = 10;
        }
        if (payloadLength > ZCWebSocketMaxFrameSize) {
            [self failWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadServerResponse userInfo:@{NSLocalizedDescriptionKey: @"收到的消息过大"}]];
            return;
        }
        uint8_t maskKey[4] = {0, 0, 0, 0};
        if (masked) {
            if (self.rxBuffer.length < offset + 4) {
                return;
            }
            bytes = (const uint8_t *)self.rxBuffer.bytes;
            memcpy(maskKey, bytes + offset, 4);
            offset += 4;
        }
        NSUInteger totalLength = offset + (NSUInteger)payloadLength;
        if (self.rxBuffer.length < totalLength) {
            return;
        }
        bytes = (const uint8_t *)self.rxBuffer.bytes;
        NSMutableData *payload = [NSMutableData dataWithBytes:(bytes + offset) length:(NSUInteger)payloadLength];
        if (masked) {
            uint8_t *p = (uint8_t *)payload.mutableBytes;
            for (NSUInteger i = 0; i < payload.length; i++) {
                p[i] ^= maskKey[i % 4];
            }
        }
        [self.rxBuffer replaceBytesInRange:NSMakeRange(0, totalLength) withBytes:NULL length:0];
        [self handleFrameWithFin:fin opcode:opcode payload:payload];
    }
}

- (void)handleFrameWithFin:(BOOL)fin opcode:(uint8_t)opcode payload:(NSMutableData *)payload {
    if (self.finished) {
        return;
    }
    if (opcode >= 0x8) {
        if (opcode == 0x8) {
            NSInteger code = 1000;
            NSString *reason = @"";
            if (payload.length >= 2) {
                const uint8_t *p = (const uint8_t *)payload.bytes;
                code = ((NSInteger)p[0] << 8) | (NSInteger)p[1];
            }
            if (payload.length > 2) {
                reason = [[NSString alloc] initWithData:[payload subdataWithRange:NSMakeRange(2, payload.length - 2)] encoding:NSUTF8StringEncoding] ?: @"";
            }
            [self sendCloseFrame];
            [self finishWithCloseCode:code reason:reason];
        } else if (opcode == 0x9) {
            [self sendPongWithPayload:payload];
        } else if (opcode == 0xA) {
            // pong frame, ignored
        }
        return;
    }

    if (opcode == 0x0) {
        if (self.fragmentOpcode == 0) {
            [self failWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadServerResponse userInfo:@{NSLocalizedDescriptionKey: @"WebSocket 分片数据异常"}]];
            return;
        }
        [self.fragmentData appendData:payload];
        if (!fin) {
            return;
        }
        uint8_t finishedOpcode = self.fragmentOpcode;
        NSMutableData *finishedData = self.fragmentData;
        self.fragmentOpcode = 0;
        self.fragmentData = nil;
        [self deliverMessageWithOpcode:finishedOpcode data:finishedData];
        return;
    }

    if (opcode == 0x1 || opcode == 0x2) {
        if (self.fragmentOpcode != 0) {
            [self failWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadServerResponse userInfo:@{NSLocalizedDescriptionKey: @"WebSocket 数据框顺序异常"}]];
            return;
        }
        if (!fin) {
            if (self.fragmentData.length + payload.length > ZCWebSocketMaxFrameSize) {
                [self failWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadServerResponse userInfo:@{NSLocalizedDescriptionKey: @"收到的分片消息过大"}]];
                return;
            }
            self.fragmentOpcode = opcode;
            self.fragmentData = [NSMutableData dataWithData:payload];
            return;
        }
        [self deliverMessageWithOpcode:opcode data:payload];
        return;
    }
    [self failWithError:[NSError errorWithDomain:NSURLErrorDomain code:NSURLErrorBadServerResponse userInfo:@{NSLocalizedDescriptionKey: @"WebSocket 收到未知数据帧"}]];
}

- (void)deliverMessageWithOpcode:(uint8_t)opcode data:(NSData *)data {
    if (self.finished || opcode != 0x1) {
        return;
    }
    NSString *text = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    if (!text) {
        return;
    }
    id<ZCWebSocketDelegate> delegate = self.delegate;
    if ([delegate respondsToSelector:@selector(webSocket:didReceiveText:)]) {
        [delegate webSocket:self didReceiveText:text];
    }
}

@end
