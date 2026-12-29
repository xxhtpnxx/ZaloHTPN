#import "HTShare.h"
#import "HTParser.h"
#import <stdio.h>

NSString *const HTOtherApp = @"Messenger";
const BOOL HTIsZalo = YES;
static NSString *const kMe = @"zalo", *const kOther = @"mess";
static NSString *const kOffKey = @"ZaloHTPN.shareOff";
static CFAbsoluteTime gStart;

__attribute__((constructor)) static void HTShareInit(void) { gStart = CFAbsoluteTimeGetCurrent(); }

BOOL HTJustLaunched(void) { return CFAbsoluteTimeGetCurrent() - gStart < 8; }

static NSURL *HTFolder(void) {
    return [NSURL fileURLWithPath:@"/var/jb/var/mobile/Documents/HTPN-Chung" isDirectory:YES]; // cạnh thư mục sao lưu
}
static NSURL *HTPairFile(void) { return [HTFolder() URLByAppendingPathComponent:@"cap.json"]; }
static NSURL *HTListFile(NSString *app) { return [HTFolder() URLByAppendingPathComponent:[app stringByAppendingString:@".json"]]; }
static NSURL *HTFaces(NSString *app) { return [HTFolder() URLByAppendingPathComponent:[app stringByAppendingString:@"-anh"] isDirectory:YES]; }
static NSURL *HTRequestFile(NSString *app) { return [HTFolder() URLByAppendingPathComponent:[@"mo-" stringByAppendingString:app]]; }

/// Ghi ra file tạm cùng thư mục rồi đổi tên, để app kia không bao giờ đọc phải file dở.
static BOOL HTWrite(NSData *data, NSURL *file) {
    if (!data) return NO;
    NSURL *tmp = [file URLByAppendingPathExtension:@"tmp"];
    if (![data writeToURL:tmp options:NSDataWritingFileProtectionCompleteUntilFirstUserAuthentication error:nil]) return NO;
    return rename(tmp.fileSystemRepresentation, file.fileSystemRepresentation) == 0;
}

static dispatch_queue_t HTShareQueue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("htpn.share", DISPATCH_QUEUE_SERIAL); });
    return q;
}

static NSUInteger gExported = NSUIntegerMax;

BOOL HTSharing(void) { return ![NSUserDefaults.standardUserDefaults boolForKey:kOffKey]; }

void HTSetSharing(BOOL on) {
    [NSUserDefaults.standardUserDefaults setBool:!on forKey:kOffKey];
    gExported = NSUIntegerMax;
    if (on) { HTShareExport(); return; }
    dispatch_async(HTShareQueue(), ^{
        [NSFileManager.defaultManager removeItemAtURL:HTListFile(kMe) error:nil];
        [NSFileManager.defaultManager removeItemAtURL:HTFaces(kMe) error:nil];
        // Cả hai app cùng tắt thì xóa luôn danh sách cặp đã gộp, vì trong đó có SĐT.
        if (![NSFileManager.defaultManager fileExistsAtPath:HTListFile(kOther).path]) [NSFileManager.defaultManager removeItemAtURL:HTPairFile() error:nil];
    });
}

void HTShareExport(void) {
    if (!HTSharing() || gExported == HTStore.shared.revision) return;
    NSArray<HTCustomer *> *all = [HTStore.shared allCustomers:nil];
    if (!all) return;
    gExported = HTStore.shared.revision;
    NSMutableArray *labels = [NSMutableArray array], *people = [NSMutableArray array];
    for (HTLabel *l in HTStore.shared.labels) [labels addObject:@{@"id": @(l.rowID), @"name": l.name, @"rgb": @(l.rgb)}];
    NSMutableSet *faces = [NSMutableSet set];
    for (HTCustomer *c in all) {
        if (c.avatar.length) [faces addObject:c.avatar];
        [people addObject:@{
            @"id": @(c.rowID), @"name": c.name, @"phone": c.phone, @"address": c.address, @"note": c.note,
            @"label": @([HTStore.shared labelWithID:c.labelID].rowID), @"avatar": c.avatar,
            @"created": @(c.createdAt.timeIntervalSince1970), @"updated": @(c.updatedAt.timeIntervalSince1970),
            @"pinned": @(c.pinned), @"due": @(c.dueAt ? c.dueAt.timeIntervalSince1970 : 0), @"dueText": c.dueText,
            @"chat": c.threadTitle.length ? c.threadTitle : c.threadKey.length ? @"·" : @"",
        }];
    }
    NSData *json = [NSJSONSerialization dataWithJSONObject:@{@"version": @1, @"labels": labels, @"customers": people} options:0 error:nil];

    // Cho phép chạy nốt khi người dùng vừa chuyển sang app kia.
    UIApplication *app = UIApplication.sharedApplication;
    __block UIBackgroundTaskIdentifier task = UIBackgroundTaskInvalid;
    void (^end)(void) = ^{
        if (task == UIBackgroundTaskInvalid) return;
        [app endBackgroundTask:task];
        task = UIBackgroundTaskInvalid;
    };
    task = [app beginBackgroundTaskWithName:@"htpn.share" expirationHandler:end];
    dispatch_group_t group = dispatch_group_create();
    dispatch_group_async(group, HTShareQueue(), ^{
        NSFileManager *fm = NSFileManager.defaultManager;
        [fm createDirectoryAtURL:HTFaces(kMe) withIntermediateDirectories:YES attributes:nil error:nil];
        HTWrite(json, HTListFile(kMe));
        for (NSURL *u in [fm contentsOfDirectoryAtURL:HTFaces(kMe) includingPropertiesForKeys:nil options:0 error:nil])
            if (![faces containsObject:u.lastPathComponent]) [fm removeItemAtURL:u error:nil];
    });
    for (NSString *file in faces) { // ảnh đại diện nhỏ; ảnh khác trong thẻ không chép
        NSURL *to = [HTFaces(kMe) URLByAppendingPathComponent:file];
        if ([NSFileManager.defaultManager fileExistsAtPath:to.path]) continue;
        dispatch_group_enter(group);
        HTPhotoLoad(file, 260, ^(UIImage *image) {
            UIImage *clean = image;
            dispatch_async(HTShareQueue(), ^{
                if (clean) HTWrite(UIImageJPEGRepresentation(clean, 0.85), to);
                dispatch_group_leave(group);
            });
        });
    }
    dispatch_group_notify(group, dispatch_get_main_queue(), end);
}

#pragma mark - Đọc của app kia

static NSString *HTText(NSDictionary *d, NSString *key) {
    id v = d[key];
    return [v isKindOfClass:NSString.class] ? v : @"";
}
static double HTNumberIn(NSDictionary *d, NSString *key) {
    id v = d[key];
    return [v isKindOfClass:NSNumber.class] ? [v doubleValue] : 0;
}

/// Nhãn của app kia ứng với nhãn nào bên này: cùng tên, hoặc cùng là một trong 5 nhãn có sẵn.
static int64_t HTMapLabel(HTLabel *theirs) {
    NSArray<HTLabel *> *mine = HTStore.shared.labels;
    for (HTLabel *l in mine) if ([HTFold(l.name) isEqualToString:HTFold(theirs.name)]) return l.rowID;
    if (theirs.rowID <= 4) for (HTLabel *l in mine) if (l.rowID == theirs.rowID) return l.rowID;
    return -100 - theirs.rowID; // chỉ hiện ở Đang theo
}

NSArray<HTCustomer *> *HTShareOther(void) {
    if (!HTSharing()) return nil;
    NSData *data = [NSData dataWithContentsOfURL:HTListFile(kOther)];
    NSDictionary *root = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    if (![root isKindOfClass:NSDictionary.class] || ![root[@"customers"] isKindOfClass:NSArray.class] || ![root[@"labels"] isKindOfClass:NSArray.class]) return nil;
    NSMutableDictionary<NSNumber *, HTLabel *> *labels = [NSMutableDictionary dictionary];
    for (NSDictionary *d in root[@"labels"]) {
        if (![d isKindOfClass:NSDictionary.class]) continue;
        HTLabel *l = [HTLabel new];
        l.rowID = (int64_t)HTNumberIn(d, @"id");
        l.name = HTText(d, @"name");
        l.rgb = (uint32_t)HTNumberIn(d, @"rgb") & 0xFFFFFF;
        labels[@(l.rowID)] = l;
    }
    HTLabel *unknown = [HTStore.shared labelWithID:HTDefaultLabelID];
    NSMutableArray *out = [NSMutableArray array];
    for (NSDictionary *d in root[@"customers"]) {
        if (![d isKindOfClass:NSDictionary.class]) continue;
        HTCustomer *c = [HTCustomer new];
        c.rowID = (int64_t)HTNumberIn(d, @"id");
        c.name = HTText(d, @"name");
        c.phone = HTText(d, @"phone");
        c.address = HTText(d, @"address");
        c.note = HTText(d, @"note");
        c.threadTitle = HTText(d, @"chat");
        c.pinned = HTNumberIn(d, @"pinned") != 0;
        double due = HTNumberIn(d, @"due");
        c.dueAt = due > 0 ? [NSDate dateWithTimeIntervalSince1970:due] : nil;
        c.dueText = HTText(d, @"dueText");
        c.createdAt = [NSDate dateWithTimeIntervalSince1970:HTNumberIn(d, @"created")];
        c.updatedAt = [NSDate dateWithTimeIntervalSince1970:HTNumberIn(d, @"updated")];
        c.foreignLabel = labels[@((int64_t)HTNumberIn(d, @"label"))] ?: unknown;
        c.labelID = HTMapLabel(c.foreignLabel);
        NSString *face = HTText(d, @"avatar").lastPathComponent;
        if (face.length) c.avatar = [HTFaces(kOther) URLByAppendingPathComponent:face].path;
        [out addObject:c];
    }
    return out;
}

#pragma mark - Gộp khách trùng

static NSDictionary *HTDecisions(void) {
    NSData *data = [NSData dataWithContentsOfURL:HTPairFile()];
    NSDictionary *d = data ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
    return [d isKindOfClass:NSDictionary.class] ? d : @{};
}

/// Khóa viết theo thứ tự Mess rồi Zalo để hai app hiểu như nhau.
static NSString *HTPairKey(HTCustomer *mine, HTCustomer *other) {
    HTCustomer *m = HTIsZalo ? other : mine, *z = HTIsZalo ? mine : other;
    return [NSString stringWithFormat:@"m%lld-z%lld", m.rowID, z.rowID];
}

static NSString *HTCommonPhone(HTCustomer *a, HTCustomer *b) {
    NSArray *theirs = HTFindPhones(b.phone);
    for (NSString *n in HTFindPhones(a.phone)) if ([theirs containsObject:n]) return n;
    return nil;
}

NSArray<NSArray<HTCustomer *> *> *HTSharePairs(NSArray<HTCustomer *> *mine, NSArray<HTCustomer *> *other) {
    NSDictionary *known = HTDecisions();
    NSMutableSet<NSNumber *> *used = [NSMutableSet set];
    for (HTCustomer *a in mine) {
        a.twin = nil;
        for (HTCustomer *b in other) {
            NSDictionary *k = known[HTPairKey(a, b)];
            if (![k isKindOfClass:NSDictionary.class] || HTNumberIn(k, @"same") != 1 || [used containsObject:@(b.rowID)]) continue;
            // Khôi phục dữ liệu có thể làm mã khách đổi chủ: số dùng lúc gộp phải còn ở ít nhất một thẻ.
            NSString *phone = HTText(k, @"phone");
            if (![HTFindPhones(a.phone) containsObject:phone] && ![HTFindPhones(b.phone) containsObject:phone]) continue;
            a.twin = b;
            [used addObject:@(b.rowID)];
            break;
        }
    }
    NSMutableArray *ask = [NSMutableArray array];
    for (HTCustomer *a in mine) {
        if (a.twin || !a.phone.length) continue;
        for (HTCustomer *b in other) {
            if ([used containsObject:@(b.rowID)]) continue;
            NSString *phone = HTCommonPhone(a, b);
            NSDictionary *k = known[HTPairKey(a, b)];
            BOOL answered = [k isKindOfClass:NSDictionary.class] && [HTText(k, @"phone") isEqualToString:phone ?: @""];
            if (phone && !answered) [ask addObject:@[a, b]];
        }
    }
    return ask;
}

BOOL HTShareSetSame(HTCustomer *mine, HTCustomer *other, BOOL same) {
    NSMutableDictionary *d = [HTDecisions() mutableCopy];
    NSString *key = HTPairKey(mine, other);
    NSString *phone = HTCommonPhone(mine, other) ?: ([d[key] isKindOfClass:NSDictionary.class] ? HTText(d[key], @"phone") : @"");
    d[key] = @{@"same": @(same ? 1 : 0), @"phone": phone};
    return HTWrite([NSJSONSerialization dataWithJSONObject:d options:0 error:nil], HTPairFile());
}

#pragma mark - Chuyển app

static NSString *const kOtherBundle = @"com.facebook.Messenger";
static NSString *gOpened = @"chưa thử";

/// Mở đúng app theo mã, không qua link: máy có thể cài thêm bản nhân đôi (Zalo2…) cùng nhận một link.
static void HTOpenByID(NSString *bundle) {
    Class ws = NSClassFromString(@"LSApplicationWorkspace");
    SEL shared = NSSelectorFromString(@"defaultWorkspace"), open = NSSelectorFromString(@"openApplicationWithBundleID:");
    id space = [ws respondsToSelector:shared] ? ((id (*)(id, SEL))[ws methodForSelector:shared])(ws, shared) : nil;
    if ([space respondsToSelector:open]) ((BOOL (*)(id, SEL, id))[space methodForSelector:open])(space, open, bundle);
}

/// Thử lần lượt từng cách; sau 1,2 giây mà app này vẫn đang mở thì coi như cách đó không được.
static void HTTrySwitch(NSArray *steps, NSUInteger i, void (^failed)(void)) {
    if (i >= steps.count) { gOpened = @"không cách nào được"; failed(); return; }
    void (^step)(void (^)(void)) = steps[i];
    step(^{
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (UIApplication.sharedApplication.applicationState == UIApplicationStateActive) { HTTrySwitch(steps, i + 1, failed); return; }
            gOpened = [NSString stringWithFormat:@"cách %lu", (unsigned long)i + 1];
        });
    });
}

void HTShareOpen(HTCustomer *c, BOOL card, UIViewController *from) {
    NSDictionary *d = @{@"id": @(c.rowID), @"card": @(card), @"time": @(NSDate.date.timeIntervalSince1970)};
    if (!HTWrite([NSJSONSerialization dataWithJSONObject:d options:0 error:nil], HTRequestFile(kOther))) {
        HTShowError(from, @"Không ghi được vào thư mục chung", nil);
        return;
    }
    HTTrySwitch(@[
        ^(void (^done)(void)) { HTOpenByID(kOtherBundle); done(); },
        ^(void (^done)(void)) {
            [UIApplication.sharedApplication openURL:[NSURL URLWithString:@"fb-messenger://"] options:@{} completionHandler:^(BOOL ok) { done(); }];
        },
    ], 0, ^{
        HTShowError(from, [NSString stringWithFormat:@"Không tự chuyển sang %@ được. Bạn mở %@ trong vòng 1 phút, tweak sẽ tự vào đúng chat.", HTOtherApp, HTOtherApp], nil);
    });
}

BOOL HTShareTakeRequest(int64_t *rowID, BOOL *card) {
    NSURL *file = HTRequestFile(kMe);
    NSData *data = [NSData dataWithContentsOfURL:file];
    if (!data) return NO;
    [NSFileManager.defaultManager removeItemAtURL:file error:nil];
    NSDictionary *d = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![d isKindOfClass:NSDictionary.class] || !HTSharing()) return NO;
    double age = NSDate.date.timeIntervalSince1970 - HTNumberIn(d, @"time");
    if (age < -5 || age > 60) return NO; // yêu cầu cũ, bỏ
    *rowID = (int64_t)HTNumberIn(d, @"id");
    *card = HTNumberIn(d, @"card") != 0;
    return YES;
}

NSString *HTShareLog(void) {
    NSFileManager *fm = NSFileManager.defaultManager;
    return [NSString stringWithFormat:@"Xem chung: %@, file của app này: %@, file của %@: %@, đọc được %lu khách, chuyển app: %@\n", HTSharing() ? @"bật" : @"tắt",
            [fm fileExistsAtPath:HTListFile(kMe).path] ? @"có" : @"KHÔNG", HTOtherApp,
            [fm fileExistsAtPath:HTListFile(kOther).path] ? @"có" : @"KHÔNG", (unsigned long)HTShareOther().count, gOpened];
}
