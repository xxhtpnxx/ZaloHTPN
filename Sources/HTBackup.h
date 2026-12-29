#import "HTStore.h"
#import <sqlite3.h>

NS_ASSUME_NONNULL_BEGIN

@interface HTBackupInfo : NSObject
@property (nonatomic) NSInteger customers;
@property (nonatomic) NSInteger photos;
@property (nonatomic, strong) NSDate *date;
@end

/// Bản sao lưu là một file SQLite: đủ các bảng như trên máy, thêm bảng files chứa ảnh.
/// Mọi hàm gọi từ main thread, block trả về trên main thread.
@interface HTStore (Backup)
- (void)makeBackup:(void (^)(NSURL *_Nullable file, NSError *_Nullable error))done;
/// Kiểm tra file, không thay đổi gì.
- (void)inspectBackup:(NSURL *)file done:(void (^)(HTBackupInfo *_Nullable info, NSError *_Nullable error))done;
/// Gộp vào dữ liệu đang có, không xóa khách nào.
- (void)restoreBackup:(NSURL *)file done:(void (^)(NSInteger added, NSInteger updated, NSError *_Nullable error))done;

/// Chép file sao lưu vào thư mục xem được bằng Filza, nằm ngoài app nên xóa app không mất. nil nếu máy không cho ghi.
- (nullable NSURL *)keepInFilza:(NSURL *)file;
/// Các bản đã lưu trong thư mục đó, mới nhất trước.
- (NSArray<NSURL *> *)savedBackups;
- (void)markBackedUp:(NSDate *)date;
- (nullable NSDate *)lastBackup;
/// Có thay đổi chưa sao lưu, và đã quá 7 ngày hoặc chưa từng sao lưu.
- (BOOL)backupIsDue:(NSArray<HTCustomer *> *)all;
@end

/// Phần bên trong HTStore mà HTBackup.m cần.
@interface HTStore (Internal)
- (BOOL)open:(NSError *_Nullable *_Nullable)error;
- (sqlite3 *)handle;
- (void)reloadAfterRestore;
@end

NS_ASSUME_NONNULL_END
