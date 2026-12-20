#import "ZCJSON.h"
#include <math.h>
#include <stdlib.h>
#include <string.h>

static const NSUInteger ZCJSONMaximumDepth = 64;

@interface ZCJSONParser : NSObject {
    const unsigned char *_bytes;
    NSUInteger _length;
    NSUInteger _position;
}
- (id)initWithData:(NSData *)data;
- (id)parse;
@end

@implementation ZCJSONParser

- (id)initWithData:(NSData *)data {
    self = [super init];
    if (self) {
        _bytes = data.bytes;
        _length = data.length;
        _position = 0;
    }
    return self;
}

- (void)skipWhitespace {
    while (_position < _length) {
        unsigned char c = _bytes[_position];
        if (c != ' ' && c != '\t' && c != '\r' && c != '\n') break;
        _position++;
    }
}

- (BOOL)consume:(unsigned char)c {
    [self skipWhitespace];
    if (_position >= _length || _bytes[_position] != c) return NO;
    _position++;
    return YES;
}

- (BOOL)consumeLiteral:(const char *)literal {
    [self skipWhitespace];
    NSUInteger count = strlen(literal);
    if (_position + count > _length || memcmp(_bytes + _position, literal, count) != 0) return NO;
    _position += count;
    return YES;
}

- (int)hexValue:(unsigned char)c {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
}

- (BOOL)readHexQuad:(uint32_t *)value {
    if (_position + 4 > _length) return NO;
    uint32_t result = 0;
    for (NSUInteger i = 0; i < 4; i++) {
        int digit = [self hexValue:_bytes[_position + i]];
        if (digit < 0) return NO;
        result = result * 16 + (uint32_t)digit;
    }
    _position += 4;
    *value = result;
    return YES;
}

- (NSString *)parseString {
    [self skipWhitespace];
    if (_position >= _length || _bytes[_position] != '"') return nil;
    _position++;
    NSMutableString *result = [NSMutableString string];
    NSUInteger chunkStart = _position;
    while (_position < _length) {
        unsigned char c = _bytes[_position];
        if (c == '"') {
            if (_position > chunkStart) {
                NSString *chunk = [[NSString alloc] initWithBytes:_bytes + chunkStart
                                                           length:_position - chunkStart
                                                         encoding:NSUTF8StringEncoding];
                if (!chunk) return nil;
                [result appendString:chunk];
            }
            _position++;
            return result;
        }
        if (c < 0x20) return nil;
        if (c != '\\') {
            _position++;
            continue;
        }
        if (_position > chunkStart) {
            NSString *chunk = [[NSString alloc] initWithBytes:_bytes + chunkStart
                                                       length:_position - chunkStart
                                                     encoding:NSUTF8StringEncoding];
            if (!chunk) return nil;
            [result appendString:chunk];
        }
        _position++;
        if (_position >= _length) return nil;
        unsigned char escape = _bytes[_position++];
        switch (escape) {
            case '"': [result appendString:@"\""]; break;
            case '\\': [result appendString:@"\\"]; break;
            case '/': [result appendString:@"/"]; break;
            case 'b': [result appendString:@"\b"]; break;
            case 'f': [result appendString:@"\f"]; break;
            case 'n': [result appendString:@"\n"]; break;
            case 'r': [result appendString:@"\r"]; break;
            case 't': [result appendString:@"\t"]; break;
            case 'u': {
                uint32_t first = 0;
                if (![self readHexQuad:&first]) return nil;
                if (first >= 0xD800 && first <= 0xDBFF) {
                    if (_position + 2 > _length || _bytes[_position] != '\\' || _bytes[_position + 1] != 'u') return nil;
                    _position += 2;
                    uint32_t second = 0;
                    if (![self readHexQuad:&second] || second < 0xDC00 || second > 0xDFFF) return nil;
                    UniChar pair[2] = {(UniChar)first, (UniChar)second};
                    NSString *decoded = [[NSString alloc] initWithCharacters:pair length:2];
                    [result appendString:decoded];
                } else if (first >= 0xDC00 && first <= 0xDFFF) {
                    return nil;
                } else {
                    UniChar character = (UniChar)first;
                    NSString *decoded = [[NSString alloc] initWithCharacters:&character length:1];
                    [result appendString:decoded];
                }
                break;
            }
            default: return nil;
        }
        chunkStart = _position;
    }
    return nil;
}

- (NSNumber *)parseNumber {
    [self skipWhitespace];
    NSUInteger start = _position;
    if (_position < _length && _bytes[_position] == '-') _position++;
    if (_position >= _length) return nil;
    if (_bytes[_position] == '0') {
        _position++;
        if (_position < _length && _bytes[_position] >= '0' && _bytes[_position] <= '9') return nil;
    } else {
        if (_bytes[_position] < '1' || _bytes[_position] > '9') return nil;
        while (_position < _length && _bytes[_position] >= '0' && _bytes[_position] <= '9') _position++;
    }
    BOOL floating = NO;
    if (_position < _length && _bytes[_position] == '.') {
        floating = YES;
        _position++;
        NSUInteger digits = _position;
        while (_position < _length && _bytes[_position] >= '0' && _bytes[_position] <= '9') _position++;
        if (digits == _position) return nil;
    }
    if (_position < _length && (_bytes[_position] == 'e' || _bytes[_position] == 'E')) {
        floating = YES;
        _position++;
        if (_position < _length && (_bytes[_position] == '+' || _bytes[_position] == '-')) _position++;
        NSUInteger digits = _position;
        while (_position < _length && _bytes[_position] >= '0' && _bytes[_position] <= '9') _position++;
        if (digits == _position) return nil;
    }
    NSString *token = [[NSString alloc] initWithBytes:_bytes + start
                                               length:_position - start
                                             encoding:NSASCIIStringEncoding];
    if (floating) {
        double value = strtod(token.UTF8String, NULL);
        if (!isfinite(value)) return nil;
        return [NSNumber numberWithDouble:value];
    }
    return [NSNumber numberWithLongLong:strtoll(token.UTF8String, NULL, 10)];
}

- (id)parseValueDepth:(NSUInteger)depth {
    if (depth > ZCJSONMaximumDepth) return nil;
    [self skipWhitespace];
    if (_position >= _length) return nil;
    unsigned char c = _bytes[_position];
    if (c == '"') return [self parseString];
    if (c == '{') {
        _position++;
        NSMutableDictionary *object = [NSMutableDictionary dictionary];
        [self skipWhitespace];
        if (_position < _length && _bytes[_position] == '}') {
            _position++;
            return object;
        }
        for (;;) {
            NSString *key = [self parseString];
            if (!key || ![self consume:':']) return nil;
            id value = [self parseValueDepth:depth + 1];
            if (!value) return nil;
            [object setObject:value forKey:key];
            [self skipWhitespace];
            if (_position >= _length) return nil;
            unsigned char separator = _bytes[_position++];
            if (separator == '}') return object;
            if (separator != ',') return nil;
        }
    }
    if (c == '[') {
        _position++;
        NSMutableArray *array = [NSMutableArray array];
        [self skipWhitespace];
        if (_position < _length && _bytes[_position] == ']') {
            _position++;
            return array;
        }
        for (;;) {
            id value = [self parseValueDepth:depth + 1];
            if (!value) return nil;
            [array addObject:value];
            [self skipWhitespace];
            if (_position >= _length) return nil;
            unsigned char separator = _bytes[_position++];
            if (separator == ']') return array;
            if (separator != ',') return nil;
        }
    }
    if ([self consumeLiteral:"true"]) return [NSNumber numberWithBool:YES];
    if ([self consumeLiteral:"false"]) return [NSNumber numberWithBool:NO];
    if ([self consumeLiteral:"null"]) return [NSNull null];
    return [self parseNumber];
}

- (id)parse {
    id object = [self parseValueDepth:0];
    if (!object) return nil;
    [self skipWhitespace];
    return _position == _length ? object : nil;
}

@end

id ZCJSONParseData(NSData *data) {
    if (data.length == 0) return nil;
    ZCJSONParser *parser = [[ZCJSONParser alloc] initWithData:data];
    return [parser parse];
}

static BOOL ZCJSONWrite(id object, NSMutableData *output, NSUInteger depth) {
    if (!object || depth > ZCJSONMaximumDepth) return NO;
    if (object == [NSNull null]) {
        [output appendData:[@"null" dataUsingEncoding:NSUTF8StringEncoding]];
        return YES;
    }
    if ([object isKindOfClass:[NSString class]]) {
        NSString *string = object;
        [output appendBytes:"\"" length:1];
        NSUInteger length = string.length;
        NSUInteger chunkStart = 0;
        for (NSUInteger i = 0; i < length; i++) {
            UniChar c = [string characterAtIndex:i];
            NSString *escape = nil;
            switch (c) {
                case '"': escape = @"\\\""; break;
                case '\\': escape = @"\\\\"; break;
                case '\b': escape = @"\\b"; break;
                case '\f': escape = @"\\f"; break;
                case '\n': escape = @"\\n"; break;
                case '\r': escape = @"\\r"; break;
                case '\t': escape = @"\\t"; break;
                default: break;
            }
            if (!escape && c >= 0x20) continue;
            if (i > chunkStart) {
                // Flush a complete UTF-16 range so surrogate pairs (Emoji)
                // are converted to UTF-8 together rather than one half at a time.
                NSString *chunk = [string substringWithRange:NSMakeRange(chunkStart, i - chunkStart)];
                [output appendData:[chunk dataUsingEncoding:NSUTF8StringEncoding]];
            }
            if (escape) {
                [output appendData:[escape dataUsingEncoding:NSUTF8StringEncoding]];
            } else {
                NSString *encoded = [NSString stringWithFormat:@"\\u%04x", (unsigned int)c];
                [output appendData:[encoded dataUsingEncoding:NSASCIIStringEncoding]];
            }
            chunkStart = i + 1;
        }
        if (chunkStart < length) {
            NSString *chunk = [string substringFromIndex:chunkStart];
            [output appendData:[chunk dataUsingEncoding:NSUTF8StringEncoding]];
        }
        [output appendBytes:"\"" length:1];
        return YES;
    }
    if ([object isKindOfClass:[NSNumber class]]) {
        double value = [object doubleValue];
        if (!isfinite(value)) return NO;
        NSString *encoded = nil;
        if (CFGetTypeID((__bridge CFTypeRef)object) == CFBooleanGetTypeID()) {
            encoded = [object boolValue] ? @"true" : @"false";
        } else {
            encoded = [object stringValue];
        }
        [output appendData:[encoded dataUsingEncoding:NSUTF8StringEncoding]];
        return YES;
    }
    if ([object isKindOfClass:[NSArray class]]) {
        [output appendBytes:"[" length:1];
        BOOL first = YES;
        for (id value in object) {
            if (!first) [output appendBytes:"," length:1];
            if (!ZCJSONWrite(value, output, depth + 1)) return NO;
            first = NO;
        }
        [output appendBytes:"]" length:1];
        return YES;
    }
    if ([object isKindOfClass:[NSDictionary class]]) {
        [output appendBytes:"{" length:1];
        NSArray *allKeys = [object allKeys];
        for (id key in allKeys) {
            if (![key isKindOfClass:[NSString class]]) return NO;
        }
        NSArray *keys = [allKeys sortedArrayUsingSelector:@selector(compare:)];
        BOOL first = YES;
        for (id key in keys) {
            if (!first) [output appendBytes:"," length:1];
            if (!ZCJSONWrite(key, output, depth + 1)) return NO;
            [output appendBytes:":" length:1];
            if (!ZCJSONWrite([object objectForKey:key], output, depth + 1)) return NO;
            first = NO;
        }
        [output appendBytes:"}" length:1];
        return YES;
    }
    return NO;
}

NSData *ZCJSONSerializeObject(id object) {
    NSMutableData *data = [NSMutableData data];
    if (![object isKindOfClass:[NSArray class]] && ![object isKindOfClass:[NSDictionary class]]) return nil;
    return ZCJSONWrite(object, data, 0) ? data : nil;
}

BOOL ZCJSONIsValidObject(id object) {
    return ZCJSONSerializeObject(object) != nil;
}
