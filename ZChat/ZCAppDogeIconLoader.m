#import "ZCAppDogeIconLoader.h"
#import "ZCUtil.h"

@interface ZCAppDogeIconLoader ()
@property (nonatomic, strong) NSMutableDictionary *iconsByAppID;
@property (nonatomic, strong) NSMutableArray *pendingCompletions;
@property (nonatomic, assign) BOOL loading;
@end

@implementation ZCAppDogeIconLoader

+ (instancetype)shared {
    static ZCAppDogeIconLoader *loader = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        loader = [[self alloc] init];
        NSDictionary *saved = [[NSUserDefaults standardUserDefaults] dictionaryForKey:@"zchat.cache.appdogeIcons"];
        loader.iconsByAppID = saved ? [saved mutableCopy] : [NSMutableDictionary dictionary];
        loader.pendingCompletions = [NSMutableArray array];
    });
    return loader;
}

+ (NSString *)normalizedURLString:(NSString *)string {
    NSString *value = [string stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (value.length == 0) return nil;
    if ([value hasPrefix:@"//"]) return [@"https:" stringByAppendingString:value];
    if ([value hasPrefix:@"/"]) return [@"https://appdoge.cn" stringByAppendingString:value];
    return value;
}

+ (NSString *)embeddedIconForText:(NSString *)text {
    NSString *trimmed = [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (![trimmed hasPrefix:@"{"]) return nil;
    id object = [NSJSONSerialization JSONObjectWithData:[trimmed dataUsingEncoding:NSUTF8StringEncoding] options:0 error:NULL];
    if (![object isKindOfClass:[NSDictionary class]]) return nil;
    NSDictionary *json = object;
    return [self normalizedURLString:ZCStringValue(json[@"icon"] ?: json[@"icon_url"] ?: json[@"image"])];
}

+ (void)iconURLStringForText:(NSString *)text
                     msgType:(NSString *)msgType
                  completion:(void (^)(NSString *iconURLString))completion {
    if (!completion) return;
    NSString *embedded = [self embeddedIconForText:text];
    if (embedded.length > 0) {
        completion(embedded);
        return;
    }
    NSString *appURL = ZCAppDogeAppURLString(text, msgType);
    NSString *appID = [[NSURL URLWithString:appURL] lastPathComponent];
    if (!ZCIsDigits(appID)) {
        completion(nil);
        return;
    }
    ZCAppDogeIconLoader *loader = [self shared];
    dispatch_async(dispatch_get_main_queue(), ^{
        NSString *cached = loader.iconsByAppID[appID];
        if (cached.length > 0) {
            completion(cached);
            return;
        }
        [loader.pendingCompletions addObject:@{@"appID": appID, @"completion": [completion copy]}];
        if (loader.loading) return;
        loader.loading = YES;
        NSURL *URL = [NSURL URLWithString:@"https://appdoge.cn/"];
        NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:URL];
        request.timeoutInterval = 12.0;
        [NSURLConnection sendAsynchronousRequest:request queue:[NSOperationQueue mainQueue] completionHandler:^(NSURLResponse *response, NSData *data, NSError *error) {
            if (!error && data.length > 0) {
                NSString *html = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
                NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"data-id=\"([0-9]+)\"[^>]*data-icon=\"([^\"]+)\"" options:0 error:NULL];
                NSArray *matches = [regex matchesInString:html options:0 range:NSMakeRange(0, html.length)];
                for (NSTextCheckingResult *match in matches) {
                    if (match.numberOfRanges < 3) continue;
                    NSString *identifier = [html substringWithRange:[match rangeAtIndex:1]];
                    NSString *icon = [self normalizedURLString:[html substringWithRange:[match rangeAtIndex:2]]];
                    if (identifier.length > 0 && icon.length > 0) loader.iconsByAppID[identifier] = icon;
                }
                if (matches.count > 0) {
                    [[NSUserDefaults standardUserDefaults] setObject:loader.iconsByAppID forKey:@"zchat.cache.appdogeIcons"];
                }
            }
            loader.loading = NO;
            NSArray *pending = [loader.pendingCompletions copy];
            [loader.pendingCompletions removeAllObjects];
            for (NSDictionary *item in pending) {
                void (^block)(NSString *) = item[@"completion"];
                block(loader.iconsByAppID[item[@"appID"]]);
            }
        }];
    });
}

@end
