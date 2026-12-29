#import <UIKit/UIKit.h>
#import "HTUI.h"

NS_ASSUME_NONNULL_BEGIN

/// Nút cố định: hình tròn dưới Dynamic Island, hoặc thanh mảnh ở mép phải.
@interface HTFixedButton : UIControl
/// Mờ đi: chat đang mở chưa có thẻ.
@property (nonatomic) BOOL dimmed;
- (void)showImage:(nullable UIImage *)image color:(UIColor *)color;
/// Đặt vào đúng chỗ trong view cha.
- (void)place:(HTButtonPlace)place in:(UIView *)root insets:(UIEdgeInsets)insets;
@end

NS_ASSUME_NONNULL_END
