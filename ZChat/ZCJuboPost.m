#import "ZCJuboPost.h"
#import "ZCUtil.h"

@implementation ZCJuboPost

+ (instancetype)postWithDictionary:(NSDictionary *)dictionary {
    ZCJuboPost *post = [[ZCJuboPost alloc] init];
    if (![dictionary isKindOfClass:[NSDictionary class]]) {
        return post;
    }
    post.postID = ZCStringValue(dictionary[@"id"]);
    post.name = ZCStringValue(dictionary[@"name"]);
    post.avatar = ZCStringValue(dictionary[@"avatar"]);
    post.content = ZCStringValue(dictionary[@"content"]);
    NSArray *rawImages = dictionary[@"images"];
    if ([rawImages isKindOfClass:[NSArray class]]) {
        NSMutableArray *images = [NSMutableArray arrayWithCapacity:rawImages.count];
        for (id raw in rawImages) {
            NSString *url = ZCStringValue(raw);
            if (url.length > 0) {
                [images addObject:url];
            }
        }
        post.images = [images copy];
    } else {
        post.images = @[];
    }
    id mineValue = dictionary[@"mine"];
    if ([mineValue isKindOfClass:[NSNumber class]]) {
        post.mine = [mineValue boolValue];
    } else if ([mineValue isKindOfClass:[NSString class]]) {
        post.mine = [mineValue boolValue] || [[mineValue lowercaseString] isEqualToString:@"true"];
    }
    NSNumber *timestamp = dictionary[@"created_at"];
    if (![timestamp isKindOfClass:[NSNumber class]]) {
        NSString *tsString = ZCStringValue(dictionary[@"created_at"]);
        if (tsString.length > 0) {
            timestamp = [NSNumber numberWithDouble:[tsString doubleValue]];
        }
    }
    if ([timestamp isKindOfClass:[NSNumber class]] && [timestamp doubleValue] > 0) {
        post.createdAt = [NSDate dateWithTimeIntervalSince1970:[timestamp doubleValue]];
    } else {
        post.createdAt = [NSDate date];
    }
    post.liked = [dictionary[@"liked"] boolValue];
    post.likes = MAX(0, [dictionary[@"likes"] integerValue]);
    post.commentsCount = MAX(0, [dictionary[@"comments"] integerValue]);
    return post;
}

- (NSDictionary *)dictionaryValue {
    NSMutableArray *images = [NSMutableArray arrayWithCapacity:self.images.count];
    for (NSString *url in self.images) {
        if ([url isKindOfClass:[NSString class]]) {
            [images addObject:url];
        }
    }
    return @{
        @"id": self.postID ?: @"",
        @"name": self.name ?: @"",
        @"avatar": self.avatar ?: @"",
        @"content": self.content ?: @"",
        @"images": [images copy],
        @"created_at": @((long long)(self.createdAt ? [self.createdAt timeIntervalSince1970] : 0)),
        @"mine": @(self.mine),
        @"liked": @(self.liked),
        @"likes": @(self.likes),
        @"comments": @(self.commentsCount)
    };
}

@end
