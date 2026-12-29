#import <UIKit/UIKit.h>
#import "HTStore.h"
#import "HTThread.h"

NS_ASSUME_NONNULL_BEGIN

UIColor *HTColor(uint32_t rgb);
UIImage *HTDot(uint32_t rgb);
void HTShowError(UIViewController *from, NSString *title, NSError *_Nullable error);
BOOL HTLockEnabled(void);
void HTSetLockEnabled(BOOL enabled);
/// Sáng hoặc tối theo lựa chọn của người dùng; chưa chọn thì tối.
UIUserInterfaceStyle HTStyle(void);
void HTSetDark(BOOL dark, UIWindow *_Nullable window);
typedef NS_ENUM(NSInteger, HTButtonPlace) {
    HTButtonUnderIsland = 0, // hình tròn ngay dưới đảo (mặc định)
    HTButtonEdge,            // thanh mảnh ở mép phải, kéo lên xuống được
    HTButtonFloating,        // nút nổi kéo tự do
};
/// Chỗ đặt nút theo lựa chọn; máy không có đảo mà chọn dưới đảo thì dùng nút nổi.
HTButtonPlace HTPlace(UIWindow *_Nullable window);
void HTSetPlace(HTButtonPlace place);
/// Máy này có Dynamic Island không.
BOOL HTHasIsland(UIWindow *_Nullable window);
void HTCall(NSString *phone);

#pragma mark - Chat không phải khách

/// Chat đã đánh dấu "Không phải khách": mã chat → tên lúc đánh dấu.
NSDictionary<NSString *, NSString *> *HTSkippedChats(void);
/// title nil: bỏ đánh dấu.
void HTSetSkipped(NSString *key, NSString *_Nullable title);
/// Ẩn nút ở nhóm chat chưa có thẻ, mặc định bật.
BOOL HTHidesGroups(void);
void HTSetHidesGroups(BOOL hides);
/// Có nên ẩn nút ở chat chưa có thẻ này không.
BOOL HTIsSkipped(HTThread *thread);

@interface HTSkippedViewController : UITableViewController
@end
/// "Hôm nay 08:12", "Hôm qua 21:40", "25/12 14:05".
NSString *HTWhen(NSDate *date);

#pragma mark - Màu nền

extern const NSInteger HTToneCount;
NSString *HTToneName(NSInteger tone);
NSInteger HTTone(void);
void HTSetTone(NSInteger tone);
/// Tông tự chọn từ bảng màu đầy đủ.
extern const NSInteger HTCustomTone;
void HTSetCustomColor(UIColor *color);
UIColor *HTCustomColor(void);
/// Màu này hợp với chữ trắng (YES) hay chữ đen.
BOOL HTIsDarkColor(UIColor *color);
/// Màu nút và chữ phụ, tự đổi nếu lẫn vào nền.
UIColor *HTAccent(void);
UIColor *HTSecondary(void);
/// Ô màu nhỏ để hiện trong menu, theo chế độ sáng hoặc tối đang dùng.
UIImage *HTToneSwatch(NSInteger tone, UITraitCollection *traits);
/// Nền màn hình; grouped cho màn hình có các khối (thẻ khách).
UIColor *HTBackground(BOOL grouped);
/// Nền của khối nằm trên nền grouped.
UIColor *HTCard(void);

/// Màu khung của từng khách trong danh sách.
extern const NSInteger HTFrameCount;
extern const NSInteger HTAutoFrame;   // theo công tắc: tối thì Tối dịu, sáng thì Trắng
extern const NSInteger HTCustomFrame;
NSString *HTFrameName(NSInteger frame);
NSInteger HTFrame(void);
void HTSetFrame(NSInteger frame);
void HTSetCustomFrame(UIColor *color);
UIColor *HTFrameColor(NSInteger frame);
/// Các màu còn lại suy từ màu khung để luôn đọc được.
typedef NS_ENUM(NSInteger, HTInk) { HTInkFill, HTInkPressed, HTInkBorder, HTInkPhoto, HTInkName, HTInkNote, HTInkDetail, HTInkCall, HTInkChat, HTInkCallFill, HTInkChatFill };
UIColor *HTFrameInk(HTInk part);

/// Bộ màu có sẵn: đổi cả phần trên, nền quanh khung, khung và chế độ sáng tối.
extern const NSInteger HTPresetCount;
NSString *HTPresetName(NSInteger preset);
UIImage *HTPresetSwatch(NSInteger preset);
void HTApplyPreset(NSInteger preset, UIWindow *_Nullable window);

/// Màu quanh các khung trong danh sách khách.
extern const NSInteger HTGapCount;
extern const NSInteger HTCustomGap;
NSString *HTGapName(NSInteger gap);
NSInteger HTGap(void);
void HTSetGap(NSInteger gap);
void HTSetCustomGap(UIColor *color);
UIColor *HTGapColor(NSInteger gap);
UIImage *HTSwatch(UIColor *color);
/// Áp màu nền cho thanh tiêu đề.
void HTApplyLook(UINavigationController *nav);

#pragma mark - Ảnh

/// Thu nhỏ, lưu thành JPEG (bỏ GPS), trả về tên file. Nhận NSData hoặc UIImage; NSError được trả lại
/// nguyên vẹn. Gọi được từ mọi thread.
NSString *_Nullable HTPhotoImport(id item, NSError **error);
/// Ảnh trong clipboard, dạng NSData hoặc UIImage.
NSArray *HTPasteboardImages(void);
/// Đọc ảnh ở nền, cạnh dài tối đa `pixels`, trả về trên main thread.
void HTPhotoLoad(NSString *file, CGFloat pixels, void (^done)(UIImage *_Nullable image));

/// Hàng ảnh lớn vuốt ngang.
@interface HTPhotoPager : UIView
@property (nonatomic, copy) NSArray<NSString *> *photos;
@property (nonatomic, copy, nullable) void (^onTap)(NSInteger index);
/// Người dùng dán ảnh vào khung (menu Dán, bàn phím hoặc CopyHTPN).
@property (nonatomic, copy, nullable) void (^onPaste)(NSArray *items);
- (void)scrollTo:(NSInteger)index;
/// Mở bàn phím và chờ dán ảnh.
- (void)beginPaste;
@end

/// Xem ảnh toàn màn hình, chụm để phóng to.
@interface HTPhotoViewer : UIViewController
- (instancetype)initWithPhotos:(NSArray<NSString *> *)photos index:(NSInteger)index;
@property (nonatomic, copy, nullable) void (^onDelete)(NSString *file);
@end

#pragma mark - Nhãn

extern const CGFloat HTChipBarHeight;

/// Khách mang nhãn này không hiện ở mục Đang theo. Mặc định chỉ nhãn Đã chốt.
BOOL HTLabelHidden(int64_t labelID);
void HTSetLabelHidden(int64_t labelID, BOOL hidden);

/// Hai dòng nhãn bấm chọn được, cuối cùng là nút thêm. Nhấn giữ một nhãn để sửa hoặc xóa.
/// showsAll: lưới 3 cột đều nhau cho danh sách khách, có thêm mục Đang theo và số khách, không có nút thêm.
@interface HTChipBar : UIView
@property (nonatomic, weak) UIViewController *host;
@property (nonatomic) BOOL showsAll;       // mục Đang theo có id -1
@property (nonatomic, copy, nullable) NSDictionary<NSNumber *, NSNumber *> *counts;
@property (nonatomic, readonly) CGFloat gridHeight;
/// Lưới còn ô trống ở hàng cuối, và ô đó đang là nút thêm nhãn.
@property (nonatomic, readonly) BOOL hasAddSlot;
- (void)addLabel;
@property (nonatomic) int64_t selectedID;
@property (nonatomic, copy, nullable) void (^onPick)(int64_t labelID);
/// Nhãn vừa được thêm, sửa hoặc xóa.
@property (nonatomic, copy, nullable) void (^onChange)(void);
- (void)reload;
@end

@interface HTLabelEditViewController : UIViewController
- (instancetype)initWithLabel:(nullable HTLabel *)label done:(void (^)(HTLabel *label))done;
@end

#pragma mark - Mở cuộc trò chuyện

/// Đóng màn hình khách hàng rồi mở cuộc trò chuyện đã gắn với khách.
void HTOpenChat(HTCustomer *customer, UIViewController *from);
/// Như trên khi không có màn hình khách hàng nào đang mở.
void HTOpenChatInScene(HTCustomer *customer, UIWindowScene *scene);
/// Kết quả từng kiểu link ở lần mở gần nhất, không chứa mã chat.
NSString *HTOpenChatLog(void);

#pragma mark - Nhắc hẹn

/// "Hôm nay 15:00", "Ngày mai 09:00", "T5 31/12 09:00"; đã qua giờ thì có chữ "Quá hẹn" ở đầu.
NSString *HTDueWhen(NSDate *date);
/// Đặt lại các thông báo của iOS cho khớp với lịch hẹn đang lưu.
void HTReminderSync(void);
/// Đổi lịch hẹn của khách, date nil là bỏ. NO nếu không lưu được.
BOOL HTSetDue(HTCustomer *customer, NSDate *_Nullable date, NSString *text);

@interface HTReminderViewController : UIViewController
/// Mở bảng chọn giờ hẹn. done được gọi sau khi lịch hẹn đã đổi.
+ (void)showFor:(HTCustomer *)customer from:(UIViewController *)from done:(void (^)(void))done;
@end

#pragma mark - Bảng chọn

@interface HTSheetItem : NSObject
+ (instancetype)title:(NSString *)title symbol:(NSString *)symbol rgb:(uint32_t)rgb action:(void (^)(void))action;
@end

/// Dòng báo ngắn ở đáy view, kèm nút Hoàn tác, tự tắt sau 6 giây.
void HTNotice(UIView *host, NSString *text, void (^undo)(void));

/// Bảng trượt lên từ dưới: hàng nút chính, các dòng gợi ý, rồi hàng ô nhỏ có biểu tượng.
@interface HTSheet : UIViewController
- (instancetype)initWithName:(NSString *)name detail:(NSString *)detail;
@property (nonatomic, strong, nullable) UIImage *avatar;
@property (nonatomic, copy) NSArray<HTSheetItem *> *primary, *rows, *small;
@end

#pragma mark - Màn hình

@interface HTListViewController : UITableViewController
/// Nếu có, bấm một khách sẽ gọi block này thay vì mở thẻ.
@property (nonatomic, copy, nullable) void (^onPick)(HTCustomer *customer);
@end

@interface HTEditViewController : UITableViewController
- (instancetype)initWithCustomer:(HTCustomer *)customer;
/// Đoạn chat sẽ gắn vào thẻ khi bấm Lưu.
@property (nonatomic, strong, nullable) HTThread *thread;
/// Đoạn chat đang mở phía sau thẻ, để lấy SĐT từ tin nhắn. Chỉ một số khách gửi và ô SĐT trống thì tự điền.
@property (nonatomic, strong, nullable) HTThread *phoneSource;
/// Dòng nhắc hiện ở đầu thẻ.
@property (nonatomic, copy, nullable) NSString *notice;
/// Ảnh đại diện lấy từ chat đang mở; dùng luôn nếu thẻ chưa có, nếu không thì chờ người dùng chọn.
@property (nonatomic, strong, nullable) UIImage *chatAvatar;
- (void)fillName:(NSString *)name;
/// Mở thẻ là đặt con trỏ vào ô ghi chú.
@property (nonatomic) BOOL startsWithNote;
/// Điền các ô còn trống từ nội dung tin nhắn.
- (void)fillFromMessage:(NSString *)text;
@end

/// Cửa sổ riêng nằm trên Zalo, chứa nút nổi và màn hình khách hàng.
@interface HTOverlayWindow : UIWindow
+ (void)install;
@end

NS_ASSUME_NONNULL_END
