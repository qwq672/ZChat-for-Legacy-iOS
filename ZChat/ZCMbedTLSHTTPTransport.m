#import "ZCMbedTLSHTTPTransport.h"
#import "ZCTransportLog.h"
#import <UIKit/UIKit.h>

#include <errno.h>
#include <fcntl.h>
#include <netdb.h>
#include <string.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <sys/time.h>
#include <unistd.h>

#include "mbedtls/ssl.h"
#include "mbedtls/entropy.h"
#include "mbedtls/ctr_drbg.h"
#include "mbedtls/x509_crt.h"
#include "mbedtls/error.h"

// MBEDTLS_NET_C is disabled (we use our own sockets); reuse the same
// numeric error codes so mbedtls_strerror stays meaningful.
#define ZC_MBEDTLS_ERR_NET_RECV_FAILED  (-0x004C)
#define ZC_MBEDTLS_ERR_NET_SEND_FAILED  (-0x004E)
#define ZC_MBEDTLS_ERR_NET_CONN_RESET   (-0x0050)

static const NSTimeInterval ZCMbedTLSConnectTimeout = 20.0;
static const NSTimeInterval ZCMbedTLSIOTimeout = 45.0;
static const NSInteger ZCMbedTLSMaxRedirects = 5;
static const NSUInteger ZCMbedTLSMaxResponseBytes = 64U * 1024U * 1024U;

// MBEDTLS_PLATFORM_MS_TIME_ALT: iOS < 10 has no clock_gettime, provide
// a gettimeofday-based monotonic-enough millisecond clock for mbedTLS.
#include "mbedtls/platform_time.h"
mbedtls_ms_time_t mbedtls_ms_time(void) {
    struct timeval tv;
    gettimeofday(&tv, NULL);
    return (mbedtls_ms_time_t)tv.tv_sec * 1000 + tv.tv_usec / 1000;
}

#pragma mark - iOS 4 HTTP response compatibility

// NSHTTPURLResponse's statusCode/headerFields initializer is iOS 5.0+.
// On iOS 4 construct a compatible response via the older NSURLResponse
// initializer and override the HTTP accessors.
@interface ZCMbedTLSCompatHTTPURLResponse : NSHTTPURLResponse
@property (nonatomic, assign) NSInteger zcStatusCode;
@property (nonatomic, strong) NSDictionary *zcHeaderFields;
- (instancetype)initWithURL:(NSURL *)url
                 statusCode:(NSInteger)statusCode
               headerFields:(NSDictionary *)headerFields;
@end

@implementation ZCMbedTLSCompatHTTPURLResponse

- (instancetype)initWithURL:(NSURL *)url
                 statusCode:(NSInteger)statusCode
               headerFields:(NSDictionary *)headerFields {
    self = [super initWithURL:url MIMEType:nil expectedContentLength:-1 textEncodingName:nil];
    if (self) {
        _zcStatusCode = statusCode;
        _zcHeaderFields = [headerFields copy];
    }
    return self;
}

- (NSInteger)statusCode {
    return self.zcStatusCode;
}

- (NSDictionary *)allHeaderFields {
    return self.zcHeaderFields;
}

@end

static NSHTTPURLResponse *ZCMakeHTTPURLResponse(NSURL *url, NSInteger statusCode, NSDictionary *headers) {
    SEL modernSelector = @selector(initWithURL:statusCode:HTTPVersion:headerFields:);
    if ([[NSHTTPURLResponse class] instancesRespondToSelector:modernSelector]) {
        return [[NSHTTPURLResponse alloc] initWithURL:url
                                            statusCode:statusCode
                                           HTTPVersion:@"HTTP/1.1"
                                          headerFields:headers];
    }
    return [[ZCMbedTLSCompatHTTPURLResponse alloc] initWithURL:url
                                                      statusCode:statusCode
                                                    headerFields:headers];
}

#pragma mark - Error helpers

static NSString *const ZCMbedTLSErrorDomain = @"ZCMbedTLSErrorDomain";

typedef NS_ENUM(NSInteger, ZCMbedTLSErrorCode) {
    ZCMbedTLSErrorCodeUnavailable = -1,
    ZCMbedTLSErrorCodeDNS = -2,
    ZCMbedTLSErrorCodeConnect = -3,
    ZCMbedTLSErrorCodeTimeout = -4,
    ZCMbedTLSErrorCodeHandshake = -5,
    ZCMbedTLSErrorCodeCertificate = -6,
    ZCMbedTLSErrorCodeIO = -7,
    ZCMbedTLSErrorCodeProtocol = -8,
    ZCMbedTLSErrorCodeTooLarge = -9,
    ZCMbedTLSErrorCodeInvalidURL = -10
};

static NSError *ZCMbedTLSError(ZCMbedTLSErrorCode code, NSString *message) {
    return [NSError errorWithDomain:ZCMbedTLSErrorDomain
                               code:code
                           userInfo:@{NSLocalizedDescriptionKey: message ?: @"网络请求失败"}];
}

static NSString *ZCEscapeDebugBytes(NSData *data, NSUInteger limit) {
    const unsigned char *bytes = data.bytes;
    NSUInteger n = MIN(data.length, limit);
    NSMutableString *out = [NSMutableString stringWithCapacity:n * 2];
    for (NSUInteger i = 0; i < n; i++) {
        unsigned char c = bytes[i];
        if (c >= 32 && c < 127 && c != '\\') {
            [out appendFormat:@"%c", c];
        } else if (c == '\r') {
            [out appendString:@"\\r"];
        } else if (c == '\n') {
            [out appendString:@"\\n"];
        } else {
            [out appendFormat:@"\\x%02X", c];
        }
    }
    return out;
}

static NSError *ZCMbedTLSErrorFromCode(ZCMbedTLSErrorCode code, int mbedCode, NSString *prefix) {
    char buffer[96];
    if (mbedCode != 0) {
        mbedtls_strerror(mbedCode, buffer, sizeof(buffer));
        NSString *detail = [NSString stringWithFormat:@"%s (%d)", buffer, mbedCode];
        return ZCMbedTLSError(code, [NSString stringWithFormat:@"%@：%@", prefix, detail]);
    }
    return ZCMbedTLSError(code, prefix);
}

#pragma mark - TLS session context

// A live TLS connection that can be returned to the keep-alive pool.
@interface ZCMbedTLSConnection : NSObject {
@public
    int fd;
    mbedtls_ssl_context ssl;
    mbedtls_ssl_config conf;
    mbedtls_entropy_context entropy;
    mbedtls_ctr_drbg_context ctrDrbg;
    BOOL tlsReady;
}
@property (nonatomic, strong) NSDate *lastUsed;
@end

@implementation ZCMbedTLSConnection

- (void)initialize {
    fd = -1;
    tlsReady = NO;
    mbedtls_ssl_init(&ssl);
    mbedtls_ssl_config_init(&conf);
    mbedtls_entropy_init(&entropy);
    mbedtls_ctr_drbg_init(&ctrDrbg);
}

- (void)teardown {
    tlsReady = NO;
    if (fd >= 0) {
        close(fd);
        fd = -1;
    }
    mbedtls_ssl_free(&ssl);
    mbedtls_ssl_config_free(&conf);
    mbedtls_entropy_free(&entropy);
    mbedtls_ctr_drbg_free(&ctrDrbg);
}

- (void)dealloc {
    [self teardown];
}

@end

// The CA bundle is parsed ONCE and shared by all sessions. Parsing ~140
// root certificates costs several seconds of CPU on legacy ARM chips —
// doing it per request made concurrent image loading unusable.
// Verification only reads the chain, so concurrent use is safe.
static mbedtls_x509_crt *ZCSharedCAChain(void) {
    static mbedtls_x509_crt *sharedChain = NULL;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        NSString *caPath = [[NSBundle mainBundle] pathForResource:@"cacert" ofType:@"pem"];
        if (caPath.length == 0) {
            return;
        }
        mbedtls_x509_crt *chain = calloc(1, sizeof(mbedtls_x509_crt));
        if (!chain) {
            return;
        }
        mbedtls_x509_crt_init(chain);
        if (mbedtls_x509_crt_parse_file(chain, [caPath UTF8String]) < 0) {
            mbedtls_x509_crt_free(chain);
            free(chain);
            return;
        }
        sharedChain = chain;
    });
    return sharedChain;
}

static int ZCMbedBIORecv(void *ctx, unsigned char *buf, size_t len) {
    int fd = *(int *)ctx;
    ssize_t ret = recv(fd, buf, len, 0);
    if (ret < 0) {
        if (errno == EAGAIN || errno == EWOULDBLOCK) {
            return MBEDTLS_ERR_SSL_TIMEOUT;
        }
        return ZC_MBEDTLS_ERR_NET_RECV_FAILED;
    }
    if (ret == 0) {
        return ZC_MBEDTLS_ERR_NET_CONN_RESET;
    }
    return (int)ret;
}

static int ZCMbedBIOSend(void *ctx, const unsigned char *buf, size_t len) {
    int fd = *(int *)ctx;
    ssize_t ret = send(fd, buf, len, 0);
    if (ret < 0) {
        if (errno == EAGAIN || errno == EWOULDBLOCK) {
            return MBEDTLS_ERR_SSL_TIMEOUT;
        }
        if (errno == EPIPE) {
            return ZC_MBEDTLS_ERR_NET_CONN_RESET;
        }
        return ZC_MBEDTLS_ERR_NET_SEND_FAILED;
    }
    return (int)ret;
}

static void ZCMbedTLSSessionInit(ZCMbedTLSConnection *session) {
    [session initialize];
}

static void ZCMbedTLSSessionFree(ZCMbedTLSConnection *session) {
    [session teardown];
}

static int ZCMbedConnectSocket(NSString *host, NSUInteger port, NSError **error) {
    struct addrinfo hints;
    struct addrinfo *result = NULL;
    memset(&hints, 0, sizeof(hints));
    hints.ai_family = AF_UNSPEC;
    hints.ai_socktype = SOCK_STREAM;

    NSString *portString = [NSString stringWithFormat:@"%lu", (unsigned long)port];
    int gai = getaddrinfo([host UTF8String], [portString UTF8String], &hints, &result);
    if (gai != 0 || result == NULL) {
        if (error) {
            *error = ZCMbedTLSError(ZCMbedTLSErrorCodeDNS, @"无法解析服务器地址");
        }
        return -1;
    }

    int fd = -1;
    for (struct addrinfo *rp = result; rp != NULL; rp = rp->ai_next) {
        fd = socket(rp->ai_family, rp->ai_socktype, rp->ai_protocol);
        if (fd < 0) {
            continue;
        }

        int one = 1;
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, sizeof(one));

        // Non-blocking connect with timeout, then back to blocking.
        int flags = fcntl(fd, F_GETFL, 0);
        fcntl(fd, F_SETFL, flags | O_NONBLOCK);
        int rc = connect(fd, rp->ai_addr, rp->ai_addrlen);
        if (rc < 0 && errno == EINPROGRESS) {
            fd_set wfds;
            FD_ZERO(&wfds);
            FD_SET(fd, &wfds);
            struct timeval tv;
            tv.tv_sec = (time_t)ZCMbedTLSConnectTimeout;
            tv.tv_usec = 0;
            rc = select(fd + 1, NULL, &wfds, NULL, &tv);
            if (rc > 0) {
                int soError = 0;
                socklen_t len = sizeof(soError);
                getsockopt(fd, SOL_SOCKET, SO_ERROR, &soError, &len);
                rc = (soError == 0) ? 0 : -1;
            } else {
                rc = -1;
            }
        }
        fcntl(fd, F_SETFL, flags & ~O_NONBLOCK);

        if (rc == 0) {
            struct timeval tv;
            tv.tv_sec = (time_t)ZCMbedTLSIOTimeout;
            tv.tv_usec = 0;
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
            setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
            break;
        }
        close(fd);
        fd = -1;
    }
    freeaddrinfo(result);

    if (fd < 0 && error) {
        *error = ZCMbedTLSError(ZCMbedTLSErrorCodeConnect, @"无法连接服务器");
    }
    return fd;
}

#pragma mark - Transport

@interface ZCMbedTLSHTTPTransport ()
@property (nonatomic, strong) NSOperationQueue *operationQueue;
@property (nonatomic, strong) NSOperationQueue *downloadQueue;
@property (nonatomic, strong) NSMutableDictionary *idleConnections;
@end

@implementation ZCMbedTLSHTTPTransport

+ (instancetype)sharedTransport {
    static ZCMbedTLSHTTPTransport *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[ZCMbedTLSHTTPTransport alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        // Bounded concurrency: blocking I/O on an unbounded GCD concurrent
        // queue can exhaust the worker thread pool when many image requests
        // fire at once, starving later requests entirely.
        // 图片/语音等大文件下载走独立队列，避免占满槽位把 API 请求卡在队列里。
        _operationQueue = [[NSOperationQueue alloc] init];
        _downloadQueue = [[NSOperationQueue alloc] init];
        BOOL legacy = [[[UIDevice currentDevice] systemVersion] compare:@"7.0" options:NSNumericSearch] == NSOrderedAscending;
        _operationQueue.maxConcurrentOperationCount = 4;
        _downloadQueue.maxConcurrentOperationCount = legacy ? 2 : 4;
        _idleConnections = [NSMutableDictionary dictionary];
    }
    return self;
}

#pragma mark - Keep-alive pool

static NSString *ZCConnectionKey(NSString *host, NSUInteger port) {
    return [NSString stringWithFormat:@"%@:%lu", [host lowercaseString], (unsigned long)port];
}

- (ZCMbedTLSConnection *)takeIdleConnectionForHost:(NSString *)host port:(NSUInteger)port {
    NSString *key = ZCConnectionKey(host, port);
    ZCMbedTLSConnection *connection = nil;
    @synchronized (self.idleConnections) {
        NSMutableArray *connections = self.idleConnections[key];
        while (connections.count > 0 && connection == nil) {
            ZCMbedTLSConnection *candidate = connections.lastObject;
            [connections removeLastObject];
            if ([[NSDate date] timeIntervalSinceDate:candidate.lastUsed] <= 25.0) {
                connection = candidate;
            }
            // Expired candidates are released and torn down on scope exit.
        }
        if (connections.count == 0) {
            [self.idleConnections removeObjectForKey:key];
        }
    }
    return connection;
}

- (void)returnIdleConnection:(ZCMbedTLSConnection *)session host:(NSString *)host port:(NSUInteger)port {
    session.lastUsed = [NSDate date];
    NSString *key = ZCConnectionKey(host, port);
    @synchronized (self.idleConnections) {
        NSUInteger total = 0;
        for (NSArray *connections in self.idleConnections.allValues) {
            total += connections.count;
        }
        if (total >= 6) {
            return; // Pool full: connection is released (and torn down) here.
        }
        NSMutableArray *connections = self.idleConnections[key];
        if (!connections) {
            connections = [NSMutableArray array];
            self.idleConnections[key] = connections;
        }
        // Four worker threads can legitimately finish four requests for the
        // same host together; retain all of them for the next image batch.
        if (connections.count >= 4) {
            [connections[0] teardown];
            [connections removeObjectAtIndex:0];
        }
        [connections addObject:session];
    }
}

+ (NSString *)caBundlePath {
    return [[NSBundle mainBundle] pathForResource:@"cacert" ofType:@"pem"];
}

+ (BOOL)isAvailable {
    return [self caBundlePath].length > 0;
}

- (void)performRequest:(NSURLRequest *)request completion:(ZCMbedTLSCompletion)completion {
    if (!completion) {
        return;
    }
    NSURLRequest *capturedRequest = request;
    NSString *method = capturedRequest.HTTPMethod.length > 0 ? capturedRequest.HTTPMethod : @"GET";
    NSString *accept = [[capturedRequest valueForHTTPHeaderField:@"Accept"] lowercaseString] ?: @"";
    BOOL isDownload = [method isEqualToString:@"GET"] &&
        ([capturedRequest.URL.path rangeOfString:@"storage/"].location != NSNotFound ||
         [accept hasPrefix:@"image/"] || [accept hasPrefix:@"audio/"]);
    NSOperationQueue *targetQueue = isDownload ? self.downloadQueue : self.operationQueue;
    [targetQueue addOperationWithBlock:^{
        @autoreleasepool {
            NSDate *start = [NSDate date];
            NSMutableString *debug = [NSMutableString string];
            NSData *data = nil;
            NSHTTPURLResponse *response = nil;
            NSError *error = nil;
            [self performRequestInternal:capturedRequest
                              redirects:ZCMbedTLSMaxRedirects
                                   data:&data
                               response:&response
                                  error:&error
                                  debug:debug];
            NSTimeInterval elapsed = [[NSDate date] timeIntervalSinceDate:start];
            [self logRequest:capturedRequest response:response data:data error:error elapsed:elapsed debug:debug];
            dispatch_async(dispatch_get_main_queue(), ^{
                completion(data, response, error);
            });
        }
    }];
}

- (void)logRequest:(NSURLRequest *)request
          response:(NSHTTPURLResponse *)response
              data:(NSData *)data
             error:(NSError *)error
           elapsed:(NSTimeInterval)elapsed
             debug:(NSMutableString *)debug {
    NSString *method = request.HTTPMethod.length > 0 ? request.HTTPMethod : @"GET";
    NSString *urlString = request.URL.absoluteString ?: @"?";
    NSString *line = nil;
    if (error) {
        line = [NSString stringWithFormat:@"%@ %@ -> ERROR %@ (%ld) %@ [%.1fs] {%@}",
                method, urlString, error.domain, (long)error.code,
                error.localizedDescription ?: @"", elapsed, debug];
    } else {
        line = [NSString stringWithFormat:@"%@ %@ -> %ld, %lu bytes [%.1fs] {%@}",
                method, urlString, (long)response.statusCode,
                (unsigned long)data.length, elapsed, debug];
    }
    [ZCTransportLog appendLine:line];
}

- (void)performRequestInternal:(NSURLRequest *)request
                     redirects:(NSInteger)redirectsLeft
                          data:(NSData **)outData
                      response:(NSHTTPURLResponse **)outResponse
                         error:(NSError **)outError
                         debug:(NSMutableString *)debug {
    NSURL *url = request.URL;
    NSString *scheme = [url.scheme lowercaseString];
    if (!url || ![scheme isEqualToString:@"https"]) {
        if (outError) {
            *outError = ZCMbedTLSError(ZCMbedTLSErrorCodeInvalidURL, @"mbedTLS 传输仅支持 HTTPS 地址");
        }
        return;
    }

    NSString *host = url.host;
    NSUInteger port = url.port ? [url.port unsignedIntegerValue] : 443;
    if (host.length == 0) {
        if (outError) {
            *outError = ZCMbedTLSError(ZCMbedTLSErrorCodeInvalidURL, @"无效的请求地址");
        }
        return;
    }

    NSString *method = request.HTTPMethod.length > 0 ? request.HTTPMethod : @"GET";
    // Only GET participates in keep-alive reuse: replaying a POST after an
    // idle-connection race could duplicate non-idempotent actions.
    BOOL reusable = [method isEqualToString:@"GET"];

    ZCMbedTLSConnection *session = reusable ? [self takeIdleConnectionForHost:host port:port] : nil;
    BOOL reused = (session != nil);
    if (!session) {
        session = [[ZCMbedTLSConnection alloc] init];
        ZCMbedTLSSessionInit(session);
    }
    [debug appendString:reused ? @"reuse " : @"fresh "];

    NSError *tlsError = nil;
    BOOL connected = [self ensureConnected:session host:host port:port error:&tlsError];
    if (!connected && reused) {
        ZCMbedTLSSessionFree(session);
        session = [[ZCMbedTLSConnection alloc] init];
        ZCMbedTLSSessionInit(session);
        reused = NO;
        connected = [self ensureConnected:session host:host port:port error:&tlsError];
    }
    if (!connected) {
        ZCMbedTLSSessionFree(session);
        if (outError) {
            *outError = tlsError;
        }
        return;
    }

    NSData *headerData = [self buildRequestHeaderData:request url:url host:host port:port keepAlive:reusable];
    NSData *bodyData = request.HTTPBody;
    [debug appendFormat:@"req=%luB ", (unsigned long)(headerData.length + bodyData.length)];
    NSError *ioError = nil;
    BOOL sent = [self tlsWriteAll:session data:headerData error:&ioError];
    if (sent && bodyData.length > 0) {
        // 分段写 header 与 body，避免为一次大上传再复制一份完整的“头+请求体”内存。
        sent = [self tlsWriteAll:session data:bodyData error:&ioError];
    }
    BOOL messageComplete = NO;
    BOOL peerClosed = NO;
    NSData *rawResponse = nil;
    if (sent) {
        rawResponse = [self tlsReadResponse:session reusable:reusable complete:&messageComplete peerClosed:&peerClosed error:&ioError];
    }

    if ((!sent || rawResponse == nil || rawResponse.length == 0) && reused) {
        // The idle connection had already been closed by the server:
        // safe to retry a GET once on a fresh connection.
        ZCMbedTLSSessionFree(session);
        [debug appendString:@"retry-fresh "];
        [self performRequestInternal:request
                          redirects:redirectsLeft
                               data:outData
                           response:outResponse
                              error:outError
                              debug:debug];
        return;
    }

    if (!sent || rawResponse == nil) {
        ZCMbedTLSSessionFree(session);
        [debug appendFormat:@"ioerr=%@ ", ioError.localizedDescription ?: @"?"];
        if (outError) {
            *outError = ioError;
        }
        return;
    }
    [debug appendFormat:@"raw=%luB ", (unsigned long)rawResponse.length];

    NSHTTPURLResponse *response = nil;
    NSData *body = nil;
    NSArray *setCookies = nil;
    NSError *parseError = nil;
    BOOL parsed = [self parseResponseData:rawResponse
                                      url:url
                                 response:&response
                                     body:&body
                                setCookies:&setCookies
                                    error:&parseError
                                    debug:debug];
    if (!parsed) {
        ZCMbedTLSSessionFree(session);
        [debug appendFormat:@"head=%@ ", ZCEscapeDebugBytes(rawResponse, 240)];
        if (outError) {
            *outError = parseError;
        }
        return;
    }

    // Return the connection to the keep-alive pool only when the message
    // boundary was cleanly detected and the server did not ask to close.
    NSString *connectionHeader = [[self headerValue:@"Connection" inHeaders:response.allHeaderFields] lowercaseString];
    BOOL serverWantsClose = connectionHeader.length > 0 && [connectionHeader rangeOfString:@"close"].location != NSNotFound;
    if (reusable && messageComplete && !serverWantsClose && !peerClosed) {
        [self returnIdleConnection:session host:host port:port];
    } else {
        mbedtls_ssl_close_notify(&session->ssl);
        ZCMbedTLSSessionFree(session);
    }

    [self storeCookiesFromSetCookieLines:setCookies url:url];

    NSInteger status = response.statusCode;
    BOOL isRedirect = (status == 301 || status == 302 || status == 303 || status == 307 || status == 308);
    NSString *location = [self headerValue:@"Location" inHeaders:response.allHeaderFields];
    if (isRedirect && location.length > 0 && redirectsLeft > 0) {
        NSURL *redirectURL = [NSURL URLWithString:location relativeToURL:url];
        if (redirectURL) {
            // Build a fresh request instead of mutating a copy: on legacy iOS
            // setValue:nil forHTTPHeaderField: raises NSInvalidArgumentException,
            // and the project is compiled with -fno-objc-exceptions so any
            // exception aborts the app.
            NSMutableURLRequest *next = [NSMutableURLRequest requestWithURL:redirectURL];
            [next setHTTPShouldHandleCookies:request.HTTPShouldHandleCookies];
            BOOL convertToGet = (status == 303) ||
                ((status == 301 || status == 302) && ![request.HTTPMethod isEqualToString:@"GET"] && ![request.HTTPMethod isEqualToString:@"HEAD"]);
            NSDictionary *headers = request.allHTTPHeaderFields ?: @{};
            for (NSString *key in headers) {
                NSString *lower = [key lowercaseString];
                if (convertToGet && ([lower isEqualToString:@"content-length"] || [lower isEqualToString:@"content-type"])) {
                    continue;
                }
                [next setValue:headers[key] forHTTPHeaderField:key];
            }
            if (convertToGet) {
                [next setHTTPMethod:@"GET"];
            } else {
                [next setHTTPMethod:request.HTTPMethod];
                [next setHTTPBody:request.HTTPBody];
            }
            [debug appendFormat:@"-> %ld %@ ", (long)status, location];
            [self performRequestInternal:next
                              redirects:redirectsLeft - 1
                                   data:outData
                               response:outResponse
                                  error:outError
                                  debug:debug];
            return;
        }
    }

    if (outData) {
        *outData = body;
    }
    if (outResponse) {
        *outResponse = response;
    }
}

- (BOOL)ensureConnected:(ZCMbedTLSConnection *)session host:(NSString *)host port:(NSUInteger)port error:(NSError **)error {
    if (session->tlsReady) {
        return YES;
    }
    session->fd = ZCMbedConnectSocket(host, port, error);
    if (session->fd < 0) {
        return NO;
    }
    return [self setupTLS:session host:host error:error];
}

- (BOOL)setupTLS:(ZCMbedTLSConnection *)session host:(NSString *)host error:(NSError **)error {
    static const char *pers = "zchat_mbedtls";
    int ret = mbedtls_ctr_drbg_seed(&session->ctrDrbg,
                                    mbedtls_entropy_func,
                                    &session->entropy,
                                    (const unsigned char *)pers,
                                    strlen(pers));
    if (ret != 0) {
        if (error) {
            *error = ZCMbedTLSErrorFromCode(ZCMbedTLSErrorCodeHandshake, ret, @"随机数初始化失败");
        }
        return NO;
    }

    mbedtls_x509_crt *caChain = ZCSharedCAChain();
    if (caChain == NULL) {
        if (error) {
            *error = ZCMbedTLSError(ZCMbedTLSErrorCodeUnavailable, @"内置根证书加载失败");
        }
        return NO;
    }

    ret = mbedtls_ssl_config_defaults(&session->conf,
                                      MBEDTLS_SSL_IS_CLIENT,
                                      MBEDTLS_SSL_TRANSPORT_STREAM,
                                      MBEDTLS_SSL_PRESET_DEFAULT);
    if (ret != 0) {
        if (error) {
            *error = ZCMbedTLSErrorFromCode(ZCMbedTLSErrorCodeHandshake, ret, @"TLS 配置失败");
        }
        return NO;
    }
    mbedtls_ssl_conf_authmode(&session->conf, MBEDTLS_SSL_VERIFY_REQUIRED);
    mbedtls_ssl_conf_ca_chain(&session->conf, caChain, NULL);
    mbedtls_ssl_conf_rng(&session->conf, mbedtls_ctr_drbg_random, &session->ctrDrbg);
    mbedtls_ssl_conf_read_timeout(&session->conf, (uint32_t)(ZCMbedTLSIOTimeout * 1000));

    ret = mbedtls_ssl_setup(&session->ssl, &session->conf);
    if (ret != 0) {
        if (error) {
            *error = ZCMbedTLSErrorFromCode(ZCMbedTLSErrorCodeHandshake, ret, @"TLS 初始化失败");
        }
        return NO;
    }
    mbedtls_ssl_set_hostname(&session->ssl, [host UTF8String]);
    mbedtls_ssl_set_bio(&session->ssl, &session->fd, ZCMbedBIOSend, ZCMbedBIORecv, NULL);

    while ((ret = mbedtls_ssl_handshake(&session->ssl)) != 0) {
        if (ret != MBEDTLS_ERR_SSL_WANT_READ && ret != MBEDTLS_ERR_SSL_WANT_WRITE) {
            if (ret == MBEDTLS_ERR_SSL_TIMEOUT) {
                if (error) {
                    *error = ZCMbedTLSError(ZCMbedTLSErrorCodeTimeout, @"网络请求超时，请稍后重试");
                }
            } else if (ret == MBEDTLS_ERR_X509_CERT_VERIFY_FAILED) {
                if (error) {
                    *error = ZCMbedTLSError(ZCMbedTLSErrorCodeCertificate, @"服务器证书校验失败");
                }
            } else {
                if (error) {
                    *error = ZCMbedTLSErrorFromCode(ZCMbedTLSErrorCodeHandshake, ret, @"TLS 握手失败");
                }
            }
            return NO;
        }
    }

    uint32_t verifyFlags = mbedtls_ssl_get_verify_result(&session->ssl);
    if (verifyFlags != 0) {
        if (error) {
            *error = ZCMbedTLSError(ZCMbedTLSErrorCodeCertificate, @"服务器证书校验失败");
        }
        return NO;
    }
    session->tlsReady = YES;
    return YES;
}

- (NSData *)buildRequestHeaderData:(NSURLRequest *)request url:(NSURL *)url host:(NSString *)host port:(NSUInteger)port keepAlive:(BOOL)keepAlive {
    NSMutableString *head = [NSMutableString string];
    NSString *method = request.HTTPMethod.length > 0 ? request.HTTPMethod : @"GET";
    NSString *path = url.path.length > 0 ? url.path : @"/";
    if (url.query.length > 0) {
        path = [path stringByAppendingFormat:@"?%@", url.query];
    }
    [head appendFormat:@"%@ %@ HTTP/1.1\r\n", method, path];
    if (port == 443) {
        [head appendFormat:@"Host: %@\r\n", host];
    } else {
        [head appendFormat:@"Host: %@:%lu\r\n", host, (unsigned long)port];
    }
    [head appendString:keepAlive ? @"Connection: keep-alive\r\n" : @"Connection: close\r\n"];

    NSDictionary *headers = request.allHTTPHeaderFields ?: @{};
    NSString *acceptHeader = nil;
    for (NSString *key in headers) {
        if ([[key lowercaseString] isEqualToString:@"accept"]) {
            acceptHeader = headers[key];
            break;
        }
    }
    [head appendFormat:@"Accept: %@\r\n", acceptHeader.length > 0 ? acceptHeader : @"*/*"];
    for (NSString *key in headers) {
        NSString *lower = [key lowercaseString];
        if ([lower isEqualToString:@"host"] || [lower isEqualToString:@"connection"] ||
            [lower isEqualToString:@"cookie"] || [lower isEqualToString:@"accept"]) {
            continue;
        }
        [head appendFormat:@"%@: %@\r\n", key, headers[key]];
    }

    // Match NSURLConnection cookie behaviour via the shared cookie storage.
    if (request.HTTPShouldHandleCookies) {
        NSHTTPCookieStorage *cookieStorage = [NSHTTPCookieStorage sharedHTTPCookieStorage];
        NSArray *cookies = nil;
        @synchronized (cookieStorage) {
            cookies = [cookieStorage cookiesForURL:url];
        }
        if (cookies.count > 0) {
            NSMutableArray *pairs = [NSMutableArray arrayWithCapacity:cookies.count];
            for (NSHTTPCookie *cookie in cookies) {
                NSDate *expires = cookie.expiresDate;
                if (expires && [expires timeIntervalSinceNow] <= 0) {
                    continue;
                }
                [pairs addObject:[NSString stringWithFormat:@"%@=%@", cookie.name, cookie.value]];
            }
            if (pairs.count > 0) {
                [head appendFormat:@"Cookie: %@\r\n", [pairs componentsJoinedByString:@"; "]];
            }
        }
    }

    NSData *body = request.HTTPBody;
    NSString *existingContentLength = [self headerValue:@"Content-Length" inHeaders:headers];
    if (body.length > 0 && existingContentLength.length == 0) {
        [head appendFormat:@"Content-Length: %lu\r\n", (unsigned long)body.length];
    }
    [head appendString:@"\r\n"];

    return [head dataUsingEncoding:NSUTF8StringEncoding];
}

- (BOOL)tlsWriteAll:(ZCMbedTLSConnection *)session data:(NSData *)data error:(NSError **)error {
    const unsigned char *bytes = data.bytes;
    size_t total = data.length;
    size_t written = 0;
    while (written < total) {
        int ret = mbedtls_ssl_write(&session->ssl, bytes + written, total - written);
        if (ret > 0) {
            written += (size_t)ret;
            continue;
        }
        if (ret == MBEDTLS_ERR_SSL_WANT_READ || ret == MBEDTLS_ERR_SSL_WANT_WRITE) {
            continue;
        }
        if (error) {
            if (ret == MBEDTLS_ERR_SSL_TIMEOUT) {
                *error = ZCMbedTLSError(ZCMbedTLSErrorCodeTimeout, @"网络请求超时，请稍后重试");
            } else {
                *error = ZCMbedTLSErrorFromCode(ZCMbedTLSErrorCodeIO, ret, @"数据发送失败");
            }
        }
        return NO;
    }
    return YES;
}

// Reads one HTTP response. In reusable (keep-alive) mode, stops as soon as
// the message boundary is detected (Content-Length satisfied / last chunk /
// no-body status) instead of waiting for the server to close the connection.
- (NSData *)tlsReadResponse:(ZCMbedTLSConnection *)session
                   reusable:(BOOL)reusable
                   complete:(BOOL *)outComplete
                 peerClosed:(BOOL *)outPeerClosed
                      error:(NSError **)error {
    NSMutableData *data = [NSMutableData data];
    unsigned char buffer[16384];
    *outComplete = NO;
    *outPeerClosed = NO;

    NSUInteger headerEnd = NSNotFound;
    BOOL headersKnown = NO;
    BOOL chunked = NO;
    BOOL noBody = NO;
    long long expectedLength = -1;

    for (;;) {
        if (reusable && headersKnown) {
            if (noBody) {
                *outComplete = YES;
                break;
            }
            if (expectedLength >= 0) {
                if ((long long)(data.length - headerEnd - 4) >= expectedLength) {
                    *outComplete = YES;
                    break;
                }
            } else if (chunked) {
                BOOL ok = NO;
                [self decodeChunkedBody:data.bytes start:headerEnd + 4 total:data.length success:&ok];
                if (ok) {
                    *outComplete = YES;
                    break;
                }
            }
            // No Content-Length and not chunked: close-delimited, must read
            // to EOF; such connections are never pooled (complete stays NO
            // until EOF, and the caller checks the Connection header too).
        }

        int ret = mbedtls_ssl_read(&session->ssl, buffer, sizeof(buffer));
        if (ret > 0) {
            if (data.length + (NSUInteger)ret > ZCMbedTLSMaxResponseBytes) {
                if (error) {
                    *error = ZCMbedTLSError(ZCMbedTLSErrorCodeTooLarge, @"响应数据过大");
                }
                return nil;
            }
            [data appendBytes:buffer length:(NSUInteger)ret];

            if (headerEnd == NSNotFound) {
                const unsigned char *bytes = data.bytes;
                NSUInteger length = data.length;
                for (NSUInteger i = 0; i + 3 < length; i++) {
                    if (bytes[i] == '\r' && bytes[i + 1] == '\n' && bytes[i + 2] == '\r' && bytes[i + 3] == '\n') {
                        headerEnd = i;
                        break;
                    }
                }
                if (headerEnd != NSNotFound) {
                    headersKnown = YES;
                    NSString *headerText = [[NSString alloc] initWithBytes:bytes
                                                                    length:headerEnd
                                                                  encoding:NSISOLatin1StringEncoding];
                    NSArray *lines = [headerText componentsSeparatedByString:@"\r\n"];
                    NSInteger statusCode = 0;
                    if (lines.count > 0) {
                        NSArray *parts = [lines[0] componentsSeparatedByString:@" "];
                        if (parts.count >= 2) {
                            statusCode = [parts[1] integerValue];
                        }
                    }
                    if (statusCode == 204 || statusCode == 304 || (statusCode >= 100 && statusCode < 200)) {
                        noBody = YES;
                    }
                    for (NSUInteger i = 1; i < lines.count; i++) {
                        NSString *line = lines[i];
                        NSRange colon = [line rangeOfString:@":"];
                        if (colon.location == NSNotFound || colon.location == 0) {
                            continue;
                        }
                        NSString *key = [[line substringToIndex:colon.location] lowercaseString];
                        NSString *value = [[line substringFromIndex:colon.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
                        if ([key isEqualToString:@"transfer-encoding"] &&
                            value.length > 0 && [value rangeOfString:@"chunked" options:NSCaseInsensitiveSearch].location != NSNotFound) {
                            chunked = YES;
                        } else if ([key isEqualToString:@"content-length"]) {
                            expectedLength = [value longLongValue];
                        }
                    }
                }
            }
            continue;
        }
        if (ret == MBEDTLS_ERR_SSL_WANT_READ || ret == MBEDTLS_ERR_SSL_WANT_WRITE) {
            continue;
        }
        if (ret == 0 || ret == MBEDTLS_ERR_SSL_PEER_CLOSE_NOTIFY) {
            *outPeerClosed = YES;
            if (!reusable) {
                // Read-to-EOF mode: parser validates completeness afterwards.
                *outComplete = YES;
                break;
            }
            // Keep-alive mode but the server closed the connection.
            if (!headersKnown) {
                break;
            }
            if (noBody) {
                *outComplete = YES;
            } else if (expectedLength >= 0) {
                *outComplete = ((long long)(data.length - headerEnd - 4) >= expectedLength);
            } else if (chunked) {
                BOOL ok = NO;
                [self decodeChunkedBody:data.bytes start:headerEnd + 4 total:data.length success:&ok];
                *outComplete = ok;
            } else {
                *outComplete = YES; // close-delimited, EOF is the boundary
            }
            break;
        }
        if (ret == MBEDTLS_ERR_SSL_TIMEOUT) {
            *outPeerClosed = YES;
            if (data.length == 0) {
                if (error) {
                    *error = ZCMbedTLSError(ZCMbedTLSErrorCodeTimeout, @"网络请求超时，请稍后重试");
                }
                return nil;
            }
            break;
        }
        if (data.length > 0) {
            // Partial data followed by a transport error: let the HTTP parser
            // decide whether the message is already complete.
            *outPeerClosed = YES;
            break;
        }
        if (error) {
            *error = ZCMbedTLSErrorFromCode(ZCMbedTLSErrorCodeIO, ret, @"数据接收失败");
        }
        return nil;
    }
    return data;
}

- (NSString *)headerValue:(NSString *)name inHeaders:(NSDictionary *)headers {
    NSString *lowerName = [name lowercaseString];
    for (NSString *key in headers) {
        if ([[key lowercaseString] isEqualToString:lowerName]) {
            id value = headers[key];
            return [value isKindOfClass:[NSString class]] ? value : [value description];
        }
    }
    return nil;
}

- (BOOL)parseResponseData:(NSData *)raw
                      url:(NSURL *)url
                 response:(NSHTTPURLResponse **)outResponse
                     body:(NSData **)outBody
                setCookies:(NSArray **)outSetCookies
                    error:(NSError **)outError
                    debug:(NSMutableString *)debug {
    const unsigned char *bytes = raw.bytes;
    NSUInteger length = raw.length;

    // Find end of header block.
    NSUInteger headerEnd = NSNotFound;
    for (NSUInteger i = 0; i + 3 < length; i++) {
        if (bytes[i] == '\r' && bytes[i + 1] == '\n' && bytes[i + 2] == '\r' && bytes[i + 3] == '\n') {
            headerEnd = i;
            break;
        }
    }
    if (headerEnd == NSNotFound) {
        if (outError) {
            *outError = ZCMbedTLSError(ZCMbedTLSErrorCodeProtocol, @"服务器响应格式错误");
        }
        return NO;
    }

    NSString *headerText = [[NSString alloc] initWithBytes:bytes
                                                    length:headerEnd
                                                  encoding:NSISOLatin1StringEncoding];
    NSArray *lines = [headerText componentsSeparatedByString:@"\r\n"];
    if (lines.count == 0) {
        if (outError) {
            *outError = ZCMbedTLSError(ZCMbedTLSErrorCodeProtocol, @"服务器响应格式错误");
        }
        return NO;
    }

    NSString *statusLine = lines[0];
    NSArray *statusParts = [statusLine componentsSeparatedByString:@" "];
    if (statusParts.count < 2 || ![statusParts[0] hasPrefix:@"HTTP/"]) {
        if (outError) {
            *outError = ZCMbedTLSError(ZCMbedTLSErrorCodeProtocol, @"服务器响应格式错误");
        }
        return NO;
    }
    NSInteger statusCode = [statusParts[1] integerValue];

    NSMutableDictionary *headers = [NSMutableDictionary dictionary];
    NSMutableArray *setCookies = [NSMutableArray array];
    for (NSUInteger i = 1; i < lines.count; i++) {
        NSString *line = lines[i];
        NSRange colon = [line rangeOfString:@":"];
        if (colon.location == NSNotFound || colon.location == 0) {
            continue;
        }
        NSString *key = [line substringToIndex:colon.location];
        NSString *value = [[line substringFromIndex:colon.location + 1] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        if ([[key lowercaseString] isEqualToString:@"set-cookie"]) {
            [setCookies addObject:value];
            continue;
        }
        id existing = headers[key];
        if (existing) {
            headers[key] = [NSString stringWithFormat:@"%@, %@", existing, value];
        } else {
            headers[key] = value;
        }
    }
    // NOTE: Set-Cookie lines stay OUT of the NSHTTPURLResponse headerFields
    // (only NSString values are allowed there); they are returned separately.
    if (outSetCookies) {
        *outSetCookies = setCookies;
    }

    NSHTTPURLResponse *response = ZCMakeHTTPURLResponse(url, statusCode, headers);

    NSUInteger bodyStart = headerEnd + 4;
    NSData *bodyBytes = nil;
    NSString *transferEncoding = [[self headerValue:@"Transfer-Encoding" inHeaders:headers] lowercaseString];
    NSString *contentLength = [self headerValue:@"Content-Length" inHeaders:headers];
    [debug appendFormat:@"hdrEnd=%lu TE=%@ CL=%@ ", (unsigned long)headerEnd,
     transferEncoding.length > 0 ? transferEncoding : @"-",
     contentLength.length > 0 ? contentLength : @"-"];
    // NOTE: rangeOfString: on a nil receiver returns a GARBAGE NSRange on
    // armv7 (struct-return message to nil is undefined there) — always
    // guard the string itself first, never rely on NSNotFound alone.
    if (transferEncoding.length > 0 && [transferEncoding rangeOfString:@"chunked"].location != NSNotFound) {
        BOOL ok = NO;
        bodyBytes = [self decodeChunkedBody:bytes start:bodyStart total:length success:&ok];
        if (!ok) {
            [debug appendString:@"chunkfail "];
            if (outError) {
                *outError = ZCMbedTLSError(ZCMbedTLSErrorCodeProtocol, @"服务器响应数据不完整");
            }
            return NO;
        }
    } else {
        if (contentLength.length > 0) {
            long long expected = [contentLength longLongValue];
            if (expected < 0 || (unsigned long long)expected > ZCMbedTLSMaxResponseBytes) {
                if (outError) {
                    *outError = ZCMbedTLSError(ZCMbedTLSErrorCodeTooLarge, @"响应数据过大");
                }
                return NO;
            }
            NSUInteger available = length - bodyStart;
            if ((unsigned long long)available < (unsigned long long)expected) {
                [debug appendFormat:@"exp=%lld avail=%lu ", expected, (unsigned long)available];
                if (outError) {
                    *outError = ZCMbedTLSError(ZCMbedTLSErrorCodeProtocol, @"服务器响应数据不完整");
                }
                return NO;
            }
            bodyBytes = [NSData dataWithBytes:bytes + bodyStart length:(NSUInteger)expected];
        } else if (statusCode == 204 || statusCode == 304 || (statusCode >= 100 && statusCode < 200)) {
            bodyBytes = [NSData data];
        } else {
            bodyBytes = [NSData dataWithBytes:bytes + bodyStart length:length - bodyStart];
        }
    }

    if (outResponse) {
        *outResponse = response;
    }
    if (outBody) {
        *outBody = bodyBytes;
    }
    return YES;
}

- (NSData *)decodeChunkedBody:(const unsigned char *)bytes start:(NSUInteger)start total:(NSUInteger)total success:(BOOL *)success {
    NSMutableData *body = [NSMutableData data];
    NSUInteger pos = start;
    for (;;) {
        // Read chunk-size line.
        NSUInteger lineEnd = NSNotFound;
        for (NSUInteger i = pos; i + 1 < total; i++) {
            if (bytes[i] == '\r' && bytes[i + 1] == '\n') {
                lineEnd = i;
                break;
            }
        }
        if (lineEnd == NSNotFound) {
            *success = NO;
            return nil;
        }
        NSString *sizeLine = [[NSString alloc] initWithBytes:bytes + pos
                                                      length:lineEnd - pos
                                                    encoding:NSASCIIStringEncoding];
        NSArray *sizeParts = [sizeLine componentsSeparatedByString:@";"];
        NSString *sizeToken = sizeParts.count > 0 ? sizeParts[0] : @"";
        sizeToken = [sizeToken stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        unsigned long long chunkSize = strtoull([sizeToken UTF8String], NULL, 16);
        pos = lineEnd + 2;
        if (chunkSize == 0) {
            // A zero chunk is followed by an empty trailer (one CRLF) or
            // trailer fields ending in CRLFCRLF. Do not reuse the socket
            // until that terminator has actually been consumed; otherwise
            // its bytes become a prefix to the next HTTP response.
            if (pos + 2 <= total && bytes[pos] == '\r' && bytes[pos + 1] == '\n') {
                *success = YES;
                return body;
            }
            for (NSUInteger i = pos; i + 3 < total; i++) {
                if (bytes[i] == '\r' && bytes[i + 1] == '\n' &&
                    bytes[i + 2] == '\r' && bytes[i + 3] == '\n') {
                    *success = YES;
                    return body;
                }
            }
            *success = NO;
            return nil;
        }
        if (body.length + chunkSize > ZCMbedTLSMaxResponseBytes || pos + chunkSize + 2 > total) {
            *success = NO;
            return nil;
        }
        [body appendBytes:bytes + pos length:(NSUInteger)chunkSize];
        pos += (NSUInteger)chunkSize + 2; // skip data + trailing CRLF
    }
}

- (void)storeCookiesFromSetCookieLines:(NSArray *)lines url:(NSURL *)url {
    if (![lines isKindOfClass:[NSArray class]] || lines.count == 0) {
        return;
    }
    NSMutableArray *cookies = [NSMutableArray array];
    for (NSString *line in lines) {
        NSArray *segments = [line componentsSeparatedByString:@";"];
        if (segments.count == 0) {
            continue;
        }
        NSString *pair = [segments[0] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
        NSRange eq = [pair rangeOfString:@"="];
        if (eq.location == NSNotFound || eq.location == 0) {
            continue;
        }
        NSString *name = [pair substringToIndex:eq.location];
        NSString *value = [pair substringFromIndex:eq.location + 1];
        // 只提供 Domain + Path（不同时给 OriginURL），避免老系统 NSHTTPCookie
        // 同时收到两组域信息时创建失败，导致登录 Cookie 丢失。
        NSMutableDictionary *properties = [NSMutableDictionary dictionaryWithDictionary:@{
            NSHTTPCookieName: name,
            NSHTTPCookieValue: value,
            NSHTTPCookieDomain: url.host ?: @"",
            NSHTTPCookiePath: @"/"
        }];
        for (NSUInteger i = 1; i < segments.count; i++) {
            NSString *attr = [segments[i] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
            NSString *lower = [attr lowercaseString];
            if ([lower isEqualToString:@"httponly"] || [lower isEqualToString:@"secure"]) {
                continue;
            }
            if ([lower hasPrefix:@"path="]) {
                properties[NSHTTPCookiePath] = [attr substringFromIndex:5];
            } else if ([lower hasPrefix:@"domain="]) {
                NSString *domain = [attr substringFromIndex:7];
                while ([domain hasPrefix:@"."]) {
                    domain = [domain substringFromIndex:1];
                }
                if (domain.length > 0) {
                    properties[NSHTTPCookieDomain] = domain;
                }
            } else if ([lower hasPrefix:@"max-age="]) {
                NSInteger maxAge = [[attr substringFromIndex:8] integerValue];
                properties[NSHTTPCookieExpires] = [NSDate dateWithTimeIntervalSinceNow:maxAge];
            } else if ([lower hasPrefix:@"expires="]) {
                // Date parsing varies; skip, session cookie is acceptable.
                continue;
            }
        }
        NSHTTPCookie *cookie = [NSHTTPCookie cookieWithProperties:properties];
        if (cookie) {
            [cookies addObject:cookie];
        }
    }
    if (cookies.count > 0) {
        NSHTTPCookieStorage *cookieStorage = [NSHTTPCookieStorage sharedHTTPCookieStorage];
        @synchronized (cookieStorage) {
            [cookieStorage setCookies:cookies forURL:url mainDocumentURL:url];
        }
    }
}

@end
