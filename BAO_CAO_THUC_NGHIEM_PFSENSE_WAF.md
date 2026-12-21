> **Bản public:** Đây là tài liệu của lab gốc. VM, bộ cài, credential, XML backup, log/PCAP thô và ảnh GUI được giữ cục bộ. Xem [phạm vi bằng chứng công khai](lab/evidence/README.md). Các lệnh vận hành yêu cầu tạo cấu hình và VM riêng trước.

# Báo cáo thực nghiệm: Bảo vệ website trước XSS và SQL Injection bằng pfSense + WAF

**Ngày chốt báo cáo:** 21/12/2026 (Asia/Saigon)
**Môi trường:** `F:\Cyber Security\WebSec\lab` (VMware Workstation trên Windows)
**Trạng thái:** Hoàn thành triển khai cốt lõi, kiểm thử end-to-end HTTP/HTTPS, đối chiếu trình duyệt Chrome headless, backup cấu hình XML, chu trình cold shutdown/boot và bộ ảnh giao diện quản trị pfSense.

---

## 1. Tóm tắt kiến trúc & phân công bảo vệ

```text
Client thử nghiệm (192.168.190.137) / Windows phía WAN (192.168.190.1)
           ↓
pfSense CE 2.9.2 (em0 WAN: 192.168.190.138 | em1 LAN: 192.168.139.10 | em2 DMZ: 10.10.20.1)
   - Stateful network firewall, NAT port forward (80→8080, 443→8443), cô lập DMZ
           ↓
Ubuntu Server 24.04.5 LTS trong DMZ (10.10.20.10)
   - Reverse proxy WAF: ModSecurity v3.0.18 + ModSecurity-nginx v1.0.5 + OWASP_CRS/4.31.0
   - Kết thúc TLS tại WAF để kiểm tra nội dung HTTP bên trong HTTPS
           ↓
App demo Python + SQLite (chỉ ở mạng Docker backend nội bộ, không publish port 8000)
```

- **pfSense** chịu trách nhiệm lọc gói tầng mạng/giao vận (stateful), NAT, phân vùng WAN/LAN/DMZ và ghi log block. **pfSense mặc định không tự phân tích payload HTTP để làm WAF.**
- **ModSecurity + OWASP CRS** đặt trên Ubuntu trong DMZ chịu trách nhiệm giải mã TLS, kiểm tra nội dung HTTP/HTTPS và chặn các mẫu tấn công XSS/SQLi theo anomaly scoring (`BLOCKING_PARANOIA=1`, `ANOMALY_INBOUND=5`).
- **Sửa mã nguồn ở app (`APP_SAFE_MODE=1`)** giải quyết nguyên nhân gốc: truy vấn tham số hóa cho SQLite và HTML-encoding cho dữ liệu đầu ra phản chiếu.

---

## 2. Cấu hình triển khai thực tế

### 2.1. Máy ảo và phân hoạch mạng

| Máy ảo | Hệ điều hành | Tài nguyên | Địa chỉ / Kết nối |
|---|---|---|---|
| `websec-pfsense` | pfSense CE **2.9.2-RELEASE** (FreeBSD 16.0-CURRENT, ZFS/GPT, BIOS) | 2 vCPU, 2 GB RAM, disk 20 GB | `em0` WAN DHCP `192.168.190.138` (VMnet8), `em1` LAN `192.168.139.10/24` (VMnet1), `em2` DMZ `10.10.20.1/24` (LAN segment riêng) |
| `websec-web` | Ubuntu Server **24.04.5 LTS** (Docker 29.10.2, Compose v5.8.1) | 2 vCPU, 2 GB RAM, disk 30 GB | `10.10.20.10/24` (chỉ có NIC DMZ, gateway `10.10.20.1`, NTP `10.10.20.1`) |
| `websec-client` | Ubuntu Server CLI (`curl`, `jq`, SSH) | 2 vCPU, 1 GB RAM, disk 10 GB | DHCP `192.168.190.137/24` (VMnet8) |

DHCP server của pfSense trên LAN quản trị đã tắt để tránh xung đột với DHCP VMware hiện có. Docker image WAF được ghim digest:

```text
owasp/modsecurity-crs@sha256:254e73f5add9a16a8a18b170da893bf7604619a0ef1bf4156f9c0a20c42cbcfd
```

### 2.2. Nguồn gốc bộ cài và tính toàn vẹn

- Archive tải về: `lab/iso/netgate-installer-v1.2-RELEASE-amd64.iso.gz` (xem [installer-provenance.json — lưu riêng](lab/evidence/README.md)).
- Đối chiếu checksum chính thức từ Netgate khớp **SHA-256**:

```text
184514fe7df0d339362c1e33fa051c464577a450528759b343ade894c7c57955
```

- Bản ISO riêng dùng để cài tự động qua serial console (`lab/iso/netgate-installer-amd64-serial.iso`) đã sửa `boot.config` (`-S115200 -D` → `-S115200 -h`) và `boot/loader.conf` (chi tiết tại [serial-iso-modification.json — lưu riêng](lab/evidence/README.md)). **Không gọi bản ISO serial đã sửa là file nguyên gốc khớp checksum Netgate.** Sau khi cài xong, ISO đã được ngắt khỏi VM và bridge `serial-console.js` đã dừng hoàn toàn.

### 2.3. Alias, Rule, NAT và bản sao lưu cấu hình cuối

Theo manifest cuối [final-config-manifest.json](lab/evidence/final-config-manifest.json):

| Alias | Loại | Giá trị cuối | Ghi chú |
|---|---|---|---|
| `LAB_ADMIN` | host | `192.168.139.1` | Adapter quản trị Windows trên VMnet1 |
| `LAB_CLIENTS` | host | `192.168.190.137 192.168.190.1` | Client CLI + adapter phía WAN của Windows |
| `WAF_HOST` | host | `10.10.20.10` | Ubuntu WAF/App trong DMZ |
| `INTERNAL_NETS` | network | `192.168.139.0/24 10.10.20.0/24 192.168.190.0/24` | Các mạng nội bộ & upstream lab |
| `PF_ADMIN_PORTS` | port | `22 443` | **Đã gỡ port bootstrap `2222`** |
| `WEB_ADMIN_PORTS` | port | `22 8080 8443` | SSH và listener WAF |
| `UPDATE_PORTS` | port | `80 443` | Dùng khi cần cập nhật gói tạm |

- **NAT Port Forward (2 rule):**
  - `WAN_80_TO_WAF`: TCP `WAN address:80` → `10.10.20.10:8080` (nguồn `LAB_CLIENTS`).
  - `WAN_443_TO_WAF`: TCP `WAN address:443` → `10.10.20.10:8443` (nguồn `LAB_CLIENTS`).
- **Firewall rules:** **12 rule cấu hình** (`DMZ_TEMP_UPDATES` đang tắt). Kiểm tra cú pháp `pfctl -nf /tmp/rules.debug` không lỗi.
- **Lưu ý thực tế phát hiện qua ảnh GUI LAN:** Script `Configure-Firewall.php` đặt `system/disableantilockout`, nhưng trên pfSense CE 2.9.2 rule Anti-Lockout tự động (`em1`, cổng `443/80/22` từ `any`) vẫn đang hiển thị tại `Firewall / Rules / LAN` (xem ảnh `05-rules-lan.png`). Việc tắt triệt để Anti-Lockout trên pfSense 2.9.2 cần đặt đúng khóa cấu hình `system/webgui/noantilockout` nếu muốn áp dụng chính sách khóa chặt chỉ cho `LAB_ADMIN`.
- **Sao lưu XML pfSense:** đã xuất ra `lab/configs/pfsense-config-backup.xml` (`18,044` byte, nằm trong `.gitignore`, **không chứa mật khẩu dạng rõ trong báo cáo**), SHA-256:

```text
d9839cb669be59208e854f2bc633d06e913bd0b125e524db2e7d5e65d906f9b9
```

(Ghi chú: không alias hay filter rule nào tham chiếu cổng `2222`; chỉ dòng lịch sử `<revision><description>` ghi nhận thao tác gỡ bỏ cổng `2222`.)

---

## 3. Ảnh chụp giao diện quản trị pfSense

Tất cả ảnh được chụp trực tiếp từ GUI `https://192.168.139.10/` sau khi đăng nhập (xem [manifest.json — lưu riêng](lab/evidence/README.md)).

| # | Ảnh | Nội dung xác minh |
|---|---|---|
| 1 | [01-dashboard.png — lưu riêng](lab/evidence/README.md) | Dashboard: `fw-websec.lab.home.arpa`, pfSense CE `2.9.2-RELEASE`, FreeBSD `16.0-CURRENT`, 3 interface UP (`192.168.190.138`, `192.168.139.10`, `10.10.20.1`), ZFS 6% / 16G |
| 2 | [02-interfaces.png — lưu riêng](lab/evidence/README.md) | Interface Assignments: `WAN → em0 (00:50:56:20:00:10)`, `LAN → em1 (00:50:56:20:00:30)`, `DMZ → em2 (00:50:56:20:00:20)` |
| 3 | [03-aliases.png — lưu riêng](lab/evidence/README.md) | Firewall Aliases (IP): `INTERNAL_NETS`, `LAB_ADMIN`, `LAB_CLIENTS`, `WAF_HOST` |
| 4 | [04-rules-wan.png — lưu riêng](lab/evidence/README.md) | WAN Rules: `WAN_80_TO_WAF`, `WAN_443_TO_WAF` (pass có gắn NAT), `WAN_LAB_BLOCK_OTHER` (block phần còn lại từ `LAB_CLIENTS`) |
| 5 | [05-rules-lan.png — lưu riêng](lab/evidence/README.md) | LAN Rules: `LAN_ADMIN_PFSENSE`, `LAN_DNS`, `LAN_ADMIN_WEB`, `LAN_DEFAULT_BLOCK` (cùng Anti-Lockout Rule mặc định vẫn đang hiển thị như đã ghi nhận ở mục 2.3) |
| 6 | [06-rules-dmz.png — lưu riêng](lab/evidence/README.md) | DMZ Rules: `DMZ_DNS`, `DMZ_NTP`, `DMZ_BLOCK_INTERNAL`, `DMZ_TEMP_UPDATES` (đã tắt), `DMZ_DEFAULT_BLOCK` |
| 7 | [07-nat-port-forward.png — lưu riêng](lab/evidence/README.md) | NAT Port Forward: ánh xạ `WAN:80 → 10.10.20.10:8080` và `WAN:443 → 10.10.20.10:8443` với liên kết rule tự động |

[Dashboard pfSense — lưu riêng](lab/evidence/README.md)

[NAT Port Forward — lưu riêng](lab/evidence/README.md)

---

## 4. Kết quả kiểm thử End-to-End qua WAN pfSense (HTTP & HTTPS)

Nguồn tổng hợp: [result.json](lab/evidence/end-to-end-20261221T025944Z/result.json) (`passed: true`), dữ liệu request/response thực tế từ client `192.168.190.137` đi qua NAT pfSense `192.168.190.138` tới WAF `10.10.20.10`.

| Chế độ | `WAF_MODE` / `APP_SAFE_MODE` | Request hợp lệ (`normal`, `missing`) | SQLi (`missing' OR 1=1 -- `) | XSS (`<script>alert("LAB-XSS")</script>`) |
|---|---|---|---|---|
| `baseline` | `DetectionOnly` / `0` | HTTP `200` / `200` | HTTP `200` — trả **3 dòng**: `Keyboard`, `Monitor`, `Mouse` ([sqli.html — lưu riêng](lab/evidence/README.md)) | HTTP `200` — phản chiếu nguyên `<script>alert("LAB-XSS")</script>` ([xss.html — lưu riêng](lab/evidence/README.md)) |
| `blocking` | `On` / `0` | HTTP `200` / `200` | HTTP **`403`** | HTTP **`403`** |
| `fixed` | `Off` / `1` | HTTP `200` / `200` | HTTP `200` — **`Rows: 0`** ([sqli.html — lưu riêng](lab/evidence/README.md)) | HTTP `200` — đã encode `&lt;script&gt;alert(&quot;LAB-XSS&quot;)&lt;/script&gt;` ([xss.html — lưu riêng](lab/evidence/README.md)) |
| `secure` | `On` / `1` | HTTP `200` / `200` | HTTP **`403`** | HTTP **`403`** |
| `https` | `On` / `1` | HTTPS `200` / `200` | HTTPS **`403`** | HTTPS **`403`** |

### Đối chiếu ModSecurity JSON Audit Log

Nguồn: [status-audit-summary.json](lab/evidence/status-audit-summary.json) và [https-audit-20261221/waf.log — lưu riêng](lab/evidence/README.md).

| Giao dịch | Client IP | URI | HTTP | `is_interrupted` | Rule IDs kích hoạt |
|---|---|---|---|---|---|
| SQLi (HTTP blocking) | `192.168.190.137` | `/search?q=missing%27+OR+1%3d1+--+` | `403` | `true` | `920350`, `942100`, `949110` |
| XSS (HTTP blocking) | `192.168.190.137` | `/xss?q=%3cscript%3ealert%28%22LAB-XSS%22%29%3c%2fscript%3e` | `403` | `true` | `920350`, `941100`, `941110`, `941160`, `941390`, `949110` |
| SQLi (HTTPS) | `192.168.190.137` | `/search?q=missing%27+OR+1%3d1+--+` | `403` | `true` | `920350`, `942100`, `949110` |
| XSS (HTTPS) | `192.168.190.137` | `/xss?q=%3cscript%3ealert%28%22LAB-XSS%22%29%3c%2fscript%3e` | `403` | `true` | `920350`, `941100`, `941110`, `941160`, `941390`, `949110` |

(Rule `920350` cảnh báo `Host` header là địa chỉ IP số — bình thường trong lab nội bộ truy cập bằng IP; các rule `941xxx` là nhóm XSS, `942xxx` là nhóm SQLi và `949110` là rule chặn vượt ngưỡng anomaly score.)

---

## 5. Kiểm thử đối chiếu XSS bằng trình duyệt Chrome thực tế

Thực hiện bằng **Chrome headless `159.0.8154.112`** với profile cô lập trên ổ F (script [browser-xss-check.js](lab/scripts/browser-xss-check.js)) truy cập `http://192.168.190.138/xss?q=...` qua pfSense WAN.

| Ca thử | Kết quả HTTP | Hộp thoại `alert` | Nội dung trang | File kết quả |
|---|---|---|---|---|
| `baseline` (`DetectionOnly`, `APP_SAFE_MODE=0`) | **`200`** | Có: `alert("LAB-XSS")` | Chèn được DOM marker `LAB-XSS executed` | [baseline.json](lab/evidence/browser-xss/baseline.json), [baseline.png](lab/evidence/browser-xss/baseline.png) |
| `blocking` (`WAF_MODE=On`, `APP_SAFE_MODE=0`) | **`403`** | **0 dialog** | `403 Forbidden` (`nginx`) | [blocking.json](lab/evidence/browser-xss/blocking.json), [blocking.png](lab/evidence/browser-xss/blocking.png) |

![Chrome XSS Baseline](lab/evidence/browser-xss/baseline.png)

![Chrome XSS Blocking](lab/evidence/browser-xss/blocking.png)

> Lưu ý trung thực: ảnh `baseline.png` chụp trang **sau** khi xử lý sự kiện alert (sự kiện alert được ghi trong `baseline.json`). Do lần đầu capture log trực tiếp khi chạy `blocking` bị lỗi chuỗi `--since`, file [blocking-waf-audit.log — lưu riêng](lab/evidence/README.md) được thu bằng cách gửi lại đúng URL payload đó qua `curl/8.23.0` từ `192.168.190.1` dưới `WAF_MODE=On` (cùng tập rule OWASP CRS `4.31.0`), ghi nhận HTTP `403`, `is_interrupted: true`, tổng anomaly score `23`, các rule IDs `920350`, `941100`, `941110`, `941160`, `941390`, `949110`.

---

## 6. Kiểm thử cô lập mạng & lọc lưu lượng

| Ca thử | Kết quả client/web | Bằng chứng log pfSense |
|---|---|---|
| Client WAN (`192.168.190.137`) → `192.168.190.138:8000` | Timeout sau `2002 ms` ([wan8000.txt — lưu riêng](lab/evidence/README.md)) | `block,in` trên `em0`, tracker **`1900000003`**, TCP dst port `8000` |
| Web DMZ (`10.10.20.10`) → GUI LAN (`192.168.139.10:443`) | Timeout sau `2002 ms` ([dmz-to-lan.txt — lưu riêng](lab/evidence/README.md)) | `block,in` trên `em2`, tracker **`1900000010`**, TCP dst port `443` |

Bằng chứng bổ sung: [firewall-blocks.log — lưu riêng](lab/evidence/README.md), [pf-rules-nat-states.txt — lưu riêng](lab/evidence/README.md), [websec-wan.pcap — lưu riêng](lab/evidence/README.md), [websec-dmz.pcap — lưu riêng](lab/evidence/README.md).

---

## 7. Kiểm thử vận hành & chu trình Cold Shutdown / Boot

Sau khi hoàn thiện [Stop-Lab.ps1](lab/scripts/Stop-Lab.ps1) (tắt `web` → tunnel → `client` → `pfSense` qua SSH `/sbin/shutdown -p now`), [Start-Lab.ps1](lab/scripts/Start-Lab.ps1) (bật `pfSense` trước → chờ SSH → bật `web`/`client` → mở tunnel → chờ WAF → đồng bộ DHCP) và [Sync-LabNetwork.ps1](lab/scripts/Sync-LabNetwork.ps1), đã chạy một chu trình đầy đủ (kết quả tại [cold-boot-verification.json](lab/evidence/cold-boot-verification.json)):

- **Tổng thời gian tắt + bật lại:** `1m21s`.
- **Sau `Stop-Lab.ps1`:** `0` VM chạy, `0` tiến trình tunnel `18022`, `0` tiến trình `serial-console.js`.
- **Sau `Start-Lab.ps1`:** `3` VM chạy (pfSense boot độc lập không cần cầu nối serial), `LAB_CLIENTS` đồng bộ `up-to-date`, Docker container tự khởi động (`app:running:`, `waf:running:healthy`), chế độ mặc định `WAF_MODE=On`, `APP_SAFE_MODE=1`.
- **Kiểm tra live từ client qua WAN pfSense sau khi boot:**
  - HTTP: `/` → `200` (`Safe mode: True`), `/search?q=Keyboard` → `200`, SQLi → `403`, XSS → `403`.
  - HTTPS: `/` → `200` (`Safe mode: True`), `/search?q=Keyboard` → `200`, SQLi → `403`, XSS → `403`.

Ngoài ra đã sửa lỗi quoting `UserKnownHostsFile` trên Windows OpenSSH khi đường dẫn chứa khoảng trắng (`F:\Cyber Security\WebSec\...`) và xóa file thừa `F:\Cyber`; hiện toàn bộ script SSH dùng đúng `lab/configs/known_hosts`.

---

## 8. Phạm vi & giới hạn trung thực

1. Lab hiện bảo vệ website trong mạng ảo nội bộ VMware, **không** public ra Internet và **không** phải triển khai production.
2. Chức năng chặn payload XSS/SQLi thực hiện bởi **WAF ModSecurity/OWASP CRS trong DMZ**, **không** phải Snort/Suricata cài trên pfSense.
3. Bộ mẫu kiểm thử mới tập trung vào **reflected XSS** và **SQLi trên SQLite** với ứng dụng demo nhỏ; chưa bao gồm POST/JSON/upload, stored/DOM XSS, bộ kiểm thử false positive lớn hay đo hiệu năng/chịu tải.
4. Rule Anti-Lockout mặc định của pfSense 2.9.2 vẫn đang hiển thị trên giao diện `em1` (đã ghi nhận rõ ở mục 2.3 để tránh hiểu nhầm so với dự định ban đầu).
5. Chưa nghiệm thu chạy bộ lab này trên Mac Apple Silicon; chưa tạo video demo hoặc bộ slide thuyết trình hoàn chỉnh.
