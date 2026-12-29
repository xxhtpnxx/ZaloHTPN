#import "HTThread.h"

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, HTSender) {
    HTSenderUnknown = 0,
    HTSenderCustomer, // bong bóng bên trái
    HTSenderMe,       // bong bóng bên phải
    HTSenderProfile,  // số trong hồ sơ Zalo của khách
};

@interface HTFoundPhone : NSObject
@property (nonatomic, copy) NSString *number; // dạng 0xxxxxxxxx
@property (nonatomic) HTSender sender;
@end

/// Tìm SĐT trong các tin nhắn đang hiện trên màn hình chat. Kết quả chỉ giữ trong bộ nhớ, theo từng đoạn chat;
/// nội dung tin nhắn không được lưu lại.
@interface HTPhoneScan : NSObject
/// Quét phần đang nhìn thấy và cộng dồn vào kết quả của đoạn chat này.
+ (void)scanVisible:(HTThread *)thread scene:(nullable UIWindowScene *)scene;
/// Như trên, nhưng bỏ qua nếu danh sách tin chưa thay đổi từ lần trước. Dùng cho việc kiểm tra định kỳ.
+ (void)scanIfChanged:(HTThread *)thread scene:(nullable UIWindowScene *)scene;
/// Số trong hồ sơ, rồi số khách gửi đứng trước; số của mình đứng cuối.
+ (NSArray<HTFoundPhone *> *)phonesIn:(HTThread *)thread;
/// Đọc toàn bộ tin nhắn cũ đã lưu trong máy, không cần cuộn. Mỗi đoạn chat nhiều nhất một lần mỗi phút.
+ (void)scanHistory:(HTThread *)thread done:(nullable void (^)(void))done;
/// Cuộn ngược lên để quét tin cũ, dừng khi thấy số khách gửi, hết tin, hoặc gọi stop. Xong thì trả về chỗ cũ.
+ (void)scanOlder:(HTThread *)thread scene:(nullable UIWindowScene *)scene
         progress:(void (^)(NSInteger page))progress done:(void (^)(BOOL found))done;
+ (void)stop;
+ (NSString *)diagnosticsInScene:(nullable UIWindowScene *)scene;
@end

/// Gộp hai lần thấy cùng một số.
HTSender HTMergeSender(NSNumber *_Nullable old, HTSender side);

NS_ASSUME_NONNULL_END
