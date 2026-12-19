#import <Foundation/Foundation.h>

typedef void (^ZCHTTPCompletion)(NSData *data, NSHTTPURLResponse *response, NSError *error);

@interface ZCHTTPClient : NSObject

+ (instancetype)sharedClient;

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
