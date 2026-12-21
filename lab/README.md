> **Bản public:** Đây là tài liệu của lab gốc. VM, bộ cài, credential, XML backup, log/PCAP thô và ảnh GUI được giữ cục bộ. Xem [phạm vi bằng chứng công khai](evidence/README.md). Các lệnh vận hành yêu cầu tạo cấu hình và VM riêng trước.

# WebSec Lab: pfSense CE 2.9.2 + WAF (ModSecurity / OWASP CRS)

Cập nhật: **21/12/2026 (Asia/Saigon)**. Lab đã cài đặt hoàn chỉnh, kiểm thử end-to-end qua WAN pfSense (HTTP/HTTPS), đối chiếu XSS bằng trình duyệt Chrome thực tế, xuất backup XML pfSense, nghiệm thu chu trình cold shutdown/boot và thu bộ ảnh giao diện quản trị pfSense.

- **Báo cáo thực nghiệm chi tiết:** [BAO_CAO_THUC_NGHIEM_PFSENSE_WAF.md](../BAO_CAO_THUC_NGHIEM_PFSENSE_WAF.md)
- **Trạng thái triển khai tổng thể:** [TRANG_THAI_TRIEN_KHAI_PFSENSE.md](../TRANG_THAI_TRIEN_KHAI_PFSENSE.md)
- **Tài liệu lý thuyết & hướng dẫn:** [pfSense_Firewall_XSS_SQLi_Guide.md](../pfSense_Firewall_XSS_SQLi_Guide.md)

## 1. Kiến trúc thực tế

```text
Client thử nghiệm (192.168.190.137) / Windows phía WAN (192.168.190.1)
           ↓
pfSense CE 2.9.2 (WAN em0: 192.168.190.138, LAN em1: 192.168.139.10, DMZ em2: 10.10.20.1)
   - Lọc mạng stateful, NAT port forward 80→8080 & 443→8443, cô lập DMZ
           ↓
Ubuntu Server 24.04.5 LTS trong DMZ (10.10.20.10)
   - WAF: ModSecurity v3 + OWASP CRS (image ghim SHA-256 digest), kết thúc TLS
   - App demo Python + SQLite (chỉ ở mạng backend nội bộ, không publish port 8000)
```

> Lưu ý: **pfSense mặc định là network firewall, không tự là WAF.** Thành phần trực tiếp kiểm tra/chặn payload XSS và SQLi trong HTTP/HTTPS là container WAF ModSecurity/OWASP CRS chạy trong DMZ.

## 2. Cấu hình VM và mạng

| VM | Hệ điều hành | Tài nguyên | Vai trò |
|---|---|---|---|
| `vms/websec-pfsense/websec-pfsense.vmx` | pfSense CE **2.9.2-RELEASE** (ZFS/GPT, BIOS) | 2 vCPU, 2 GB RAM, disk 20 GB | Firewall/router/NAT 3 NIC |
| `vms/websec-web/websec-web.vmx` | Ubuntu Server **24.04.5 LTS** (Docker 29.10.2, Compose v5.8.1) | 2 vCPU, 2 GB RAM, disk 30 GB | WAF + App demo trong DMZ |
| `vms/websec-client/websec-client.vmx` | Ubuntu Server CLI | 2 vCPU, 1 GB RAM, disk 10 GB | Client kiểm thử curl/jq/SSH |

Mạng VMware hiện có được giữ nguyên (không chỉnh subnet toàn cục):

| Vùng | Mạng VMware | Địa chỉ | MAC |
|---|---|---|---|
| WAN | VMnet8 NAT | `192.168.190.0/24` (pfSense DHCP `192.168.190.138`, client `192.168.190.137`) | pfSense `00:50:56:20:00:10`, client `00:50:56:20:10:50` |
| LAN quản trị | VMnet1 | `192.168.139.0/24` (pfSense `192.168.139.10`, Windows `192.168.139.1`, DHCP pfSense OFF) | `00:50:56:20:00:30` |
| DMZ | LAN segment riêng | `10.10.20.0/24` (pfSense `10.10.20.1`, web `10.10.20.10`) | pfSense `00:50:56:20:00:20` |

## 3. Cấu hình WAF & App mặc định

File `app/.env` giữ chế độ an toàn mặc định:

- `WAF_MODE=On`
- `APP_SAFE_MODE=1`
- `WAF_BIND_IP=10.10.20.10` (`8080/tcp` HTTP, `8443/tcp` HTTPS)
- `CRS_IMAGE=owasp/modsecurity-crs@sha256:254e73f5add9a16a8a18b170da893bf7604619a0ef1bf4156f9c0a20c42cbcfd`

Service `websec-lab.service` trên Ubuntu DMZ tự khởi động container khi VM boot.

## 4. Các script vận hành và kiểm thử

Chạy bằng Windows PowerShell tại thư mục gốc `F:\Cyber Security\WebSec`:

```powershell
# Khởi động cả 3 VM theo thứ tự (pfSense trước → web & client), mở tunnel SSH và đồng bộ DHCP/alias
.\lab\scripts\Start-Lab.ps1

# Tắt mềm cả 3 VM theo thứ tự an toàn (web → tunnel → client → pfSense qua SSH shutdown -p now)
.\lab\scripts\Stop-Lab.ps1

# Kết nối SSH tới từng máy (sử dụng configs/known_hosts và quoting tương thích khoảng trắng)
.\lab\scripts\Connect-Lab.ps1 -Role firewall
.\lab\scripts\Connect-Lab.ps1 -Role web
.\lab\scripts\Connect-Lab.ps1 -Role client

# Đồng bộ lại IP DHCP WAN/client và alias LAB_CLIENTS trên pfSense nếu DHCP đổi IP
.\lab\scripts\Sync-LabNetwork.ps1

# Chạy lại bộ kiểm thử end-to-end 4 chế độ + HTTPS + lọc mạng + PCAP (tự khôi phục secure)
.\lab\scripts\Run-EndToEnd.ps1

# Kiểm thử XSS bằng Chrome headless (lưu baseline/blocking vào evidence/browser-xss/)
node .\lab\scripts\browser-xss-check.js baseline
node .\lab\scripts\browser-xss-check.js blocking

# Chụp 7 trang giao diện quản trị pfSense vào evidence/pfsense-gui/
node .\lab\scripts\capture-pfsense-gui.js
```

> Lưu ý: `Stop-Lab.ps1` hỗ trợ `-Force` chỉ khi cần tắt cưỡng bức VM treo; mặc định chỉ tắt mềm và báo cảnh báo nếu timeout.

## 5. Bảo mật cục bộ & Git hygiene

Các file nhạy cảm và dung lượng lớn được lưu cục bộ trên ổ **F** và đã nằm trong `.gitignore`:

- `configs/pfsense-credentials.json` (mật khẩu admin GUI ngẫu nhiên + `client_ip`)
- `configs/lab_admin_ed25519` (private SSH key)
- `configs/pfsense-config-backup.xml` (bản sao lưu XML pfSense, SHA-256 ghi trong `evidence/final-config-manifest.json`)
- `vms/`, `iso/`, `downloads/`, `tmp/`, `configs/*seed*/`, `evidence/*.log`

Không chép mật khẩu, `<bcrypt-hash>`, private key hoặc token vào báo cáo, chat hay Git.

## 6. Mục lục bằng chứng (`evidence/`)

| Đường dẫn | Nội dung |
|---|---|
| `evidence/end-to-end-20261221T025944Z/` | Kết quả 4 chế độ HTTP + HTTPS qua WAN pfSense, log block tracker `1900000003`/`1900000010`, rule/NAT/state và PCAP WAN/DMZ |
| `evidence/status-audit-summary.json` | Tóm tắt rule IDs ModSecurity cho SQLi (`942100`, `949110`) và XSS (`941100`, `941110`, `949110`) |
| `evidence/https-audit-20261221/waf.log` | Audit log bổ sung xác nhận kiểm tra HTTP bên trong HTTPS |
| `evidence/browser-xss/` | Bằng chứng Chrome headless: `baseline.json/png`, `blocking.json/png`, `blocking-waf-audit.log` |
| `evidence/pfsense-gui/` | 7 ảnh giao diện pfSense (`01-dashboard.png` .. `07-nat-port-forward.png`) + `manifest.json` |
| `evidence/cold-boot-verification.json` | Nghiệm thu chu trình cold shutdown & cold boot (không cần `serial-console.js`) |
| `evidence/final-config-manifest.json` | Manifest cấu hình cuối, SHA-256 backup XML, danh sách alias (đã gỡ port `2222`) & rule/NAT |
| `evidence/installer-provenance.json` | Nguồn gốc và SHA-256 archive installer Netgate gốc |
| `evidence/serial-iso-modification.json` | Ghi nhận thay đổi cấu hình console trên bản ISO serial riêng |
| `evidence/local-smoke-20261220T174124Z/` | Smoke test cục bộ WAF/App giai đoạn đầu trước khi chuyển DMZ |

## 7. Ghi chú về bộ cài và giới hạn

- Archive gốc `netgate-installer-v1.2-RELEASE-amd64.iso.gz` khớp SHA-256 chính thức từ Netgate (`184514fe7df0d339362c1e33fa051c464577a450528759b343ade894c7c57955`).
- Bản ISO serial (`iso/netgate-installer-amd64-serial.iso`) chỉ thay đổi cấu hình boot console để cài tự động; **không** gọi bản này là ISO nguyên gốc khớp checksum Netgate.
- Helper `scripts/serial-console.js` đã dừng và `configs/serial-credentials.json` đã xóa sau khi hoàn tất cài đặt.
- Port bootstrap `2222` đã được gỡ khỏi alias `PF_ADMIN_PORTS` (`22 443`).
