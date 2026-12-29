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

Chọn ở danh sách khách → **⋯ → Vị trí nút mở**:

- **Dưới đảo** (mặc định): hình tròn ngay dưới Dynamic Island, cùng một chỗ trên mọi màn hình
- **Mép phải**: thanh mảnh, kéo lên xuống được
- **Nút nổi kéo tự do**

Chạm để mở thẻ của chat đang xem, nhấn giữ (hai kiểu đầu) để vào thẳng danh sách khách.

## Chỉ để ý tới khách

- **Chat đã có thẻ**: nút sáng theo màu nhãn. Thẻ chưa có SĐT thì tweak đọc tin để nhắc khi khách gửi số.
- **Chat chưa lưu**: nút mờ, tweak không đọc tin. Bấm nút để **Lưu nhanh**, **Ghi nhu cầu**, hoặc chọn **Không là khách**.
- **Nhóm chat và chat không phải khách**: ẩn nút. Đổi lại ở danh sách khách → **⋯** (hai mục "Ẩn nút ở nhóm chat" và "Chat không phải khách").

Danh sách "Không phải khách" chỉ nằm trong máy, không đi kèm file sao lưu.

## Danh sách khách

- Mỗi khách một khung, nhãn và ngày ở góc phải, mới nhất lên đầu. Nút bảng màu đổi màu khung (11 màu, hoặc tự theo công tắc sáng tối), nền quanh khung và màu phần trên.
- Nút lịch lọc theo **Tuần 1–4** của tháng này (ngày 1–7, 8–14, 15–21, 22–hết tháng), **Tháng này**, hoặc **3, 6, 9, 12 tháng** gần đây, tính theo ngày lưu hoặc ngày sửa. Dùng chung được với lọc nhãn và ô tìm kiếm.
- Mục **Đang theo** không gồm khách mang nhãn **Đã chốt**; bấm nhãn đó để xem, tìm kiếm vẫn ra. Nhấn giữ một nhãn để bật tắt **Ẩn khỏi Đang theo**.
- Chạm nhãn ở góc khung để chuyển khách sang nhãn khác, có Hoàn tác.
- Nút bảng màu có **Bộ màu có sẵn**, đổi cả phần trên, nền và khung bằng một lần bấm. Nút ⋯ chuyển màu cam khi nên sao lưu.

## Xem chung với Messenger

Mỗi app giữ dữ liệu riêng và chép một bản danh sách (tên, SĐT, địa chỉ, ghi chú, nhãn, ảnh đại diện nhỏ) ra `/var/jb/var/mobile/Documents/HTPN-Chung`
để app kia hiện chung. Bản chép **không có mật khẩu**, app khác có quyền jailbreak cũng đọc được; tắt ở **⋯ → Xem chung với Messenger** thì bản chép bị xóa.
Khách của app kia chỉ xem, gọi và mở chat; muốn sửa thì chọn "Sửa bên…" để chuyển sang app đó.

**Khách trùng SĐT** ở hai app: đầu danh sách hiện nút nhắc, đồng ý thì hai thẻ hiện thành một, có nút chat riêng cho từng app. Dữ liệu trong hai thẻ
không đổi, tách ra lúc nào cũng được. Nhãn hiện theo thẻ được sửa gần nhất.

## Nhắc hẹn và ghim

- Vuốt thẻ sang trái hoặc nhấn giữ: **Nhắc hẹn**, **Ghim**, và **Xong** khi đang có hẹn. Trong thẻ khách cũng có hai mục này.
- Đến giờ thì iPhone báo (cần bật thông báo cho app). App đang mở thì tweak hiện dòng nhắc ở trên cùng. Đang bật khóa Face ID thì thông báo không ghi tên khách.
- Đầu danh sách có dòng **Hôm nay cần liên hệ**, chạm để chỉ xem các khách đó, gồm cả khách quá hẹn.
- Lịch hẹn và ghim đi kèm file sao lưu. Khách của app kia thì đặt bên app đó.
