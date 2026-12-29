# ZaloHTPN

Tweak iOS rootless (arm64, iOS 15 trở lên) giúp quản lý khách hàng ngay trong Zalo, dùng chung thiết kế với [MessHTPN](https://github.com/xxhtpnxx/MessHTPN).

- Mở chat rồi bấm nút nổi: ra đúng thẻ khách, hoặc tạo thẻ mới với tên và ảnh đại diện có sẵn
- Tự nhận SĐT từ hồ sơ Zalo hoặc tin nhắn khách gửi
- Nhãn, ghi chú, ảnh, tìm kiếm, công tắc sáng tối, chọn màu nền, khóa Face ID
- Nút **Mở chat** ở từng khách
- Sao lưu và khôi phục bằng file `.zalohtpn`, xuất CSV

Dữ liệu chỉ nằm trong máy, ở vùng riêng của Zalo; **xóa app Zalo là mất**, nên hãy sao lưu. File sao lưu không có mật khẩu.
Danh sách khách tách riêng với MessHTPN.

## Kỹ thuật

Không hook Zalo. Cấu trúc trong `HTThread.m` và cách mở chat trong `HTOpenChat.m` lấy từ bản dò trên Zalo 26.12.01; hai file này
là phần duy nhất phụ thuộc Zalo. Nếu bản Zalo mới làm hỏng: danh sách khách → **⋯ → Copy thông tin chẩn đoán**.

Build: `./build.sh` (Linux, cần `clang`, `lld`, `dpkg-deb`, `git`). Đổi `Version` trong `control` rồi push lên `main` là có Release mới.
