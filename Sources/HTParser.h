#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface HTParsed : NSObject
@property (nonatomic, copy, nullable) NSString *name;
@property (nonatomic, copy, nullable) NSString *address;
@property (nonatomic, copy) NSArray<NSString *> *phones; // dạng 0xxxxxxxxx
@end

/// Tách tên, SĐT Việt Nam và địa chỉ từ tin nhắn. Kết quả chỉ là gợi ý.
HTParsed *HTParseMessage(NSString *text);

/// Các SĐT Việt Nam trong đoạn chữ, dạng 0xxxxxxxxx, không trùng.
NSArray<NSString *> *HTFindPhones(NSString *text);

/// Bỏ dấu, chữ thường, đ → d. Dùng để tìm kiếm.
NSString *HTFold(NSString *s);

NS_ASSUME_NONNULL_END
