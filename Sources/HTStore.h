#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Nhãn "Mới" luôn tồn tại: khách của nhãn bị xóa được chuyển về đây.
static const int64_t HTDefaultLabelID = 0;

@interface HTLabel : NSObject
@property (nonatomic) int64_t rowID; // -1 = chưa lưu
@property (nonatomic, copy) NSString *name;
@property (nonatomic) uint32_t rgb;
@end

@interface HTCustomer : NSObject
@property (nonatomic) int64_t rowID; // 0 = chưa lưu
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *phone;
@property (nonatomic, copy) NSString *address;
@property (nonatomic, copy) NSString *note;
@property (nonatomic) int64_t labelID;
@property (nonatomic, copy) NSString *threadKey;   // "" nếu không đọc được mã đoạn chat
@property (nonatomic, copy) NSString *threadLink;  // xem HTThread.link
@property (nonatomic, copy) NSString *threadTitle; // tên chat lúc gắn
@property (nonatomic, copy) NSString *avatar; // tên file trong thư mục ảnh, "" nếu chưa có
@property (nonatomic, copy) NSArray<NSString *> *photos; // tên file, theo thứ tự
@property (nonatomic, strong) NSDate *createdAt;
@property (nonatomic, strong) NSDate *updatedAt;
@property (nonatomic) BOOL pinned;                          // ghim lên đầu danh sách
@property (nonatomic, strong, nullable) NSDate *dueAt;       // giờ hẹn, nil nếu không có
@property (nonatomic, copy) NSString *dueText;               // việc cần làm lúc đó
/// Khách của app kia, chỉ để xem: nhãn đi kèm. nil nếu là khách của app này.
@property (nonatomic, strong, nullable) HTLabel *foreignLabel;
/// Thẻ của cùng người này bên app kia, sau khi người dùng đồng ý gộp. Chỉ có ở khách của app này.
@property (nonatomic, strong, nullable) HTCustomer *twin;
@end

/// Chỉ dùng trên main thread.
@interface HTStore : NSObject
/// Tăng sau mỗi lần dữ liệu thay đổi.
@property (nonatomic, readonly) NSUInteger revision;
+ (instancetype)shared;
/// Thư mục chứa ảnh, có thể gọi từ mọi thread.
+ (NSURL *)photoDirectory;

- (nullable NSArray<HTCustomer *> *)allCustomers:(NSError **)error;
- (BOOL)save:(HTCustomer *)customer error:(NSError **)error;
/// Cập nhật mà không đổi thứ tự danh sách.
- (void)setAvatar:(NSString *)file for:(HTCustomer *)customer;
- (void)setThreadTitle:(NSString *)title for:(HTCustomer *)customer;
/// Đổi nhãn; updated là ngày sửa sẽ ghi vào thẻ.
- (BOOL)setLabel:(int64_t)label updated:(NSDate *)updated for:(HTCustomer *)customer;
/// Lưu pinned, dueAt, dueText. Không đổi ngày sửa của thẻ.
- (BOOL)saveExtras:(HTCustomer *)customer;
- (void)setPhone:(NSString *)phone for:(HTCustomer *)customer;
- (BOOL)remove:(HTCustomer *)customer error:(NSError **)error;

- (NSArray<HTLabel *> *)labels;
- (HTLabel *)labelWithID:(int64_t)labelID;
- (BOOL)saveLabel:(HTLabel *)label error:(NSError **)error;
- (BOOL)removeLabel:(HTLabel *)label error:(NSError **)error;

- (nullable NSURL *)exportCSV:(NSError **)error;
@end

NS_ASSUME_NONNULL_END
