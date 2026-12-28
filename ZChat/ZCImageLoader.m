#import "ZCImageLoader.h"
#import "ZCUtil.h"
#import "ZCHTTPClient.h"
#import "ZCUI.h"
#import <ImageIO/ImageIO.h>

static NSString * const kZCImageBaseURL = @"https://zchat.appdoge.cn/";

static NSUInteger ZCImageMemoryCost(UIImage *image) {
    CGImageRef ref = image.CGImage;
    if (!ref) return 0;
    NSUInteger cost = CGImageGetBytesPerRow(ref) * CGImageGetHeight(ref);
    return cost > 0 ? cost : (NSUInteger)(image.size.width * image.size.height * image.scale * image.scale * 4.0);
}

static UIImage *ZCDecodeThumbnail(NSData *data, CGFloat maxPixelSize) {
    if (data.length == 0) {
        return nil;
    }
    CGImageSourceRef source = CGImageSourceCreateWithData((__bridge CFDataRef)data, NULL);
    if (source != NULL) {
        CGFloat pixelSize = maxPixelSize > 0 ? maxPixelSize : 512.0;
        NSDictionary *options = @{
            (id)kCGImageSourceCreateThumbnailFromImageAlways: @YES,
            (id)kCGImageSourceThumbnailMaxPixelSize: @(pixelSize),
            (id)kCGImageSourceCreateThumbnailWithTransform: @YES
        };
        CGImageRef thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
        CFRelease(source);
        if (thumbnail != NULL) {
            UIImage *image = [UIImage imageWithCGImage:thumbnail];
            CGImageRelease(thumbnail);
            return image;
        }
    }
    return [UIImage imageWithData:data];
}

@interface ZCImageLoader ()
@property (nonatomic, strong) NSCache *memoryCache;
@property (nonatomic, strong) NSMutableDictionary *pendingRequests;
@property (nonatomic, strong) NSOperationQueue *decodeQueue;
@property (nonatomic, copy) NSString *cacheDirectory;
@end

@implementation ZCImageLoader

+ (instancetype)sharedLoader {
    static ZCImageLoader *instance = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        instance = [[ZCImageLoader alloc] init];
    });
    return instance;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        _memoryCache = [[NSCache alloc] init];
        BOOL legacy = !ZCIsFlatStyle();
        _memoryCache.countLimit = legacy ? 40 : 60;
        _memoryCache.totalCostLimit = (legacy ? 6 : 12) * 1024 * 1024;
        _pendingRequests = [NSMutableDictionary dictionary];
        _decodeQueue = [[NSOperationQueue alloc] init];
        // A 3GS has one CPU core and very limited RAM. Parallel ImageIO jobs
        // only increase contention and peak memory instead of improving speed.
        _decodeQueue.maxConcurrentOperationCount = legacy ? 1 : 2;
        NSArray *caches = NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES);
        NSString *cacheRoot = caches.count > 0 ? caches[0] : NSTemporaryDirectory();
        _cacheDirectory = [[cacheRoot stringByAppendingPathComponent:@"ZChatImages"] copy];
        [[NSFileManager defaultManager] createDirectoryAtPath:_cacheDirectory
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:NULL];
    }
    return self;
}

- (NSString *)cacheKeyForContent:(NSString *)content maxPixelSize:(CGFloat)maxPixelSize {
    return [NSString stringWithFormat:@"%@@%.0f", content ?: @"", maxPixelSize];
}

- (NSString *)diskPathForKey:(NSString *)key {
    return [self.cacheDirectory stringByAppendingPathComponent:[ZCStableHashHex(key) stringByAppendingString:@".img"]];
}

+ (BOOL)isHTTPURLString:(NSString *)string {
    return [string hasPrefix:@"http://"] || [string hasPrefix:@"https://"];
}

+ (BOOL)isDataURLString:(NSString *)string {
    return [string hasPrefix:@"data:image/"];
}

- (BOOL)isLocalFilePath:(NSString *)content {
    if (content.length == 0) {
        return NO;
    }
    if ([ZCImageLoader isDataURLString:content] || [ZCImageLoader isHTTPURLString:content]) {
        return NO;
    }
    if ([content hasPrefix:@"storage/"]) {
        return NO;
    }
    if ([content hasPrefix:@"/"] && ![content hasPrefix:@"/storage/"]) {
        return [[NSFileManager defaultManager] fileExistsAtPath:content] || [content rangeOfString:@"/Documents/"].location != NSNotFound;
    }
    if ([content rangeOfString:@"/"].location != NSNotFound) {
        return [[NSFileManager defaultManager] fileExistsAtPath:content];
    }
    return NO;
}

- (UIImage *)cachedImageForContent:(NSString *)content maxPixelSize:(CGFloat)maxPixelSize {
    if (content.length == 0) {
        return nil;
    }
    NSString *key = [self cacheKeyForContent:content maxPixelSize:maxPixelSize];
    UIImage *memoryImage = [self.memoryCache objectForKey:key];
    if (memoryImage) {
        return memoryImage;
    }
    // This synchronous helper is called while cells are configured on the
    // main thread. Disk I/O and image decoding belong in loadImageForContent:,
    // otherwise every cache miss can visibly stall scrolling on a 3GS.
    return nil;
}

- (void)finishKey:(NSString *)key image:(UIImage *)image {
    NSArray *blocks = nil;
    @synchronized (self) {
        blocks = [self.pendingRequests[key] copy];
        [self.pendingRequests removeObjectForKey:key];
    }
    if (image) {
        [self.memoryCache setObject:image forKey:key cost:ZCImageMemoryCost(image)];
    }
    dispatch_async(dispatch_get_main_queue(), ^{
        for (void (^block)(UIImage *) in blocks) {
            block(image);
        }
    });
}

- (void)loadImageForContent:(NSString *)content
               maxPixelSize:(CGFloat)maxPixelSize
                 completion:(void (^)(UIImage *image))completion {
    if (!completion) {
        return;
    }
    NSString *trimmed = [content stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (trimmed.length == 0) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(nil);
        });
        return;
    }
    UIImage *cached = [self.memoryCache objectForKey:[self cacheKeyForContent:trimmed maxPixelSize:maxPixelSize]];
    if (cached) {
        dispatch_async(dispatch_get_main_queue(), ^{
            completion(cached);
        });
        return;
    }
    NSString *key = [self cacheKeyForContent:trimmed maxPixelSize:maxPixelSize];
    @synchronized (self) {
        NSMutableArray *existing = self.pendingRequests[key];
        if (existing) {
            [existing addObject:[completion copy]];
            return;
        }
        self.pendingRequests[key] = [NSMutableArray arrayWithObject:[completion copy]];
    }

    if ([ZCImageLoader isDataURLString:trimmed]) {
        [self.decodeQueue addOperationWithBlock:^{
            @autoreleasepool {
                UIImage *image = nil;
                NSRange comma = [trimmed rangeOfString:@"base64,"];
                if (comma.location != NSNotFound) {
                    NSString *base64 = [trimmed substringFromIndex:NSMaxRange(comma)];
                    NSData *data = ZCBase64Decode(base64);
                    image = ZCDecodeThumbnail(data, maxPixelSize);
                }
                [self finishKey:key image:image];
            }
        }];
        return;
    }
    if ([self isLocalFilePath:trimmed]) {
        [self.decodeQueue addOperationWithBlock:^{
            @autoreleasepool {
                NSData *data = [NSData dataWithContentsOfFile:trimmed];
                UIImage *image = ZCDecodeThumbnail(data, maxPixelSize);
                [self finishKey:key image:image];
            }
        }];
        return;
    }

    // Remote image: both the cache read and decode are off the main thread.
    // A failed/corrupt cache entry falls back to the network exactly once.
    [self.decodeQueue addOperationWithBlock:^{
        @autoreleasepool {
            NSData *diskData = [NSData dataWithContentsOfFile:[self diskPathForKey:key]];
            if (diskData.length > 0) {
                UIImage *image = ZCDecodeThumbnail(diskData, maxPixelSize);
                if (image) {
                    [self finishKey:key image:image];
                    return;
                }
            }
            dispatch_async(dispatch_get_main_queue(), ^{
                [self loadRemoteContent:trimmed key:key maxPixelSize:maxPixelSize];
            });
        }
    }];
}

- (NSDictionary *)headersForImageURL:(NSURL *)url {
    NSMutableDictionary *headers = [NSMutableDictionary dictionary];
    headers[@"Accept"] = @"image/*,*/*;q=0.8";
    headers[@"Referer"] = kZCImageBaseURL;
    NSArray *cookies = [[NSHTTPCookieStorage sharedHTTPCookieStorage] cookiesForURL:url];
    if (cookies.count > 0) {
        NSMutableArray *pairs = [NSMutableArray arrayWithCapacity:cookies.count];
        for (NSHTTPCookie *cookie in cookies) {
            [pairs addObject:[NSString stringWithFormat:@"%@=%@", cookie.name ?: @"", cookie.value ?: @""]];
        }
        headers[@"Cookie"] = [pairs componentsJoinedByString:@"; "];
    }
    return headers;
}

- (void)loadRemoteContent:(NSString *)content key:(NSString *)key maxPixelSize:(CGFloat)maxPixelSize {
    NSString *fullString = [ZCImageLoader absoluteImageURLStringForContent:content];
    NSString *thumbString = [ZCImageLoader thumbnailURLStringForContent:content];
    // Server-side thumbnails are low resolution: only use them for chat
    // thumbnails, never for avatars or the full-screen viewer.
    BOOL allowThumb = maxPixelSize > 100.0 && maxPixelSize <= 300.0;
    BOOL hasSeparateThumb = allowThumb && thumbString.length > 0 && ![thumbString isEqualToString:fullString];
    NSString *firstString = hasSeparateThumb ? thumbString : fullString;
    NSURL *firstURL = firstString ? [NSURL URLWithString:firstString] : nil;
    if (!firstURL) {
        [self finishKey:key image:nil];
        return;
    }
    [[ZCHTTPClient sharedClient] GET:firstString
                             headers:[self headersForImageURL:firstURL]
                          completion:^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
        BOOL ok = !error && response.statusCode >= 200 && response.statusCode < 300 && data.length > 0;
        if (ok) {
            [self cacheAndDecodeData:data key:key maxPixelSize:maxPixelSize];
            return;
        }
        if (hasSeparateThumb) {
            NSURL *fullURL = fullString ? [NSURL URLWithString:fullString] : nil;
            if (!fullURL) {
                [self finishKey:key image:nil];
                return;
            }
            [[ZCHTTPClient sharedClient] GET:fullString
                                     headers:[self headersForImageURL:fullURL]
                                  completion:^(NSData *fullData, NSHTTPURLResponse *fullResponse, NSError *fullError) {
                BOOL fullOK = !fullError && fullResponse.statusCode >= 200 && fullResponse.statusCode < 300 && fullData.length > 0;
                if (fullOK) {
                    [self cacheAndDecodeData:fullData key:key maxPixelSize:maxPixelSize];
                } else {
                    [self finishKey:key image:nil];
                }
            }];
            return;
        }
        [self finishKey:key image:nil];
    }];
}

- (void)cacheAndDecodeData:(NSData *)data key:(NSString *)key maxPixelSize:(CGFloat)maxPixelSize {
    NSData *copied = [data copy];
    [self.decodeQueue addOperationWithBlock:^{
        @autoreleasepool {
            UIImage *image = ZCDecodeThumbnail(copied, maxPixelSize);
            if (image) {
                [copied writeToFile:[self diskPathForKey:key] atomically:YES];
            }
            [self finishKey:key image:image];
        }
    }];
}

+ (NSString *)absoluteImageURLStringForContent:(NSString *)content {
    NSString *string = [content stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (string.length == 0) {
        return nil;
    }
    if ([string hasPrefix:@"//"]) {
        return [@"https:" stringByAppendingString:string];
    }
    if ([self isHTTPURLString:string] || [self isDataURLString:string]) {
        return string;
    }
    if ([[NSFileManager defaultManager] fileExistsAtPath:string]) {
        return nil;
    }
    if ([string hasPrefix:@"/storage/"]) {
        return [@"https://zchat.appdoge.cn" stringByAppendingString:string];
    }
    if ([string hasPrefix:@"/"]) {
        return nil;
    }
    if ([string hasPrefix:@"storage/"]) {
        return [kZCImageBaseURL stringByAppendingString:string];
    }
    return [kZCImageBaseURL stringByAppendingString:string];
}

+ (NSString *)thumbnailURLStringForContent:(NSString *)content {
    NSString *absolute = [self absoluteImageURLStringForContent:content];
    if (absolute.length == 0) {
        return nil;
    }
    NSString *lower = [absolute lowercaseString];
    if ([lower rangeOfString:@"storage/"].location == NSNotFound) {
        return absolute;
    }
    if ([lower rangeOfString:@"_thumb."].location != NSNotFound) {
        return absolute;
    }
    if ([lower rangeOfString:@"?"].location != NSNotFound) {
        return absolute;
    }
    NSRange dot = [absolute rangeOfString:@"." options:NSBackwardsSearch];
    if (dot.location == NSNotFound) {
        return absolute;
    }
    NSString *extension = [[absolute substringFromIndex:dot.location] lowercaseString];
    if (![extension isEqualToString:@".jpg"] && ![extension isEqualToString:@".jpeg"] && ![extension isEqualToString:@".png"]) {
        return absolute;
    }
    return [NSString stringWithFormat:@"%@_thumb%@", [absolute substringToIndex:dot.location], [absolute substringFromIndex:dot.location]];
}

+ (UIImage *)scaledImage:(UIImage *)image maxPixelSize:(CGFloat)maxPixelSize {
    if (!image || maxPixelSize <= 0) {
        return image;
    }
    CGFloat width = image.size.width;
    CGFloat height = image.size.height;
    if (width <= 0 || height <= 0) {
        return image;
    }
    CGFloat maxSide = MAX(width, height);
    if (maxSide <= maxPixelSize) {
        return image;
    }
    CGFloat ratio = maxPixelSize / maxSide;
    CGSize newSize = CGSizeMake(MAX(1.0, floor(width * ratio)), MAX(1.0, floor(height * ratio)));
    UIGraphicsBeginImageContextWithOptions(newSize, NO, 1.0);
    [image drawInRect:CGRectMake(0, 0, newSize.width, newSize.height)];
    UIImage *scaled = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return scaled ?: image;
}

+ (NSData *)jpegDataForImage:(UIImage *)image maxPixelSize:(CGFloat)maxPixelSize quality:(CGFloat)quality {
    if (!image) {
        return nil;
    }
    UIImage *scaled = [self scaledImage:image maxPixelSize:maxPixelSize];
    NSData *data = UIImageJPEGRepresentation(scaled, quality);
    if (!data && scaled != image) {
        data = UIImageJPEGRepresentation(image, quality);
    }
    return data;
}

- (unsigned long long)cacheSizeOnDisk {
    unsigned long long total = 0;
    NSFileManager *fileManager = [NSFileManager defaultManager];
    NSArray *files = [fileManager contentsOfDirectoryAtPath:self.cacheDirectory error:NULL];
    for (NSString *file in files) {
        NSString *path = [self.cacheDirectory stringByAppendingPathComponent:file];
        NSDictionary *attributes = [fileManager attributesOfItemAtPath:path error:NULL];
        total += [[attributes objectForKey:NSFileSize] unsignedLongLongValue];
    }
    return total;
}

- (void)clearMemoryCache {
    [self.memoryCache removeAllObjects];
}

- (void)clearCache {
    [self.memoryCache removeAllObjects];
    // 文件删除放到解码串行队列：不在主线程逐文件删除造成卡顿，同时与进行中的缓存写入串行化避免边删边写竞争。
    [self.decodeQueue addOperationWithBlock:^{
        @autoreleasepool {
            NSFileManager *fileManager = [NSFileManager defaultManager];
            NSArray *files = [fileManager contentsOfDirectoryAtPath:self.cacheDirectory error:NULL];
            for (NSString *file in files) {
                NSString *path = [self.cacheDirectory stringByAppendingPathComponent:file];
                [fileManager removeItemAtPath:path error:NULL];
            }
        }
    }];
}

+ (NSString *)saveUploadImageData:(NSData *)data {
    if (data.length == 0) {
        return nil;
    }
    NSArray *documents = NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *docDir = documents.count > 0 ? documents[0] : NSTemporaryDirectory();
    NSString *dir = [[docDir stringByAppendingPathComponent:@"ZChat"] stringByAppendingPathComponent:@"UploadImages"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    NSString *name = [NSString stringWithFormat:@"img-%.0f-%u.jpg", [[NSDate date] timeIntervalSince1970] * 1000.0, (unsigned int)arc4random()];
    NSString *path = [dir stringByAppendingPathComponent:name];
    if ([data writeToFile:path atomically:YES]) {
        return path;
    }
    return nil;
}

@end
