#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Viền màu ôm quanh Dynamic Island và một biểu tượng nhỏ ngay dưới. Phần đen của đảo do iOS vẽ đè lên mọi app
/// nên không đặt gì vào trong được, nhưng vùng chạm vẫn gồm cả đảo.
@interface HTIsland : UIControl
- (void)showImage:(nullable UIImage *)image color:(UIColor *)color;
/// Đặt vào đúng chỗ của đảo trong view cha.
- (void)placeInWidth:(CGFloat)width safeTop:(CGFloat)top;
@end

NS_ASSUME_NONNULL_END
