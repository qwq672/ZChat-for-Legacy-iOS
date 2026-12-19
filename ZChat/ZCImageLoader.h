#import <UIKit/UIKit.h>

@interface ZCImageLoader : NSObject

+ (instancetype)sharedLoader;

// Returns an image synchronously if it is already in memory or disk cache.
- (UIImage *)cachedImageForContent:(NSString *)content maxPixelSize:(CGFloat)maxPixelSize;

// Loads/decodes an image asynchronously and calls completion on the main thread.
// `content` can be a server storage path, an http(s) URL, a data URL or a local file path.
- (void)loadImageForContent:(NSString *)content
               maxPixelSize:(CGFloat)maxPixelSize
                 completion:(void (^)(UIImage *image))completion;

+ (NSString *)absoluteImageURLStringForContent:(NSString *)content;
+ (NSString *)thumbnailURLStringForContent:(NSString *)content;

+ (UIImage *)scaledImage:(UIImage *)image maxPixelSize:(CGFloat)maxPixelSize;
+ (NSData *)jpegDataForImage:(UIImage *)image maxPixelSize:(CGFloat)maxPixelSize quality:(CGFloat)quality;
+ (NSString *)saveUploadImageData:(NSData *)data;

- (unsigned long long)cacheSizeOnDisk;
- (void)clearCache;
- (void)clearMemoryCache;

@end
