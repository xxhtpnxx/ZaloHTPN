#import "HTBackup.h"

static const int kSchemaVersion = 4;           // phải khớp với HTStore.m
static NSString *const kLastKey = @"ZaloHTPN.lastBackup";

@implementation HTBackupInfo
@end

// Dấu nhận biết file của tweak ("ZTPN"). tests/test_backup.py đọc trực tiếp các chuỗi SQL dưới đây.
static const char *const kSeal =
    "CREATE TABLE files (name TEXT PRIMARY KEY, data BLOB NOT NULL);"
    "CREATE TABLE backup_info (made REAL NOT NULL);"
    "PRAGMA application_id = 1515475022;";

// Khách được nhận ra qua thời điểm tạo (chính xác tới phần nhỏ của giây), vì mã số dòng khác nhau giữa các máy.
static const char *const kMerge =
    "DROP TABLE IF EXISTS temp.lmap;"
    "DROP TABLE IF EXISTS temp.inc;"
    // Nhãn: ghép theo tên, thiếu thì thêm. Nhãn 0 luôn là nhãn mặc định.
    "INSERT INTO main.labels(name,rgb) SELECT bl.name,bl.rgb FROM b.labels bl WHERE bl.id<>0"
    " AND NOT EXISTS(SELECT 1 FROM main.labels m WHERE lower(m.name)=lower(bl.name));"
    "CREATE TEMP TABLE lmap AS SELECT bl.id AS old, CASE WHEN bl.id=0 THEN 0 ELSE"
    " (SELECT min(m.id) FROM main.labels m WHERE lower(m.name)=lower(bl.name)) END AS new FROM b.labels bl;"
    // Chỉ lấy khách chưa có, hoặc bản sao lưu mới hơn bản trên máy.
    "CREATE TEMP TABLE inc AS SELECT c.id AS old, c.created AS created,"
    " (SELECT min(m.id) FROM main.customers m WHERE m.created=c.created) AS cur, 0 AS isnew FROM b.customers c"
    " WHERE NOT EXISTS(SELECT 1 FROM main.customers m WHERE m.created=c.created AND m.updated>=c.updated);"
    "UPDATE inc SET isnew=1 WHERE cur IS NULL;"
    "INSERT INTO main.customers(name,phone,address,note,label,created,updated)"
    " SELECT c.name,c.phone,c.address,c.note,0,c.created,c.updated FROM b.customers c JOIN inc ON inc.old=c.id WHERE inc.isnew=1;"
    "UPDATE inc SET cur=(SELECT max(m.id) FROM main.customers m WHERE m.created=inc.created) WHERE isnew=1;"
    "UPDATE main.customers SET (name,phone,address,note,label,updated,thread_key,thread_title,thread_link,avatar)="
    "(SELECT c.name,c.phone,c.address,c.note,coalesce((SELECT new FROM lmap WHERE old=c.label),0),c.updated,"
    " c.thread_key,c.thread_title,c.thread_link,"
    " CASE WHEN EXISTS(SELECT 1 FROM b.files f WHERE f.name=c.avatar) THEN c.avatar ELSE '' END"
    " FROM b.customers c JOIN inc ON inc.old=c.id WHERE inc.cur=main.customers.id)"
    " WHERE id IN (SELECT cur FROM inc);"
    // Chat đã gắn với thẻ khác trên máy thì giữ nguyên thẻ đó.
    "UPDATE main.customers SET thread_key='',thread_title='',thread_link='' WHERE id IN (SELECT cur FROM inc) AND thread_key<>''"
    " AND EXISTS(SELECT 1 FROM main.customers o WHERE o.thread_key=main.customers.thread_key AND o.id<>main.customers.id"
    " AND o.id NOT IN (SELECT cur FROM inc));"
    "DELETE FROM main.photos WHERE customer IN (SELECT cur FROM inc);"
    "INSERT OR IGNORE INTO main.photos(file,customer,position) SELECT p.file,inc.cur,p.position"
    " FROM b.photos p JOIN inc ON inc.old=p.customer WHERE p.file IN (SELECT name FROM b.files);";

// Ghim và lịch hẹn, chỉ có trong file sao lưu của các bản mới.
static const char *const kMergeExtras =
    "INSERT OR REPLACE INTO main.extras(customer,pinned,due,what)"
    " SELECT inc.cur,e.pinned,e.due,e.what FROM b.extras e JOIN inc ON inc.old=e.customer;";

#pragma mark - Tiện ích

static NSError *HTFail(NSString *message, sqlite3 *db) {
    if (db) message = [message stringByAppendingFormat:@" (%s)", sqlite3_errmsg(db)];
    return [NSError errorWithDomain:@"ZaloHTPN" code:4 userInfo:@{NSLocalizedDescriptionKey: message}];
}

static BOOL HTExec(sqlite3 *db, const char *sql) { return sqlite3_exec(db, sql, NULL, NULL, NULL) == SQLITE_OK; }

/// Giá trị của câu lệnh trả về đúng một số; -1 nếu lỗi.
static double HTNumber(sqlite3 *db, const char *sql) {
    sqlite3_stmt *st = NULL;
    double v = -1;
    if (sqlite3_prepare_v2(db, sql, -1, &st, NULL) == SQLITE_OK && sqlite3_step(st) == SQLITE_ROW) v = sqlite3_column_double(st, 0);
    sqlite3_finalize(st);
    return v;
}

static BOOL HTRunPath(sqlite3 *db, const char *sql, NSString *path) {
    sqlite3_stmt *st = NULL;
    BOOL ok = NO;
    if (sqlite3_prepare_v2(db, sql, -1, &st, NULL) == SQLITE_OK) {
        sqlite3_bind_text(st, 1, path.fileSystemRepresentation, -1, SQLITE_TRANSIENT);
        ok = sqlite3_step(st) == SQLITE_DONE;
    }
    sqlite3_finalize(st);
    return ok;
}

/// Chỉ nhận tên file do tweak tạo, để file lạ không ghi được ra ngoài thư mục ảnh.
static BOOL HTSafeName(NSString *name) {
    return [name rangeOfString:@"^[0-9A-F-]{36}\\.jpg$" options:NSRegularExpressionSearch].location != NSNotFound;
}

static dispatch_queue_t HTBackupQueue(void) {
    static dispatch_queue_t q;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ q = dispatch_queue_create("zalohtpn.backup", dispatch_queue_attr_make_with_qos_class(NULL, QOS_CLASS_USER_INITIATED, 0)); });
    return q;
}

static NSURL *HTTemp(NSString *name) { return [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:name]; }

/// Mở file sao lưu để đọc và kiểm tra. NULL nếu không dùng được.
static sqlite3 *HTOpenBackup(NSURL *file, NSError **error) {
    sqlite3 *db = NULL;
    NSString *bad = nil;
    if (sqlite3_open_v2(file.fileSystemRepresentation, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX, NULL) != SQLITE_OK ||
        HTNumber(db, "PRAGMA application_id") != 1515475022) bad = @"Đây không phải file sao lưu của ZaloHTPN.";
    else if (HTNumber(db, "PRAGMA user_version") != kSchemaVersion) bad = @"File này được tạo bởi phiên bản ZaloHTPN khác. Bạn cập nhật tweak rồi thử lại.";
    else {
        sqlite3_stmt *st = NULL;
        BOOL ok = sqlite3_prepare_v2(db, "PRAGMA quick_check(1)", -1, &st, NULL) == SQLITE_OK && sqlite3_step(st) == SQLITE_ROW &&
                  !strcmp((const char *)sqlite3_column_text(st, 0) ?: "", "ok");
        sqlite3_finalize(st);
        if (!ok) bad = @"File sao lưu bị hỏng hoặc tải về chưa đủ.";
    }
    if (!bad) return db;
    sqlite3_close(db);
    if (error) *error = HTFail(bad, NULL);
    return NULL;
}

@implementation HTStore (Backup)

#pragma mark - Sao lưu

- (void)makeBackup:(void (^)(NSURL *, NSError *))done {
    NSError *error = nil;
    if (![self open:&error]) { done(nil, error); return; }
    NSDateFormatter *df = [NSDateFormatter new];
    df.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    df.dateFormat = @"yyyyMMdd-HHmmss";
    NSURL *file = HTTemp([NSString stringWithFormat:@"ZaloHTPN-%@.zalohtpn", [df stringFromDate:[NSDate date]]]);
    [NSFileManager.defaultManager removeItemAtURL:file error:nil];
    // Bản sao nhất quán của cơ sở dữ liệu, rồi chép ảnh vào ở nền.
    if (!HTRunPath(self.handle, "VACUUM INTO ?1", file.path)) { done(nil, HTFail(@"Không tạo được file", self.handle)); return; }
    dispatch_async(HTBackupQueue(), ^{
        NSError *failed = [HTStore embedPhotosInto:file];
        if (failed) [NSFileManager.defaultManager removeItemAtURL:file error:nil];
        dispatch_async(dispatch_get_main_queue(), ^{ done(failed ? nil : file, failed); });
    });
}

+ (NSError *)embedPhotosInto:(NSURL *)file {
    sqlite3 *db = NULL;
    NSError *error = nil;
    sqlite3_stmt *in = NULL, *names = NULL;
    if (sqlite3_open_v2(file.fileSystemRepresentation, &db, SQLITE_OPEN_READWRITE, NULL) != SQLITE_OK ||
        !HTExec(db, "PRAGMA journal_mode = DELETE; BEGIN") || !HTExec(db, kSeal) ||
        !HTExec(db, "INSERT INTO backup_info(made) VALUES((julianday('now') - 2440587.5) * 86400.0)") ||
        sqlite3_prepare_v2(db, "INSERT INTO files(name,data) VALUES(?1,?2)", -1, &in, NULL) != SQLITE_OK ||
        sqlite3_prepare_v2(db, "SELECT file FROM photos UNION SELECT avatar FROM customers WHERE avatar<>''", -1, &names, NULL) != SQLITE_OK)
        error = HTFail(@"Không ghi được file sao lưu", db);
    int rc = SQLITE_DONE;
    while (!error && (rc = sqlite3_step(names)) == SQLITE_ROW) {
        @autoreleasepool {
            NSString *name = @((const char *)sqlite3_column_text(names, 0) ?: "");
            NSData *data = [NSData dataWithContentsOfURL:[HTStore.photoDirectory URLByAppendingPathComponent:name]
                                                 options:NSDataReadingMappedIfSafe error:nil];
            if (!data.length) continue; // ảnh đã mất từ trước thì bỏ qua, không chặn việc sao lưu
            sqlite3_bind_text(in, 1, name.UTF8String, -1, SQLITE_TRANSIENT);
            sqlite3_bind_blob64(in, 2, data.bytes, data.length, SQLITE_TRANSIENT);
            if (sqlite3_step(in) != SQLITE_DONE) error = HTFail(@"Không ghi được ảnh, có thể máy hết dung lượng", db);
            sqlite3_reset(in);
        }
    }
    if (!error && rc != SQLITE_DONE) error = HTFail(@"Không đọc được danh sách ảnh", db);
    sqlite3_finalize(names);
    sqlite3_finalize(in);
    if (!error && !HTExec(db, "COMMIT")) error = HTFail(@"Không ghi được file sao lưu", db);
    if (sqlite3_close(db) != SQLITE_OK && !error) error = HTFail(@"Không đóng được file sao lưu", NULL);
    if (error) return error;
    // Đọc lại để chắc file dùng được trước khi đưa cho người dùng.
    sqlite3 *check = HTOpenBackup(file, &error);
    sqlite3_close(check);
    return error;
}

// Jailbreak rootless (Dopamine) mở quyền ghi vào /var/jb/var/mobile cho app có nạp tweak; /var/mobile thật thì không.
+ (NSURL *)filzaFolder { return [NSURL fileURLWithPath:@"/var/jb/var/mobile/Documents/HTPN-SaoLuu" isDirectory:YES]; }

- (NSURL *)keepInFilza:(NSURL *)file {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSURL *to = [HTStore.filzaFolder URLByAppendingPathComponent:file.lastPathComponent];
    if (![fm createDirectoryAtURL:HTStore.filzaFolder withIntermediateDirectories:YES attributes:nil error:nil]) return nil;
    if (![fm copyItemAtURL:file toURL:to error:nil]) {
        [fm removeItemAtURL:to error:nil]; // chép dở vì hết dung lượng
        return nil;
    }
    // So cỡ file để chắc đã chép đủ trước khi báo thành công.
    NSNumber *a = [fm attributesOfItemAtPath:file.path error:nil][NSFileSize], *b = [fm attributesOfItemAtPath:to.path error:nil][NSFileSize];
    return a && [a isEqual:b] ? to : nil;
}

- (NSArray<NSURL *> *)savedBackups {
    NSArray<NSURL *> *all = [NSFileManager.defaultManager contentsOfDirectoryAtURL:HTStore.filzaFolder includingPropertiesForKeys:nil
                                                                           options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
    NSMutableArray *mine = [NSMutableArray array];
    for (NSURL *u in all) if ([u.pathExtension isEqualToString:@"zalohtpn"]) [mine addObject:u];
    // Tên file có ngày giờ nên xếp theo tên cũng là xếp theo thời gian.
    [mine sortUsingComparator:^NSComparisonResult(NSURL *a, NSURL *b) { return [b.lastPathComponent compare:a.lastPathComponent]; }];
    return mine;
}

- (void)markBackedUp:(NSDate *)date { [NSUserDefaults.standardUserDefaults setObject:date forKey:kLastKey]; }

- (NSDate *)lastBackup {
    id d = [NSUserDefaults.standardUserDefaults objectForKey:kLastKey];
    return [d isKindOfClass:NSDate.class] ? d : nil;
}

- (BOOL)backupIsDue:(NSArray<HTCustomer *> *)all {
    NSDate *last = [self lastBackup];
    if (!all.count) return NO;
    if (!last) return YES;
    if (-last.timeIntervalSinceNow < 7 * 86400) return NO;
    for (HTCustomer *c in all) if ([c.updatedAt compare:last] == NSOrderedDescending) return YES;
    return NO;
}

#pragma mark - Khôi phục

- (void)inspectBackup:(NSURL *)file done:(void (^)(HTBackupInfo *, NSError *))done {
    dispatch_async(HTBackupQueue(), ^{
        NSError *error = nil;
        HTBackupInfo *info = nil;
        sqlite3 *db = HTOpenBackup(file, &error);
        if (db) {
            info = [HTBackupInfo new];
            info.customers = (NSInteger)HTNumber(db, "SELECT count(*) FROM customers");
            info.photos = (NSInteger)HTNumber(db, "SELECT count(*) FROM photos");
            info.date = [NSDate dateWithTimeIntervalSince1970:HTNumber(db, "SELECT made FROM backup_info")];
            if (info.customers < 0 || info.photos < 0) { info = nil; error = HTFail(@"File sao lưu thiếu dữ liệu.", NULL); }
            sqlite3_close(db);
        }
        dispatch_async(dispatch_get_main_queue(), ^{ done(info, error); });
    });
}

/// Ghi các ảnh còn thiếu ra thư mục ảnh. Chưa đụng tới dữ liệu khách.
+ (NSError *)extractPhotosFrom:(NSURL *)file {
    NSError *error = nil;
    sqlite3 *db = HTOpenBackup(file, &error);
    if (!db) return error;
    [NSFileManager.defaultManager createDirectoryAtURL:HTStore.photoDirectory withIntermediateDirectories:YES attributes:nil error:&error];
    sqlite3_stmt *st = NULL;
    int rc = SQLITE_DONE;
    if (!error && sqlite3_prepare_v2(db, "SELECT name,data FROM files", -1, &st, NULL) != SQLITE_OK) error = HTFail(@"File sao lưu thiếu ảnh", db);
    while (!error && (rc = sqlite3_step(st)) == SQLITE_ROW) {
        @autoreleasepool {
            NSString *name = @((const char *)sqlite3_column_text(st, 0) ?: "");
            if (!HTSafeName(name)) { error = HTFail(@"File sao lưu có tên ảnh không hợp lệ.", NULL); break; }
            NSURL *to = [HTStore.photoDirectory URLByAppendingPathComponent:name];
            if ([NSFileManager.defaultManager fileExistsAtPath:to.path]) continue;
            NSData *data = [NSData dataWithBytes:sqlite3_column_blob(st, 1) length:sqlite3_column_bytes(st, 1)];
            NSError *write = nil;
            if (![data writeToURL:to options:NSDataWritingAtomic error:&write]) error = write;
        }
    }
    if (!error && rc != SQLITE_DONE) error = HTFail(@"Đọc ảnh trong file sao lưu bị lỗi", db);
    sqlite3_finalize(st);
    sqlite3_close(db);
    return error;
}

- (void)restoreBackup:(NSURL *)file done:(void (^)(NSInteger, NSInteger, NSError *))done {
    NSError *error = nil;
    if (![self open:&error]) { done(0, 0, error); return; } // mở trước, vì lần mở đầu sẽ dọn ảnh lạ
    dispatch_async(HTBackupQueue(), ^{
        NSError *failed = [HTStore extractPhotosFrom:file];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (failed) { done(0, 0, failed); return; }
            NSInteger added = 0, updated = 0;
            NSError *merge = [self merge:file added:&added updated:&updated];
            [self reloadAfterRestore];
            done(added, updated, merge);
        });
    });
}

- (NSError *)merge:(NSURL *)file added:(NSInteger *)added updated:(NSInteger *)updated {
    sqlite3 *db = self.handle;
    if (!HTRunPath(db, "ATTACH DATABASE ?1 AS b", file.path)) return HTFail(@"Không mở được file sao lưu", db);
    NSError *error = nil;
    if (!HTExec(db, "BEGIN IMMEDIATE") || !HTExec(db, kMerge) ||
        (HTNumber(db, "SELECT count(*) FROM b.sqlite_master WHERE type='table' AND name='extras'") == 1 && !HTExec(db, kMergeExtras))) error = HTFail(@"Khôi phục lỗi, dữ liệu trên máy giữ nguyên", db);
    if (!error) {
        *added = (NSInteger)HTNumber(db, "SELECT count(*) FROM inc WHERE isnew=1");
        *updated = (NSInteger)HTNumber(db, "SELECT count(*) FROM inc WHERE isnew=0");
        if (!HTExec(db, "COMMIT")) error = HTFail(@"Khôi phục lỗi, dữ liệu trên máy giữ nguyên", db);
    }
    if (error) {
        HTExec(db, "ROLLBACK");
        *added = *updated = 0;
    }
    HTExec(db, "DROP TABLE IF EXISTS temp.lmap; DROP TABLE IF EXISTS temp.inc;");
    HTExec(db, "DETACH DATABASE b");
    return error;
}

@end
