#import "HTStore.h"
#import <sqlite3.h>

@implementation HTLabel
@end

@implementation HTCustomer
- (instancetype)init {
    if ((self = [super init])) {
        _name = @""; _phone = @""; _address = @""; _note = @"";
        _threadKey = @""; _threadTitle = @""; _threadLink = @""; _avatar = @""; _dueText = @"";
        _photos = @[];
        _labelID = HTDefaultLabelID;
        _createdAt = [NSDate date];
        _updatedAt = _createdAt;
    }
    return self;
}
@end

// tests/test_schema.py đọc trực tiếp các chuỗi SQL này.
static const char *const kSchemaV1 =
    "CREATE TABLE IF NOT EXISTS customers ("
    "id INTEGER PRIMARY KEY AUTOINCREMENT,"
    "name TEXT NOT NULL, phone TEXT NOT NULL, address TEXT NOT NULL, note TEXT NOT NULL,"
    "label INTEGER NOT NULL, created REAL NOT NULL, updated REAL NOT NULL);";
static const char *const kSchemaV2 =
    "ALTER TABLE customers ADD COLUMN thread_key TEXT NOT NULL DEFAULT '';"
    "ALTER TABLE customers ADD COLUMN thread_title TEXT NOT NULL DEFAULT '';"
    "CREATE TABLE labels (id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, rgb INTEGER NOT NULL);"
    "INSERT INTO labels(id,name,rgb) VALUES"
    "(0,'Mới',0x0A7AFF),(1,'Đang tư vấn',0xF08C00),(2,'Đã chốt',0x2FA84F),(3,'Đã giao',0x7A7F87),(4,'Bom hàng',0xE03B3B);"
    "CREATE TABLE photos (file TEXT PRIMARY KEY, customer INTEGER NOT NULL, position INTEGER NOT NULL);"
    "CREATE INDEX photos_customer ON photos(customer);"
    "PRAGMA user_version = 2;";
static const char *const kSchemaV3 =
    "ALTER TABLE customers ADD COLUMN thread_link TEXT NOT NULL DEFAULT '';"
    "PRAGMA user_version = 3;";
static const char *const kSchemaV4 =
    "ALTER TABLE customers ADD COLUMN avatar TEXT NOT NULL DEFAULT '';"
    "PRAGMA user_version = 4;";

// Bảng thêm sau, không đổi user_version để file sao lưu của các bản trước vẫn dùng được. File sao lưu mới có sẵn bảng này.
static const char *const kExtras =
    "CREATE TABLE IF NOT EXISTS extras (customer INTEGER PRIMARY KEY, pinned INTEGER NOT NULL, due REAL NOT NULL, what TEXT NOT NULL);";

static void HTBind(sqlite3_stmt *st, int i, NSString *s) {
    sqlite3_bind_text(st, i, (s ?: @"").UTF8String, -1, SQLITE_TRANSIENT);
}

static NSString *HTColumn(sqlite3_stmt *st, int i) {
    const char *c = (const char *)sqlite3_column_text(st, i);
    return (c ? [NSString stringWithUTF8String:c] : nil) ?: @"";
}

@implementation HTStore {
    sqlite3 *_db;
    NSArray<HTLabel *> *_labels;
}

+ (instancetype)shared {
    static HTStore *store;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ store = [HTStore new]; });
    return store;
}

+ (NSURL *)directory {
    NSURL *support = [NSFileManager.defaultManager URLsForDirectory:NSApplicationSupportDirectory
                                                          inDomains:NSUserDomainMask].firstObject;
    return [support URLByAppendingPathComponent:@"ZaloHTPN" isDirectory:YES];
}

+ (NSURL *)photoDirectory { return [[self directory] URLByAppendingPathComponent:@"photos" isDirectory:YES]; }

- (BOOL)fail:(NSError **)error {
    if (error) {
        NSString *msg = _db ? @(sqlite3_errmsg(_db)) : @"Không mở được dữ liệu";
        *error = [NSError errorWithDomain:@"ZaloHTPN" code:1
                                 userInfo:@{NSLocalizedDescriptionKey: msg}];
    }
    return NO;
}

- (sqlite3 *)handle { return _db; }

- (void)reloadAfterRestore {
    _labels = nil;
    _revision++;
    [self removeOrphanPhotos];
}

- (BOOL)exec:(const char *)sql { return sqlite3_exec(_db, sql, NULL, NULL, NULL) == SQLITE_OK; }

- (BOOL)rollback:(NSError **)error {
    [self fail:error];
    [self exec:"ROLLBACK"];
    return NO;
}

- (BOOL)open:(NSError **)error {
    if (_db) return YES;
    NSFileManager *fm = NSFileManager.defaultManager;
    if (![fm createDirectoryAtURL:HTStore.photoDirectory withIntermediateDirectories:YES attributes:nil error:error]) return NO;

    NSString *path = [HTStore.directory URLByAppendingPathComponent:@"customers.sqlite"].path;
    int flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX |
                SQLITE_OPEN_FILEPROTECTION_COMPLETEUNTILFIRSTUSERAUTHENTICATION;
    if (sqlite3_open_v2(path.fileSystemRepresentation, &_db, flags, NULL) != SQLITE_OK || ![self migrate] || ![self exec:kExtras]) {
        [self fail:error];
        sqlite3_close(_db);
        _db = NULL;
        return NO;
    }
    [self removeOrphanPhotos];
    return YES;
}

- (BOOL)migrate {
    sqlite3_stmt *st = NULL;
    if (sqlite3_prepare_v2(_db, "PRAGMA user_version", -1, &st, NULL) != SQLITE_OK) return NO;
    int version = sqlite3_step(st) == SQLITE_ROW ? sqlite3_column_int(st, 0) : -1;
    sqlite3_finalize(st);
    if (version < 0) return NO;
    if (version >= 4) return YES;
    if (![self exec:"BEGIN IMMEDIATE"]) return NO;
    if (version < 2 && !([self exec:kSchemaV1] && [self exec:kSchemaV2])) return NO;
    if (version < 3 && ![self exec:kSchemaV3]) return NO;
    return [self exec:kSchemaV4] && [self exec:"COMMIT"];
}

/// Ảnh đã chọn nhưng không lưu (bấm Hủy, app bị tắt) được dọn ở lần mở sau.
- (void)removeOrphanPhotos {
    sqlite3_stmt *st = NULL;
    if (sqlite3_prepare_v2(_db, "SELECT file FROM photos UNION SELECT avatar FROM customers", -1, &st, NULL) != SQLITE_OK) return;
    NSMutableSet *known = [NSMutableSet set];
    int rc;
    while ((rc = sqlite3_step(st)) == SQLITE_ROW) [known addObject:HTColumn(st, 0)];
    sqlite3_finalize(st);
    if (rc != SQLITE_DONE) return; // đọc chưa hết thì không được xóa gì
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSURL *url in [fm contentsOfDirectoryAtURL:HTStore.photoDirectory includingPropertiesForKeys:nil options:0 error:nil])
        if (![known containsObject:url.lastPathComponent]) [fm removeItemAtURL:url error:nil];
}

#pragma mark - Khách

- (NSArray<HTCustomer *> *)allCustomers:(NSError **)error {
    if (![self open:error]) return nil;
    sqlite3_stmt *st = NULL;
    NSMutableDictionary<NSNumber *, NSMutableArray *> *photos = [NSMutableDictionary dictionary];
    if (sqlite3_prepare_v2(_db, "SELECT customer,file FROM photos ORDER BY customer,position", -1, &st, NULL) != SQLITE_OK) {
        [self fail:error];
        return nil;
    }
    int rc;
    while ((rc = sqlite3_step(st)) == SQLITE_ROW) {
        NSNumber *k = @(sqlite3_column_int64(st, 0));
        if (!photos[k]) photos[k] = [NSMutableArray array];
        [photos[k] addObject:HTColumn(st, 1)];
    }
    if (rc != SQLITE_DONE) [self fail:error];
    sqlite3_finalize(st);
    if (rc != SQLITE_DONE) return nil;

    if (sqlite3_prepare_v2(_db, "SELECT id,name,phone,address,note,label,created,updated,thread_key,thread_title,thread_link,avatar,"
                                "coalesce(e.pinned,0),coalesce(e.due,0),coalesce(e.what,'') "
                                "FROM customers LEFT JOIN extras e ON e.customer=customers.id ORDER BY updated DESC", -1, &st, NULL) != SQLITE_OK) {
        [self fail:error];
        return nil;
    }
    NSMutableArray *out = [NSMutableArray array];
    while ((rc = sqlite3_step(st)) == SQLITE_ROW) {
        HTCustomer *c = [HTCustomer new];
        c.rowID = sqlite3_column_int64(st, 0);
        c.name = HTColumn(st, 1);
        c.phone = HTColumn(st, 2);
        c.address = HTColumn(st, 3);
        c.note = HTColumn(st, 4);
        c.labelID = sqlite3_column_int64(st, 5);
        c.createdAt = [NSDate dateWithTimeIntervalSince1970:sqlite3_column_double(st, 6)];
        c.updatedAt = [NSDate dateWithTimeIntervalSince1970:sqlite3_column_double(st, 7)];
        c.threadKey = HTColumn(st, 8);
        c.threadTitle = HTColumn(st, 9);
        c.threadLink = HTColumn(st, 10);
        c.avatar = HTColumn(st, 11);
        c.pinned = sqlite3_column_int(st, 12) != 0;
        double due = sqlite3_column_double(st, 13);
        c.dueAt = due > 0 ? [NSDate dateWithTimeIntervalSince1970:due] : nil;
        c.dueText = HTColumn(st, 14);
        c.photos = photos[@(c.rowID)] ?: @[];
        [out addObject:c];
    }
    if (rc != SQLITE_DONE) {
        [self fail:error];
        out = nil;
    }
    sqlite3_finalize(st);
    return out;
}

/// Chạy một câu lệnh, các tham số là NSString hoặc NSNumber.
- (BOOL)run:(const char *)sql args:(NSArray *)args {
    sqlite3_stmt *st = NULL;
    if (sqlite3_prepare_v2(_db, sql, -1, &st, NULL) != SQLITE_OK) return NO;
    int i = 1;
    for (id a in args) {
        if ([a isKindOfClass:NSString.class]) HTBind(st, i, a);
        else if (CFNumberIsFloatType((__bridge CFNumberRef)a)) sqlite3_bind_double(st, i, [a doubleValue]);
        else sqlite3_bind_int64(st, i, [a longLongValue]);
        i++;
    }
    BOOL ok = sqlite3_step(st) == SQLITE_DONE;
    sqlite3_finalize(st);
    return ok;
}

- (NSArray<NSString *> *)photosOf:(int64_t)customer { return [self files:"SELECT file FROM photos WHERE customer=?1" of:customer]; }
- (NSArray<NSString *> *)avatarOf:(int64_t)customer { return [self files:"SELECT avatar FROM customers WHERE id=?1 AND avatar<>''" of:customer]; }

- (NSArray<NSString *> *)files:(const char *)sql of:(int64_t)customer {
    NSMutableArray *out = [NSMutableArray array];
    sqlite3_stmt *st = NULL;
    if (sqlite3_prepare_v2(_db, sql, -1, &st, NULL) != SQLITE_OK) return out;
    sqlite3_bind_int64(st, 1, customer);
    while (sqlite3_step(st) == SQLITE_ROW) [out addObject:HTColumn(st, 0)];
    sqlite3_finalize(st);
    return out;
}

- (void)deletePhotoFiles:(NSArray<NSString *> *)files except:(NSArray<NSString *> *)keep {
    for (NSString *f in files)
        if (![keep containsObject:f])
            [NSFileManager.defaultManager removeItemAtURL:[HTStore.photoDirectory URLByAppendingPathComponent:f] error:nil];
}

- (BOOL)save:(HTCustomer *)c error:(NSError **)error {
    if (![self open:error]) return NO;
    if (![self exec:"BEGIN IMMEDIATE"]) return [self fail:error];
    NSDate *now = [NSDate date];
    NSNumber *updated = @((double)now.timeIntervalSince1970);
    BOOL insert = c.rowID == 0;
    NSArray *oldAvatar = [self avatarOf:c.rowID];
    BOOL ok = insert
        ? [self run:"INSERT INTO customers(name,phone,address,note,label,thread_key,thread_title,updated,created,thread_link,avatar) "
                    "VALUES(?1,?2,?3,?4,?5,?6,?7,?8,?9,?10,?11)"
               args:@[c.name, c.phone, c.address, c.note, @(c.labelID), c.threadKey, c.threadTitle, updated,
                      @((double)c.createdAt.timeIntervalSince1970), c.threadLink, c.avatar]]
        : [self run:"UPDATE customers SET name=?1,phone=?2,address=?3,note=?4,label=?5,thread_key=?6,thread_title=?7,updated=?8,thread_link=?10,avatar=?11 "
                    "WHERE id=?9"
               args:@[c.name, c.phone, c.address, c.note, @(c.labelID), c.threadKey, c.threadTitle, updated, @(c.rowID), c.threadLink, c.avatar]];
    if (!ok) return [self rollback:error];
    int64_t rowID = insert ? sqlite3_last_insert_rowid(_db) : c.rowID;

    // Mỗi đoạn chat chỉ gắn với một khách.
    if (c.threadKey.length &&
        ![self run:"UPDATE customers SET thread_key='',thread_title='',thread_link='' WHERE thread_key=?1 AND id<>?2"
              args:@[c.threadKey, @(rowID)]]) return [self rollback:error];

    NSArray *old = [self photosOf:rowID];
    if (![self run:"DELETE FROM photos WHERE customer=?1" args:@[@(rowID)]]) return [self rollback:error];
    NSInteger position = 0;
    for (NSString *f in c.photos)
        if (![self run:"INSERT INTO photos(file,customer,position) VALUES(?1,?2,?3)" args:@[f, @(rowID), @(position++)]])
            return [self rollback:error];
    if (![self exec:"COMMIT"]) return [self rollback:error];
    [self deletePhotoFiles:old except:c.photos];
    [self deletePhotoFiles:oldAvatar except:@[c.avatar]];
    c.rowID = rowID;
    c.updatedAt = now;
    _revision++;
    return YES;
}

- (void)setAvatar:(NSString *)file for:(HTCustomer *)c {
    if (![self open:nil]) return;
    NSArray *old = [self avatarOf:c.rowID];
    if (![self run:"UPDATE customers SET avatar=?1 WHERE id=?2" args:@[file, @(c.rowID)]]) return;
    [self deletePhotoFiles:old except:@[file]];
    c.avatar = file;
    _revision++;
}

- (void)setThreadTitle:(NSString *)title for:(HTCustomer *)c {
    if ([self open:nil] && [self run:"UPDATE customers SET thread_title=?1 WHERE id=?2" args:@[title, @(c.rowID)]]) {
        c.threadTitle = title;
        _revision++;
    }
}

- (BOOL)setLabel:(int64_t)label updated:(NSDate *)updated for:(HTCustomer *)c {
    if (![self open:nil] || ![self run:"UPDATE customers SET label=?1,updated=?2 WHERE id=?3"
                                  args:@[@(label), @((double)updated.timeIntervalSince1970), @(c.rowID)]]) return NO;
    c.labelID = label;
    c.updatedAt = updated;
    _revision++;
    return YES;
}

- (BOOL)saveExtras:(HTCustomer *)c {
    if (![self open:nil] || !c.rowID) return NO;
    BOOL ok = [self run:"INSERT OR REPLACE INTO extras(customer,pinned,due,what) VALUES(?1,?2,?3,?4)"
                   args:@[@(c.rowID), @(c.pinned ? 1 : 0), @((double)(c.dueAt ? c.dueAt.timeIntervalSince1970 : 0)), c.dueText]];
    if (ok) _revision++;
    return ok;
}

- (void)setPhone:(NSString *)phone for:(HTCustomer *)c {
    if ([self open:nil] && [self run:"UPDATE customers SET phone=?1 WHERE id=?2" args:@[phone, @(c.rowID)]]) {
        c.phone = phone;
        _revision++;
    }
}

- (BOOL)remove:(HTCustomer *)c error:(NSError **)error {
    if (![self open:error]) return NO;
    if (![self exec:"BEGIN IMMEDIATE"]) return [self fail:error];
    NSArray *old = [[self photosOf:c.rowID] arrayByAddingObjectsFromArray:[self avatarOf:c.rowID]];
    if (![self run:"DELETE FROM photos WHERE customer=?1" args:@[@(c.rowID)]] ||
        ![self run:"DELETE FROM extras WHERE customer=?1" args:@[@(c.rowID)]] ||
        ![self run:"DELETE FROM customers WHERE id=?1" args:@[@(c.rowID)]] || ![self exec:"COMMIT"])
        return [self rollback:error];
    [self deletePhotoFiles:old except:@[]];
    _revision++;
    return YES;
}

#pragma mark - Nhãn

- (NSArray<HTLabel *> *)labels {
    if (_labels) return _labels;
    sqlite3_stmt *st = NULL;
    if (![self open:nil] || sqlite3_prepare_v2(_db, "SELECT id,name,rgb FROM labels ORDER BY id", -1, &st, NULL) != SQLITE_OK) return @[];
    NSMutableArray *out = [NSMutableArray array];
    while (sqlite3_step(st) == SQLITE_ROW) {
        HTLabel *l = [HTLabel new];
        l.rowID = sqlite3_column_int64(st, 0);
        l.name = HTColumn(st, 1);
        l.rgb = (uint32_t)sqlite3_column_int64(st, 2);
        [out addObject:l];
    }
    sqlite3_finalize(st);
    return _labels = out;
}

- (HTLabel *)labelWithID:(int64_t)labelID {
    for (HTLabel *l in self.labels) if (l.rowID == labelID) return l;
    if (self.labels.count) return self.labels.firstObject;
    HTLabel *l = [HTLabel new];
    l.name = @"Mới";
    l.rgb = 0x0A7AFF;
    return l;
}

- (BOOL)saveLabel:(HTLabel *)l error:(NSError **)error {
    if (![self open:error]) return NO;
    BOOL insert = l.rowID < 0;
    BOOL ok = insert ? [self run:"INSERT INTO labels(name,rgb) VALUES(?1,?2)" args:@[l.name, @(l.rgb)]]
                     : [self run:"UPDATE labels SET name=?1,rgb=?2 WHERE id=?3" args:@[l.name, @(l.rgb), @(l.rowID)]];
    if (!ok) return [self fail:error];
    if (insert) l.rowID = sqlite3_last_insert_rowid(_db);
    _labels = nil;
    _revision++;
    return YES;
}

- (BOOL)removeLabel:(HTLabel *)l error:(NSError **)error {
    if (l.rowID == HTDefaultLabelID) return NO;
    if (![self open:error]) return NO;
    if (![self exec:"BEGIN IMMEDIATE"]) return [self fail:error];
    if (![self run:"UPDATE customers SET label=?1 WHERE label=?2" args:@[@(HTDefaultLabelID), @(l.rowID)]] ||
        ![self run:"DELETE FROM labels WHERE id=?1" args:@[@(l.rowID)]] || ![self exec:"COMMIT"])
        return [self rollback:error];
    _labels = nil;
    _revision++;
    return YES;
}

#pragma mark - CSV

static NSString *HTCSVField(NSString *s) {
    // Excel coi ô bắt đầu bằng các ký tự này là công thức, nên thêm ' để giữ nguyên chữ.
    if (s.length && [@"=+-@\t\r" rangeOfString:[s substringToIndex:1]].location != NSNotFound)
        s = [@"'" stringByAppendingString:s];
    return [NSString stringWithFormat:@"\"%@\"", [s stringByReplacingOccurrencesOfString:@"\"" withString:@"\"\""]];
}

static NSString *HTCSVPhone(NSString *s) {
    // ="0912..." để Excel không cắt mất số 0 đầu. Chỉ áp dụng khi toàn chữ số.
    NSCharacterSet *notDigit = [NSCharacterSet characterSetWithCharactersInString:@"0123456789"].invertedSet;
    if (s.length && [s rangeOfCharacterFromSet:notDigit].location == NSNotFound)
        return [NSString stringWithFormat:@"\"=\"\"%@\"\"\"", s];
    return HTCSVField(s);
}

- (NSURL *)exportCSV:(NSError **)error {
    NSArray<HTCustomer *> *all = [self allCustomers:error];
    if (!all) return nil;
    NSDateFormatter *df = [NSDateFormatter new];
    df.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    df.dateFormat = @"yyyy-MM-dd HH:mm";
    // BOM để Excel hiển thị đúng tiếng Việt.
    NSMutableString *csv = [NSMutableString stringWithString:@"\uFEFFTên,SĐT,Địa chỉ,Nhãn,Ghi chú,Đoạn chat,Số ảnh,Ngày tạo,Cập nhật\r\n"];
    for (HTCustomer *c in all) {
        [csv appendFormat:@"%@,%@,%@,%@,%@,%@,%lu,%@,%@\r\n",
            HTCSVField(c.name), HTCSVPhone(c.phone), HTCSVField(c.address), HTCSVField([self labelWithID:c.labelID].name),
            HTCSVField(c.note), HTCSVField(c.threadTitle), (unsigned long)c.photos.count,
            HTCSVField([df stringFromDate:c.createdAt]), HTCSVField([df stringFromDate:c.updatedAt])];
    }
    df.dateFormat = @"yyyyMMdd-HHmm";
    NSString *file = [NSString stringWithFormat:@"khach-hang-%@.csv", [df stringFromDate:[NSDate date]]];
    NSURL *url = [[NSURL fileURLWithPath:NSTemporaryDirectory()] URLByAppendingPathComponent:file];
    NSData *data = [csv dataUsingEncoding:NSUTF8StringEncoding];
    return [data writeToURL:url options:NSDataWritingAtomic | NSDataWritingFileProtectionComplete error:error] ? url : nil;
}

@end
