#import "HTParser.h"

@implementation HTParsed
@end

// Các mẫu dưới đây được tests/test_parser.py đọc trực tiếp để kiểm tra.
static NSString *const kPhone = @"(?<![0-9])(?:\\+?84[ .-]?|0)(?:2(?:[ .-]?[0-9]){9}|[35789](?:[ .-]?[0-9]){8})(?![0-9])";
static NSString *const kNamePrefix = @"^\\s*(?:ten(?: khach| nguoi nhan)?|nguoi nhan|ho ten|ho va ten)\\s*[:\\-]\\s*";
static NSString *const kAddressPrefix = @"^\\s*(?:dia chi(?: nhan hang| giao hang| nhan| giao)?|d/c|dc)\\s*[:\\-]\\s*";
static NSString *const kPhoneLabel = @"(?:\\b(?:so dien thoai|dien thoai|sdt|dt|phone|tel)\\b\\s*[:\\-]?\\s*)$";
static NSString *const kStrong = @"\\b(?:phuong|quan|huyen|thi xa|thi tran|thanh pho|tinh lo|quoc lo|so nha|khu pho|chung cu|khu do thi|kdc|kdt|tphcm|hcm|sai gon|ha noi|da nang|hai phong|can tho|binh duong|dong nai|long an|[pq]\\.? ?[0-9]{1,2}|tp\\.? ?[a-z]+)\\b";
static NSString *const kWeak = @"\\b(?:duong|xa|tinh|ap|thon|ngo|ngach|hem|to|khu|toa|tang|lo|pho|chung|so)\\b";
static NSString *const kHouse = @"\\b[0-9]+[a-z]?(?:/[0-9]+[a-z]?)*\\s*,?\\s+[a-z]";

/// Dùng được từ nhiều thread.
static NSRegularExpression *HTRegex(NSString *pattern) {
    static NSMutableDictionary *cache;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ cache = [NSMutableDictionary dictionary]; });
    @synchronized (cache) {
        NSRegularExpression *re = cache[pattern];
        if (!re) {
            re = [NSRegularExpression regularExpressionWithPattern:pattern options:0 error:nil];
            cache[pattern] = re;
        }
        return re;
    }
}

NSString *HTFold(NSString *s) {
    NSString *f = [s.precomposedStringWithCanonicalMapping
        stringByFoldingWithOptions:NSDiacriticInsensitiveSearch | NSCaseInsensitiveSearch
                            locale:[NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"]];
    return [f stringByReplacingOccurrencesOfString:@"đ" withString:@"d"];
}

static NSUInteger HTCount(NSString *pattern, NSString *s) {
    return [HTRegex(pattern) numberOfMatchesInString:s options:0 range:NSMakeRange(0, s.length)];
}

static NSString *HTTrim(NSString *s) {
    NSMutableCharacterSet *set = [NSMutableCharacterSet whitespaceAndNewlineCharacterSet];
    [set addCharactersInString:@",;:-|"];
    return [s stringByTrimmingCharactersInSet:set];
}

/// Phần sau tiền tố ("tên: ..."), hoặc nil nếu không có tiền tố.
static NSString *HTAfterPrefix(NSString *pattern, NSString *line) {
    NSString *folded = HTFold(line);
    if (folded.length != line.length) return nil;
    NSTextCheckingResult *m = [HTRegex(pattern) firstMatchInString:folded options:0 range:NSMakeRange(0, folded.length)];
    if (!m) return nil;
    NSString *rest = HTTrim([line substringFromIndex:NSMaxRange(m.range)]);
    return rest.length ? rest : nil;
}

static NSString *HTNormalizePhone(NSString *raw) {
    NSCharacterSet *notDigit = [NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet;
    NSString *d = [[raw componentsSeparatedByCharactersInSet:notDigit] componentsJoinedByString:@""];
    return [d hasPrefix:@"84"] ? [@"0" stringByAppendingString:[d substringFromIndex:2]] : d;
}

NSArray<NSString *> *HTFindPhones(NSString *text) {
    NSMutableOrderedSet *out = [NSMutableOrderedSet orderedSet];
    if (text.length < 9) return @[];
    for (NSTextCheckingResult *m in [HTRegex(kPhone) matchesInString:text options:0 range:NSMakeRange(0, text.length)])
        [out addObject:HTNormalizePhone([text substringWithRange:m.range])];
    return out.array;
}

HTParsed *HTParseMessage(NSString *text) {
    HTParsed *out = [HTParsed new];
    NSMutableOrderedSet<NSString *> *phones = [NSMutableOrderedSet orderedSet];
    NSUInteger best = 0;
    BOOL explicitAddress = NO;

    NSString *normalized = text.precomposedStringWithCanonicalMapping;
    for (NSString *raw in [normalized componentsSeparatedByCharactersInSet:NSCharacterSet.newlineCharacterSet]) {
        NSMutableString *line = [raw mutableCopy];
        NSArray<NSTextCheckingResult *> *hits = [HTRegex(kPhone) matchesInString:line options:0 range:NSMakeRange(0, line.length)];
        for (NSTextCheckingResult *m in hits) [phones addObject:HTNormalizePhone([raw substringWithRange:m.range])];
        // Bỏ SĐT (và chữ "sđt:" đứng trước) khỏi dòng để không lẫn vào tên hay địa chỉ.
        for (NSTextCheckingResult *m in hits.reverseObjectEnumerator) {
            NSUInteger start = m.range.location;
            NSString *before = HTFold([line substringToIndex:start]);
            if (before.length == start) {
                NSTextCheckingResult *l = [HTRegex(kPhoneLabel) firstMatchInString:before options:0 range:NSMakeRange(0, start)];
                if (l) start = l.range.location;
            }
            [line replaceCharactersInRange:NSMakeRange(start, NSMaxRange(m.range) - start) withString:@" "];
        }
        NSString *clean = HTTrim(line);
        if (!clean.length) continue;

        NSString *name = HTAfterPrefix(kNamePrefix, clean);
        if (name) {
            if (!out.name) out.name = name;
            continue;
        }
        NSString *address = HTAfterPrefix(kAddressPrefix, clean);
        if (address) {
            if (!explicitAddress) out.address = address;
            explicitAddress = YES;
            continue;
        }
        if (explicitAddress) continue;
        NSString *folded = HTFold(clean);
        NSUInteger score = 2 * HTCount(kStrong, folded) + HTCount(kWeak, folded) + (HTCount(kHouse, folded) ? 1 : 0);
        if (score >= 3 && score > best) {
            best = score;
            out.address = clean;
        }
    }
    out.phones = phones.array;
    return out;
}
