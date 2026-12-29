# ZaloHTPN

Tweak iOS rootless (arm64, iOS 15 trở lên) giúp quản lý khách hàng ngay trong Zalo, dùng chung thiết kế với [MessHTPN](https://github.com/xxhtpnxx/MessHTPN).

- Mở chat rồi bấm nút nổi: ra đúng thẻ khách, hoặc tạo thẻ mới với tên và ảnh đại diện có sẵn
- Tự nhận SĐT từ hồ sơ Zalo hoặc tin nhắn khách gửi
- Nhãn, ghi chú, ảnh, tìm kiếm, công tắc sáng tối, chọn màu nền (có bảng màu đầy đủ), khóa Face ID
- Nút **Mở chat** ở từng khách
- Sao lưu và khôi phục bằng file `.zalohtpn`, xuất CSV

Dữ liệu chỉ nằm trong máy, ở vùng riêng của Zalo; **xóa app Zalo là mất**, nên hãy sao lưu. File sao lưu không có mật khẩu.
Danh sách khách tách riêng với MessHTPN.

## Kỹ thuật

Không hook Zalo. Cấu trúc trong `HTThread.m` và cách mở chat trong `HTOpenChat.m` lấy từ bản dò trên Zalo 26.12.01; hai file này
là phần duy nhất phụ thuộc Zalo. Nếu bản Zalo mới làm hỏng: danh sách khách → **⋯ → Copy thông tin chẩn đoán**.

Build: `./build.sh` (Linux, cần `clang`, `lld`, `dpkg-deb`, `git`). Đổi `Version` trong `control` rồi push lên `main` là có Release mới.

## File sao lưu ở đâu

Mặc định lưu vào `/var/jb/var/mobile/Documents/HTPN-SaoLuu`, xem bằng Filza. Xóa app không mất, nhưng **gỡ jailbreak hoặc
restore máy thì mất**, nên thỉnh thoảng hãy gửi thêm một bản lên iCloud hay máy khác. Máy không cho ghi vào đó thì tweak hỏi chỗ lưu.

## Quét SĐT

Theo thứ tự: tin đang hiện trên màn hình, kho tin nhắn mà app đã lưu trong máy (đọc trên bản sao tạm rồi xóa ngay), cuối cùng là tự
cuộn đoạn chat phía sau thẻ. Tất cả chạy trong máy; chỉ giữ lại số điện thoại, trong bộ nhớ, cho tới khi tắt app.

## Nút mở

Máy có Dynamic Island: viền màu quanh đảo và biểu tượng nhỏ ngay dưới, cố định ở mọi màn hình. Chạm để mở thẻ của chat đang xem,
nhấn giữ để vào thẳng danh sách khách. Muốn dùng nút nổi kéo được như trước: danh sách khách → **⋯ → Nút ở Dynamic Island**.
