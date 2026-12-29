#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Đoạn chat đang mở trong Zalo.
@interface HTThread : NSObject
@property (nonatomic, copy) NSString *key;   // "zalo:<mã>", "" nếu không đọc được
@property (nonatomic, copy) NSString *link;  // "1:<mã người>" hoặc "2:<mã nhóm>", "" nếu không đọc được
@property (nonatomic, copy) NSString *title; // tên đang hiện, theo biệt danh bạn đặt; "" nếu không đọc được
@property (nonatomic, readonly) BOOL isGroup;
/// Mã của người hoặc nhóm này, để tìm trong kho tin nhắn.
@property (nonatomic, readonly) NSArray<NSString *> *ids;
/// Mã tài khoản đang đăng nhập.
@property (nonatomic, copy, nullable) NSString *myID;
/// SĐT trong hồ sơ Zalo của người này, nil nếu Zalo không cho thấy.
@property (nonatomic, copy, nullable) NSString *profilePhone;
/// Ảnh đại diện tải từ link trong hồ sơ; nil khi chưa tải xong.
@property (nonatomic, strong, nullable) UIImage *avatar;
- (void)loadAvatarInScene:(nullable UIWindowScene *)scene;
/// Gọi block trên main thread khi có ảnh; không gọi nếu tải lỗi.
- (void)whenAvatarReady:(void (^)(UIImage *image))block;
/// nil nếu không ở trong đoạn chat nào.
+ (nullable instancetype)currentInScene:(nullable UIWindowScene *)scene;
/// Màn hình chat đang mở.
+ (nullable UIViewController *)chatControllerInScene:(nullable UIWindowScene *)scene;
/// Nội dung và mã người gửi của một dòng tin, nil nếu không đọc được.
+ (nullable NSString *)messageInCell:(UIView *)cell sender:(NSString *_Nullable *_Nullable)sender;
/// Cấu trúc màn hình hiện tại để sửa lỗi. Không chứa tên, mã chat hay tin nhắn.
+ (NSString *)diagnosticsInScene:(nullable UIWindowScene *)scene;
@end

NS_ASSUME_NONNULL_END
