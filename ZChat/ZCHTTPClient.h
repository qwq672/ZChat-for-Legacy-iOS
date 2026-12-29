#import <Foundation/Foundation.h>

typedef void (^ZCHTTPCompletion)(NSData *data, NSHTTPURLResponse *response, NSError *error);

typedef NS_ENUM(NSInteger, ZCSSLMode) {
    ZCSSLModeSystemNative = 0,
    ZCSSLModeMbedTLS = 1,
    ZCSSLModeAuto = 2,
    ZCSSLModeLargeUploadMbedTLS = 3,
};

extern NSString * const ZCSSLModeDidChangeNotification;

ZCSSLMode ZCGetSSLMode(void);
void ZCSetSSLMode(ZCSSLMode mode);
NSString *ZCSSLModeTitle(ZCSSLMode mode);
NSString *ZCSSLModeShortTitle(ZCSSLMode mode);

@interface ZCHTTPClient : NSObject

+ (instancetype)sharedClient;

// 供小程序运行页等预判某个请求在“仅大文件/图片上传使用 MbedTLS”模式下是否应走 MbedTLS。
+ (BOOL)shouldUseMbedTLSForRequest:(NSURLRequest *)request;

- (void)GET:(NSString *)urlString
    headers:(NSDictionary *)headers
 completion:(ZCHTTPCompletion)completion;

- (void)POSTForm:(NSString *)urlString
      parameters:(NSDictionary *)parameters
         headers:(NSDictionary *)headers
      completion:(ZCHTTPCompletion)completion;

- (void)POSTMultipart:(NSString *)urlString
           parameters:(NSDictionary *)parameters
            fileField:(NSString *)fileField
             fileName:(NSString *)fileName
             mimeType:(NSString *)mimeType
             fileData:(NSData *)fileData
              headers:(NSDictionary *)headers
           completion:(ZCHTTPCompletion)completion;

+ (NSError *)networkErrorFromError:(NSError *)error;

@end
