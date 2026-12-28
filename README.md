# pfSense Web Security Lab

Đồ án tìm hiểu firewall, kiến trúc, hoạt động, tạo rule và cài pfSense; triển khai bảo vệ website thử nghiệm trước XSS và SQL Injection.

**pfSense phụ trách stateful firewall, NAT và phân vùng mạng. ModSecurity + OWASP CRS trong DMZ trực tiếp phân tích và chặn payload HTTP/HTTPS.** App Python/SQLite có hai chế độ để so sánh trước và sau khi sửa lỗi.

```mermaid
flowchart LR
    C[Client thử nghiệm / WAN] -->|HTTP 80 / HTTPS 443| P[pfSense CE 2.9.2]
    A[Máy quản trị / LAN] --> P
    P -->|NAT 8080 / 8443| W[DMZ: ModSecurity + OWASP CRS]
    W --> B[Python + SQLite / backend nội bộ]
```

## Tài liệu

- [Hướng dẫn đầy đủ: lý thuyết, cài đặt, rule, demo, macOS Apple Silicon](pfSense_Firewall_XSS_SQLi_Guide.md)
- [Báo cáo thực nghiệm](BAO_CAO_THUC_NGHIEM_PFSENSE_WAF.md)
- [Đã hoàn thành, đang dở và phần còn lại](TRANG_THAI_TRIEN_KHAI_PFSENSE.md)
- [Vận hành lab và các script](lab/README.md)
- [Bằng chứng công khai và phạm vi lược bỏ](lab/evidence/README.md)

## Kết quả đã ghi nhận

| Chế độ | WAF | App safe | SQLi / XSS HTTP status | Ý nghĩa |
|---|---|---|---|---|
| baseline | DetectionOnly | 0 | 200 / 200 | App cố ý có lỗi; Chrome ghi nhận XSS thực thi |
| blocking | On | 0 | 403 / 403 | WAF chặn trước app |
| fixed | DetectionOnly | 1 | 200 / 200 | App xử lý an toàn; cần kiểm tra nội dung, không suy luận từ status |
| secure | On | 1 | 403 / 403 | Kết hợp WAF và sửa app |

Truy cập hợp lệ trả 200. Bộ end-to-end có HTTPS và kiểm tra phân vùng mạng; kiểm tra cold shutdown/boot ghi nhận 3 VM khởi động lại và WAF trở về `On`, `APP_SAFE_MODE=1`. Xem JSON trong `lab/evidence/`; đây là bằng chứng lịch sử của lab ngày 21/12/2026, không phải kết quả tự chạy khi clone repo.

## Chuẩn bị và chạy

Lab đầy đủ đã được thực nghiệm trên Windows x86-64 với VMware Workstation, PowerShell 7, OpenSSH và Node.js. Ba VM dùng tổng 5 GB RAM, dung lượng đĩa ảo tối đa 60 GB, chưa tính ISO/image và snapshot. Ubuntu DMZ chạy Docker Engine và Compose. Trên Apple Silicon, xem phần macOS trong tài liệu: pfSense amd64 cần giả lập x86 để chạy nguyên hệ thống; hiệu năng và mạng khác bản Windows đã kiểm thử.

1. Clone repo vào ổ còn trống (ví dụ F); mở tài liệu hướng dẫn và mục cấu hình mạng trong `lab/README.md`.
2. Tải bộ cài Netgate/pfSense và Ubuntu amd64 từ nguồn phù hợp, xác minh checksum; đặt vào `lab/iso/` và `lab/downloads/` theo tên mà script yêu cầu. Repo không phân phối các bộ cài hay đĩa VM.
3. Tạo các thư mục runtime trước khi dùng script:

   ```powershell
   'configs','vms','iso','downloads','tmp','tools','evidence' | ForEach-Object {
       New-Item -ItemType Directory -Force -Path (Join-Path 'lab' $_) | Out-Null
   }
   ```

4. Đối chiếu subnet VMnet8, VMnet1, LAN segment, đường dẫn VMware và IP trong script với máy hiện tại. Các script phản ánh lab đã triển khai, chưa phải trình cài đặt tự động chung cho mọi máy. Làm theo phần cài đặt trong hướng dẫn; tự tạo khóa SSH, mật khẩu và trạng thái VM cục bộ. Không có sẵn thông tin đăng nhập của lab gốc trong repo.
5. Trên Ubuntu DMZ đã có địa chỉ `10.10.20.10`, copy `lab/app/` vào máy, tạo `.env` từ `.env.example` rồi chạy:

   ```sh
   cp .env.example .env
   docker compose up -d --build
   ```

   `.env.example` ghim image WAF và bật chế độ an toàn. Phải tạo `.env` trước khi chạy: fallback trong compose gốc phục vụ demo là DetectionOnly/app có lỗi. Địa chỉ bind phải tồn tại trên máy chạy Docker.

6. Sau khi có VM và cấu hình riêng: dùng `Start-Lab.ps1`, `Connect-Lab.ps1`, `Run-EndToEnd.ps1`, `Stop-Lab.ps1` trong `lab/scripts/`. Các chế độ baseline chỉ dùng trong mạng lab cô lập. Chứng chỉ tự ký và bỏ xác minh TLS ở helper là cấu hình thử nghiệm cục bộ.

## Giới hạn đã biết

Script `Configure-Firewall.php` đã sửa khóa Anti-Lockout cho pfSense CE 2.9.2: xóa `system/disableantilockout` cũ và đặt `system/webgui/noantilockout=true`. Cấu hình này bỏ rule quản trị LAN tự động, để quyền SSH/HTTPS được giới hạn bởi rule `LAN_ADMIN_PFSENSE` với nguồn `LAB_ADMIN`.

Thay đổi cấu hình đã được nghiệm thu trên lab ngày 28/12/2026: rule Anti-Lockout không còn trong PF runtime, kết nối SSH mới và đăng nhập GUI của admin vẫn hoạt động; cấu hình tồn tại qua cold shutdown/boot. Các báo cáo ngày 21/12 mô tả trạng thái trước khi sửa.

Trước khi áp dụng lên một firewall khác, kiểm tra IP/alias `LAB_ADMIN`, rule cho phép quản trị, backup và đường console khôi phục. Commit source không tự thay đổi cấu hình của VM đang chạy. Các subnet, MAC và đường dẫn VMware trong script vẫn phản ánh lab gốc, cần đối chiếu khi triển khai trên máy khác.

## Nội dung public

Có tài liệu, source app, Dockerfile/Compose, script triển khai/vận hành/kiểm thử, `.env.example` và bằng chứng đã chọn. Không có VM, ISO, mật khẩu, khóa SSH, XML backup, browser profile, raw log, PCAP hoặc ảnh quản trị chứa thông tin nhận dạng máy. Các địa chỉ RFC1918 trong tài liệu là địa chỉ của mạng lab. Không có giấy phép tái phân phối riêng được cấp trong repo.
