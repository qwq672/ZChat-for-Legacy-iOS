#import "ZCAppDogeIconLoader.h"
#import "ZCUtil.h"
#import "ZCHTTPClient.h"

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
    id object = ZCJSONParseData([trimmed dataUsingEncoding:NSUTF8StringEncoding]);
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
        [[ZCHTTPClient sharedClient] GET:@"https://appdoge.cn/" headers:nil completion:^(NSData *data, NSHTTPURLResponse *response, NSError *error) {
            if (!error && data.length > 0) {
                NSString *html = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
                NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:@"data-id=\"([0-9]+)\"[^>]*data-icon=\"([^\"]+)\"" options:0 error:NULL];
                NSArray *matches = html.length > 0 ? [regex matchesInString:html options:0 range:NSMakeRange(0, html.length)] : @[];
                for (NSTextCheckingResult *match in matches) {
                    if (match.numberOfRanges < 3) continue;
                    NSRange idRange = [match rangeAtIndex:1];
                    NSRange iconRange = [match rangeAtIndex:2];
                    if (idRange.location == NSNotFound || iconRange.location == NSNotFound) continue;
                    NSString *identifier = [html substringWithRange:idRange];
                    NSString *icon = [self normalizedURLString:[html substringWithRange:iconRange]];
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
