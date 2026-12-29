#import "HTThread.h"

NS_ASSUME_NONNULL_BEGIN

/// Đọc tin nhắn cũ của một đoạn chat từ kho mà app đã lưu trong máy, để tìm SĐT mà không phải cuộn.
@interface HTHistory : NSObject
/// Quét ở nền. numbers: SĐT -> HTSender. Gọi done trên main thread.
+ (void)scan:(HTThread *)thread done:(void (^)(NSDictionary<NSString *, NSNumber *> *numbers))done;
/// Kết quả lần quét gần nhất: tên bảng, tên cột, số dòng. Không có nội dung tin nhắn hay mã tài khoản.
+ (NSString *)log;
@end

NS_ASSUME_NONNULL_END
