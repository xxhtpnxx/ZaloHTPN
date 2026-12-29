#import "HTHistory.h"
#import "HTDBScan.h"
#import "HTPhoneScan.h"
#import "HTParser.h"
#import <dlfcn.h>
#import <sys/clonefile.h>

static NSString *gLog = @"chưa quét";

@interface HTScanContext : NSObject {
@public
    NSMutableDictionary<NSString *, NSNumber *> *numbers;
    NSMutableString *log;
    NSArray<NSString *> *ids;
    NSString *me;
    BOOL group;
}
@end
@implementation HTScanContext
@end

HTSender HTMergeSender(NSNumber *old, HTSender side) {
    HTSender o = old.integerValue;
    // Biết bên nào rồi thì không để "không rõ" ghi đè; số mình từng gửi thì luôn tính là của mình.
    if (!old || o == HTSenderUnknown) return side;
    return side == HTSenderMe && (o == HTSenderCustomer) ? HTSenderMe : o;
}

static void HTOnText(void *ctx, const char *text, const char *sender) {
    @autoreleasepool {
        HTScanContext *c = (__bridge HTScanContext *)ctx;
        NSArray *phones = HTFindPhones(@(text) ?: @"");
        if (!phones.count) return;
        NSString *who = sender ? @(sender) : nil;
        HTSender side = HTSenderUnknown;
        if (who.length && [who isEqualToString:c->me]) side = HTSenderMe;
        else if (who.length && !c->group && ([c->ids containsObject:who] || c->me.length)) side = HTSenderCustomer; // chat 1-1: không phải mình thì là khách
        for (NSString *n in phones) c->numbers[n] = @(HTMergeSender(c->numbers[n], side));
    }
}

static void HTOnLog(void *ctx, const char *line) {
    HTScanContext *c = (__bridge HTScanContext *)ctx;
    if (c->log.length < 6000) [c->log appendFormat:@"    %@\n", @(line) ?: @"?"];
}

@implementation HTHistory

+ (NSString *)log { @synchronized (self) { return gLog; } }

/// Vùng dữ liệu của app và các vùng dùng chung mà app được cấp.
+ (NSArray<NSURL *> *)roots {
    NSMutableArray *out = [NSMutableArray arrayWithObject:[NSURL fileURLWithPath:NSHomeDirectory()]];
    CFTypeRef (*create)(CFAllocatorRef) = dlsym(RTLD_DEFAULT, "SecTaskCreateFromSelf");
    CFTypeRef (*copy)(CFTypeRef, CFStringRef, CFErrorRef *) = dlsym(RTLD_DEFAULT, "SecTaskCopyValueForEntitlement");
    CFTypeRef task = create && copy ? create(NULL) : NULL;
    if (!task) return out;
    id groups = CFBridgingRelease(copy(task, CFSTR("com.apple.security.application-groups"), NULL));
    CFRelease(task);
    if ([groups isKindOfClass:NSArray.class]) for (NSString *g in groups) {
        NSURL *u = [NSFileManager.defaultManager containerURLForSecurityApplicationGroupIdentifier:g];
        if (u) [out addObject:u];
    }
    return out;
}

+ (NSArray<NSURL *> *)databases {
    NSMutableArray<NSDictionary *> *found = [NSMutableArray array];
    NSSet *ext = [NSSet setWithArray:@[@"db", @"sqlite", @"sqlite3", @"sqlitedb"]];
    for (NSURL *root in [self roots]) {
        NSDirectoryEnumerator *e = [NSFileManager.defaultManager enumeratorAtURL:root includingPropertiesForKeys:@[NSURLFileSizeKey, NSURLIsRegularFileKey]
                                                                         options:0 errorHandler:^BOOL(NSURL *u, NSError *err) { return YES; }];
        for (NSURL *u in e) {
            if ([u.lastPathComponent hasSuffix:@"HTPN"]) { [e skipDescendants]; continue; } // dữ liệu của chính tweak
            if (![ext containsObject:u.pathExtension.lowercaseString]) continue;
            NSNumber *size = nil, *regular = nil;
            [u getResourceValue:&size forKey:NSURLFileSizeKey error:nil];
            [u getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nil];
            if (regular.boolValue && size.longLongValue >= 16384) [found addObject:@{@"u": u, @"s": size}];
        }
    }
    [found sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) { return [b[@"s"] compare:a[@"s"]]; }];
    return [[found valueForKey:@"u"] subarrayWithRange:NSMakeRange(0, MIN(found.count, 40u))];
}

/// Quét một file trên bản sao tạm. Không mở file gốc: app chủ dùng bộ SQLite riêng, và chỉ cần tiến trình này
/// mở rồi đóng file gốc là khóa của app chủ bị nhả, có thể làm hỏng dữ liệu. clonefile sao theo đường dẫn nên không mở file.
+ (int)scanFile:(NSURL *)file context:(HTScanContext *)c {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *dir = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:[@"htscan-" stringByAppendingString:NSUUID.UUID.UUIDString]];
    if (![fm createDirectoryAtURL:dir withIntermediateDirectories:YES attributes:nil error:nil]) return -2;
    NSString *copy = [dir URLByAppendingPathComponent:@"c.db"].path;
    int matched = -2;
    if (clonefile(file.fileSystemRepresentation, copy.fileSystemRepresentation, 0) == 0) {
        clonefile([file.path stringByAppendingString:@"-wal"].fileSystemRepresentation, [copy stringByAppendingString:@"-wal"].fileSystemRepresentation, 0);
        const char *ids[8];
        int n = 0;
        for (NSString *i in c->ids) if (n < 8) ids[n++] = i.UTF8String;
        matched = ht_db_scan(copy.fileSystemRepresentation, ids, n, HTOnText, HTOnLog, (__bridge void *)c);
    }
    [fm removeItemAtURL:dir error:nil];
    return matched;
}

/// Bản sao có thể sót lại nếu app bị tắt giữa chừng.
+ (void)removeLeftovers {
    NSURL *tmp = [NSURL fileURLWithPath:NSTemporaryDirectory()];
    for (NSURL *u in [NSFileManager.defaultManager contentsOfDirectoryAtURL:tmp includingPropertiesForKeys:nil options:0 error:nil])
        if ([u.lastPathComponent hasPrefix:@"htscan-"]) [NSFileManager.defaultManager removeItemAtURL:u error:nil];
}

+ (void)scan:(HTThread *)thread done:(void (^)(NSDictionary<NSString *, NSNumber *> *))done {
    static dispatch_queue_t queue;
    static NSMutableArray<NSURL *> *useful; // file từng có tin của một đoạn chat nào đó, chỉ dùng trong queue
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        queue = dispatch_queue_create("htpn.history", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_UTILITY, 0));
        useful = [NSMutableArray array];
        dispatch_async(queue, ^{ [self removeLeftovers]; });
    });
    HTScanContext *c = [HTScanContext new];
    c->numbers = [NSMutableDictionary dictionary];
    c->log = [NSMutableString string];
    c->ids = thread.ids;
    c->me = thread.myID;
    c->group = thread.isGroup;
    if (!c->ids.count) { done(@{}); return; }
    dispatch_async(queue, ^{
        CFAbsoluteTime start = CFAbsoluteTimeGetCurrent();
        BOOL (^run)(NSArray *) = ^BOOL(NSArray<NSURL *> *files) {
            BOOL any = NO;
            for (NSURL *f in files) {
                @autoreleasepool {
                    [c->log appendFormat:@"  %@\n", f.lastPathComponent];
                    int m = [self scanFile:f context:c];
                    if (m == -1) [c->log appendString:@"    mã hóa hoặc không đọc được\n"];
                    if (m == -2) [c->log appendString:@"    không sao được\n"];
                    if (m > 0) { any = YES; if (![useful containsObject:f]) [useful addObject:f]; }
                }
            }
            return any;
        };
        if (!run([useful copy])) run([self databases]);
        [c->log insertString:[NSString stringWithFormat:@"%.1f giây, thấy %lu số\n", CFAbsoluteTimeGetCurrent() - start, (unsigned long)c->numbers.count] atIndex:0];
        // Tên file, tên bảng có thể chứa mã tài khoản: che các dãy số dài.
        NSString *safe = [c->log stringByReplacingOccurrencesOfString:@"[0-9]{5,}" withString:@"#" options:NSRegularExpressionSearch range:NSMakeRange(0, c->log.length)];
        @synchronized (self) { gLog = safe; }
        dispatch_async(dispatch_get_main_queue(), ^{ done(c->numbers); });
    });
}

@end
