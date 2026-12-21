> **Bản public:** Đây là tài liệu của lab gốc. VM, bộ cài, credential, XML backup, log/PCAP thô và ảnh GUI được giữ cục bộ. Xem [phạm vi bằng chứng công khai](lab/evidence/README.md). Các lệnh vận hành yêu cầu tạo cấu hình và VM riêng trước.

# Trạng thái triển khai project pfSense + WAF

**Cập nhật 21/12/2026 10:23 (Asia/Saigon).** Đã hoàn tất toàn bộ các hạng mục dang dở của lab pfSense CE 2.9.2 + WAF (ModSecurity/OWASP CRS): kiểm thử Chrome đối chiếu, xuất backup XML, dọn cấu hình tạm, hoàn thiện script vận hành, nghiệm thu chu trình cold shutdown/boot, chụp 7 ảnh GUI pfSense, đồng bộ tài liệu và lập báo cáo thực nghiệm.

- **Báo cáo thực nghiệm:** [BAO_CAO_THUC_NGHIEM_PFSENSE_WAF.md](BAO_CAO_THUC_NGHIEM_PFSENSE_WAF.md)
- **Hướng dẫn vận hành lab:** [lab/README.md](lab/README.md)
- **Lý thuyết & hướng dẫn tổng thể:** [pfSense_Firewall_XSS_SQLi_Guide.md](pfSense_Firewall_XSS_SQLi_Guide.md)

## 1. Mô hình thực tế

```text
Client thử nghiệm / Windows phía WAN
           ↓
pfSense CE 2.9.2 (WAN → NAT + firewall rules)
           ↓
Ubuntu trong DMZ → WAF ModSecurity v3 + OWASP CRS 4.31.0 → App demo SQLite
```

pfSense kiểm soát đường mạng, NAT và phân vùng DMZ. WAF chạy trên Ubuntu là thành phần trực tiếp kiểm tra nội dung HTTP/HTTPS để chặn mẫu XSS/SQLi. Không coi WAF là chức năng mặc định có sẵn của pfSense.

| Thành phần | Địa chỉ hiện tại | Ghi chú |
|---|---|---|
| pfSense WAN | `192.168.190.138` | DHCP, VMnet8 NAT |
| pfSense LAN quản trị | `192.168.139.10/24` | VMnet1 đang có; DHCP pfSense OFF |
| Windows quản trị | `192.168.139.1` | Adapter VMnet1 |
| pfSense DMZ | `10.10.20.1/24` | VMware LAN segment riêng |
| Ubuntu web/WAF | `10.10.20.10/24` | Chỉ có NIC DMZ, gateway/NTP `10.10.20.1` |
| Client thử nghiệm | `192.168.190.137` | DHCP, chỉ có NIC WAN lab |
| Website HTTP / HTTPS | `http://192.168.190.138/` / `https://192.168.190.138/` | NAT `80→8080`, `443→8443` tới WAF |
| GUI pfSense | `https://192.168.139.10/` | Quản trị từ Windows LAN |

Đã bổ sung script `lab/scripts/Sync-LabNetwork.ps1` để tự phát hiện thay đổi DHCP WAN/client, cập nhật `lab-state.json` và đồng bộ alias `LAB_CLIENTS` trên pfSense.

## 2. Toàn bộ hạng mục đã hoàn thành

| Hạng mục | Kết quả & bằng chứng |
|---|---|
| Cài đặt & phân vùng 3 VM | pfSense CE **2.9.2-RELEASE** (2 vCPU, 2 GB RAM, 20 GB ZFS/GPT/BIOS), Ubuntu Server **24.04.5 LTS** (Docker 29.10.2, Compose v5.8.1), Client Ubuntu CLI |
| Xác minh installer | Archive `.gz` gốc khớp SHA-256 Netgate `184514fe...955`; bản ISO serial được ghi nhận riêng tại [serial-iso-modification.json — lưu riêng](lab/evidence/README.md) |
| Kiểm thử End-to-End qua WAN | `passed: true` cho 4 chế độ (`baseline`, `blocking`, `fixed`, `secure`) + HTTPS + audit rule IDs (`942100`, `941100`, `941110`, `941160`, `941390`, `949110`), log block `1900000003`/`1900000010` và PCAP tại [end-to-end-20261221T025944Z/](lab/evidence/end-to-end-20261221T025944Z/) |
| Chrome headless XSS `baseline` | HTTP `200`, alert `LAB-XSS`, marker `LAB-XSS executed`, `passed: true` ([baseline.json](lab/evidence/browser-xss/baseline.json), [baseline.png](lab/evidence/browser-xss/baseline.png)) |
| Chrome headless XSS `blocking` | HTTP **`403`**, `0` alert, `403 Forbidden`, `passed: true` ([blocking.json](lab/evidence/browser-xss/blocking.json), [blocking.png](lab/evidence/browser-xss/blocking.png)) + audit replay [blocking-waf-audit.log — lưu riêng](lab/evidence/README.md) |
| Sửa lỗi `known_hosts` & `Start-ManagementTunnel.ps1` | Đã sửa quoting `UserKnownHostsFile` với khoảng trắng trong đường dẫn (OpenSSH), xóa file thừa `F:\Cyber`, sửa `Start-ManagementTunnel.ps1` tương thích PowerShell 5.1 (không còn phụ thuộc `.ArgumentList`) |
| Dọn cấu hình tạm | Gỡ port bootstrap `2222` khỏi alias `PF_ADMIN_PORTS` (`22 443`) và `Configure-Firewall.php`; dừng helper `serial-console.js`; xóa `configs/serial-credentials.json`; dọn file tạm trong `lab/tmp/` |
| Backup XML pfSense | Xuất ra `lab/configs/pfsense-config-backup.xml` (`18,044` byte, gitignored), SHA-256 `d9839cb669be59208e854f2bc633d06e913bd0b125e524db2e7d5e65d906f9b9`, manifest tại [final-config-manifest.json](lab/evidence/final-config-manifest.json) |
| Hoàn thiện script vận hành | Đã cập nhật `Start-Lab.ps1` (boot pfSense trước, idempotent, chờ readiness, tự gọi Sync), `Stop-Lab.ps1` (tắt `web` → tunnel → `client` → `pfSense` qua SSH `/sbin/shutdown -p now`), `Sync-LabNetwork.ps1`, `Run-EndToEnd.ps1` |
| Nghiệm thu Cold Shutdown & Boot | `passed: true`, tổng `1m21s`, pfSense boot độc lập không cần bridge serial, Docker auto-start (`waf:running:healthy`), HTTP & HTTPS client-through-WAN pass `200/200/403/403` + `Safe mode: True` ([cold-boot-verification.json](lab/evidence/cold-boot-verification.json)) |
| Ảnh chụp GUI pfSense | Đủ 7 ảnh đã xác minh trực quan: Dashboard, Interfaces, Aliases, WAN/LAN/DMZ Rules, NAT Port Forward tại [lab/evidence/pfsense-gui/ — lưu riêng](lab/evidence/README.md) |
| Đồng bộ tài liệu & báo cáo | Đã viết lại [lab/README.md](lab/README.md), cập nhật ghi chú đầu trang & mục 24 của [pfSense_Firewall_XSS_SQLi_Guide.md](pfSense_Firewall_XSS_SQLi_Guide.md), lập [BAO_CAO_THUC_NGHIEM_PFSENSE_WAF.md](BAO_CAO_THUC_NGHIEM_PFSENSE_WAF.md) |

> **Phát hiện nhỏ đã ghi nhận trung thực:** Qua ảnh [05-rules-lan.png — lưu riêng](lab/evidence/README.md), rule Anti-Lockout tự động trên `em1` (`443/80/22` từ `any`) vẫn đang hiển thị vì pfSense CE 2.9.2 không tắt Anti-Lockout bằng khóa `system/disableantilockout` mà script ban đầu đã ghi (nếu cần siết chặt hơn, đổi sang `system/webgui/noantilockout`).

## 3. Các phần ngoài phạm vi / tùy chọn còn lại

1. Tạo bộ slide thuyết trình hoặc video demo quay màn hình.
2. Cài thêm Snort/Suricata trực tiếp trên pfSense (tùy chọn bổ sung nếu giảng viên yêu cầu IDS/IPS trên firewall).
3. Kiểm thử mở rộng: POST/JSON/upload, stored XSS, DOM XSS, false positive diện rộng và đo hiệu năng/tải.
4. Thử nghiệm chạy lab trên máy Mac Apple Silicon.
5. Triển khai production / public ra Internet (lab hiện chỉ chạy trong mạng ảo nội bộ).
6. (Tùy chọn) Tắt Anti-Lockout Rule trên `em1` qua `system/webgui/noantilockout` nếu muốn áp dụng khóa chặt hoàn toàn theo `LAB_ADMIN`.

## 4. Trạng thái đang chạy hiện tại

- **Ba VM đang bật:** `websec-pfsense`, `websec-web`, `websec-client`.
- **Trạng thái mặc định an toàn:** `WAF_MODE=On`, `APP_SAFE_MODE=1` (`waf:running:healthy`), đã kiểm tra qua WAN HTTP/HTTPS đều trả `200` (`Safe mode: True`) cho request hợp lệ và `403` cho payload SQLi/XSS.
- **Tunnel quản trị:** đang chạy (`127.0.0.1:18022 → pfSense → 10.10.20.10:22`).
- **Cầu nối `serial-console.js`:** **đã dừng hẳn**.
- **Dung lượng ổ đĩa trống:** ổ **C** còn khoảng **62,28 GB**, ổ **F** còn khoảng **221,12 GB**.
- **File nhạy cảm:** mật khẩu GUI trong `lab/configs/pfsense-credentials.json`, SSH private key trong `lab/configs/lab_admin_ed25519` và XML backup trong `lab/configs/pfsense-config-backup.xml` đều nằm cục bộ trong `.gitignore`, không đưa vào báo cáo hoặc Git.
