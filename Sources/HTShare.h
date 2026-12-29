#import "HTUI.h"

NS_ASSUME_NONNULL_BEGIN

// Xem chung danh sách giữa Messenger và Zalo. Mỗi app giữ dữ liệu riêng, chỉ chép một bản để app kia đọc.

/// Tên app kia.
extern NSString *const HTOtherApp;
/// App này là Zalo.
extern const BOOL HTIsZalo;
BOOL HTSharing(void);
void HTSetSharing(BOOL on);
/// Chép danh sách ra thư mục chung nếu có thay đổi từ lần trước.
void HTShareExport(void);
/// Khách của app kia; nil nếu đang tắt hoặc app kia chưa chép.
NSArray<HTCustomer *> *_Nullable HTShareOther(void);
/// Gắn twin cho các cặp đã đồng ý gộp; trả về các cặp [khách bên này, khách bên kia] trùng SĐT mà chưa hỏi.
NSArray<NSArray<HTCustomer *> *> *HTSharePairs(NSArray<HTCustomer *> *mine, NSArray<HTCustomer *> *other);
/// Ghi lại hai thẻ này có phải cùng một người không. Dùng chung cho cả hai app; dữ liệu trong hai thẻ không đổi.
BOOL HTShareSetSame(HTCustomer *mine, HTCustomer *other, BOOL same);
/// Chuyển sang app kia rồi mở chat, hoặc mở thẻ để sửa.
void HTShareOpen(HTCustomer *customer, BOOL card, UIViewController *from);
/// Yêu cầu vừa gửi từ app kia: mã khách và có mở thẻ không. Mỗi yêu cầu chỉ lấy được một lần.
BOOL HTShareTakeRequest(int64_t *rowID, BOOL *card);
/// Vừa khởi động app xong hay chưa, để chờ giao diện sẵn sàng.
BOOL HTJustLaunched(void);
NSString *HTShareLog(void);

NS_ASSUME_NONNULL_END
