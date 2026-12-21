> **Bản public:** Đây là tài liệu của lab gốc. VM, bộ cài, credential, XML backup, log/PCAP thô và ảnh GUI được giữ cục bộ. Xem [phạm vi bằng chứng công khai](lab/evidence/README.md). Các lệnh vận hành yêu cầu tạo cấu hình và VM riêng trước.

# Firewall và pfSense: kiến thức, cài đặt và lab bảo vệ website trước XSS/SQL Injection

> **Trạng thái triển khai thực tế mới nhất:** [TRANG_THAI_TRIEN_KHAI_PFSENSE.md](TRANG_THAI_TRIEN_KHAI_PFSENSE.md) và báo cáo thực nghiệm [BAO_CAO_THUC_NGHIEM_PFSENSE_WAF.md](BAO_CAO_THUC_NGHIEM_PFSENSE_WAF.md). Lab đã cài đặt hoàn tất pfSense CE 2.9.2, WAF trong DMZ, kiểm thử end-to-end HTTP/HTTPS, đối chiếu Chrome headless, backup XML, cold boot/shutdown và ảnh GUI.

> Đề tài: **Give an overview of firewall. Study the architecture, operations, rule creation, and installation of the pfSense firewall. Install and demonstrate pfSense to protect a website against XSS and SQL Injection attacks.**
>
> Ngôn ngữ: tiếng Việt. Đối chiếu tài liệu trực tuyến ngày **20/12/2026**. Tên menu và package có thể khác giữa pfSense CE, Plus và các phiên bản. Các kết quả có chữ **dự kiến** là tiêu chí để tự đo, không phải số liệu thực nghiệm đã thu được trên máy của bạn.

**Cách đọc:** phần 1–5 để nắm lý thuyết; phần 6–10 để dựng lab; phần 11–14 để demo và phân tích; phần 16–19 để viết báo cáo, thuyết trình và ôn bảo vệ. Phần 21 ghi kết quả chạy thử riêng của bộ app/WAF trong tài liệu.

## 1. Hiểu đúng đề và chọn cách triển khai

Đề có năm phần: tổng quan firewall; kiến trúc pfSense; cơ chế hoạt động; tạo rule và cài đặt; thực nghiệm bảo vệ website trước XSS/SQL Injection.

**Điểm phải nói rõ khi bảo vệ: pfSense mặc định là stateful network firewall, không tự trở thành Web Application Firewall (WAF).** Rule cho phép TCP/80 hoặc TCP/443 chỉ quyết định kết nối nào được đi qua. Request bình thường và request chứa SQLi/XSS có thể cùng IP, cùng cổng và cùng trạng thái TCP. Netgate cũng nêu rõ port forwarding không phân biệt payload độc hại với payload lành tính. [Nguồn: Netgate — Port Forwarding](https://docs.netgate.com/pfsense/en/latest/nat/port-forwards.html)

Mô hình chính của tài liệu:

```text
Client ngoài mạng → pfSense [lọc mạng, NAT, phân vùng]
                 → WAF [kết thúc TLS, kiểm tra HTTP, ModSecurity + OWASP CRS]
                 → Website [xử lý nghiệp vụ và truy vấn CSDL]
```

Trong báo cáo, đặt tên giải pháp là **“Bảo vệ website bằng pfSense kết hợp WAF ModSecurity/OWASP CRS”**. pfSense kiểm soát đường vào và cô lập DMZ; WAF trực tiếp nhận diện/chặn các mẫu XSS, SQLi trong HTTP; mã nguồn an toàn xử lý nguyên nhân gốc.

Nếu giảng viên yêu cầu chức năng phát hiện/chặn chạy **trên pfSense**, có thể bổ sung Snort/Suricata. Phần 14 trình bày hướng này và giới hạn với HTTPS. Không trình bày WAF đặt trên Ubuntu như một tính năng có sẵn của pfSense.

### Những gì cần bàn giao cho đề tài

| Yêu cầu đề | Nội dung cần có | Minh chứng |
|---|---|---|
| Overview of firewall | Khái niệm, phân loại, vị trí, giới hạn | Sơ đồ và bảng so sánh |
| Architecture | FreeBSD, PF, interface, dịch vụ, quản trị | Dashboard, sơ đồ WAN/LAN/DMZ |
| Operations | Stateful filtering, NAT, định tuyến, log | State table và packet capture |
| Rule creation | Action, interface, source/destination, thứ tự | Rule table và kiểm thử allow/block |
| Installation | Chuẩn bị VM, installer, IP, wizard | Ảnh console và GUI |
| Protect website | pfSense + WAF, xử lý HTTPS | NAT đến WAF, backend không public |
| Demonstration | Trước/sau, request hợp lệ, XSS, SQLi | HTTP status, nội dung, log liên quan |

## 2. Tổng quan firewall

### 2.1. Firewall là gì?

Firewall là điểm thực thi chính sách giữa các vùng mạng hoặc trên một máy: cho phép, từ chối và ghi nhận lưu lượng theo điều kiện đã cấu hình. Ví dụ: Internet chỉ được đến dịch vụ web công khai; máy trong DMZ không được chủ động kết nối vào mạng quản trị.

Các thuật ngữ:

| Thuật ngữ | Ý nghĩa |
|---|---|
| Packet | Đơn vị dữ liệu mạng; chứa header và payload |
| Flow/connection | Luồng trao đổi giữa các endpoint |
| Interface | Cổng mạng vật lý hoặc logic |
| WAN | Phía upstream/ngoài mạng cần bảo vệ |
| LAN | Mạng nội bộ; trong lab này dùng làm mạng quản trị |
| DMZ | Vùng riêng cho dịch vụ được truy cập từ bên ngoài |
| Ingress/egress | Lưu lượng đi vào/đi ra một điểm quan sát |
| Policy/rule | Chính sách tổng thể/quy tắc cụ thể |
| Default deny | Không được cho phép rõ ràng thì từ chối |
| Least privilege | Chỉ cấp quyền và đường mạng cần thiết |
| Defense in depth | Nhiều lớp kiểm soát có vai trò khác nhau |

### 2.2. Các loại firewall

| Loại | Dựa vào | Ưu điểm | Giới hạn |
|---|---|---|---|
| Stateless packet filter | IP, port, protocol, cờ TCP | Đơn giản, nhanh | Không theo dõi đầy đủ phiên |
| Stateful firewall | Header + trạng thái kết nối | Cho phép lưu lượng trả lời theo state | Không tự hiểu mọi hành vi ứng dụng |
| Application proxy | Đại diện kết nối ở tầng ứng dụng | Có thể kiểm tra giao thức cụ thể | Thêm độ trễ và cấu hình |
| NGFW | Kết hợp lọc mạng, nhận diện ứng dụng, IPS… | Quản lý nhiều lớp | Khả năng thực tế tùy sản phẩm/license |
| WAF | HTTP request/response | Phù hợp SQLi/XSS và chính sách web | Có false positive/false negative |
| Host firewall | Lưu lượng của một máy | Bảo vệ cả khi đường mạng thay đổi | Cần quản trị trên từng host |

Phân loại theo nơi triển khai còn có firewall phần cứng, phần mềm, máy ảo và dịch vụ đám mây. “Phần cứng” không đồng nghĩa với an toàn hơn mọi cấu hình phần mềm.

### 2.3. Firewall làm được và không làm được gì?

Firewall giúp giảm bề mặt truy cập, phân vùng, kiểm soát chiều kết nối, ghi log, giới hạn một số kiểu lưu lượng và hỗ trợ VPN. Tuy nhiên:

- Lưu lượng không đi qua firewall sẽ không được lớp đó kiểm soát.
- Cổng được phép vẫn có thể mang request độc hại.
- Nội dung HTTPS bị mã hóa trên đường truyền; muốn phân tích HTTP phải có vị trí được phép kết thúc TLS hoặc kiểm tra tại endpoint.
- Rule sai, dịch vụ lỗi, tài khoản bị lộ và logic nghiệp vụ lỗi vẫn gây rủi ro.
- NAT là cơ chế dịch địa chỉ/cổng, không thay thế chính sách bảo mật.
- WAF không thay thế việc sửa ứng dụng; chặn được vài mẫu thử không chứng minh ngăn được mọi biến thể.

## 3. Kiến trúc pfSense

### 3.1. Các thành phần

pfSense là nền tảng firewall/router dựa trên FreeBSD, sử dụng PF để lọc gói và quản lý state/NAT. CE là Community Edition; Plus có vòng đời và các khả năng riêng. Lab học tập có thể chọn CE cho máy ảo x86-64; ghi đúng phiên bản thực tế thay vì mặc định CE và Plus giống nhau.

```text
                    QUẢN TRỊ / ĐIỀU KHIỂN
             WebGUI | console | cấu hình | package
                             ↓
                    HỆ ĐIỀU HÀNH FreeBSD
                             ↓
                  XỬ LÝ LƯU LƯỢNG QUA PF
        interfaces → filtering/state/NAT → routing/output
                             ↕
        DNS | DHCP | VPN | logging | monitoring | IDS/IPS tùy chọn
```

Đây là sơ đồ chức năng, không phải thứ tự xử lý từng hook trong kernel.

| Thành phần | Vai trò trong đề tài |
|---|---|
| PF | Lọc kết nối, lưu state, NAT |
| Routing | Chuyển gói giữa WAN/LAN/DMZ |
| WebGUI/console | Cấu hình và khôi phục quản trị |
| DNS/DHCP | Dịch vụ hạ tầng nếu bật |
| Logs/diagnostics | Xác minh rule và xử lý lỗi |
| Package | Mở rộng chức năng khi cần |

Snort/Suricata là package IDS/IPS tùy chọn; khả năng có sẵn phụ thuộc nền tảng và repository. HAProxy là reverse proxy/load balancer, **cài HAProxy đơn thuần không đồng nghĩa có bộ rule WAF chống SQLi/XSS**. [Nguồn: Netgate — Packages](https://docs.netgate.com/pfsense/en/latest/packages/index.html)

### 3.2. Các mô hình mạng

- **Hai interface:** WAN và LAN; dễ bắt đầu nhưng web server nằm chung mạng nội bộ sẽ khó cô lập hơn.
- **Ba interface:** WAN, LAN quản trị, DMZ dịch vụ; phù hợp đề tài này.
- **VLAN:** chia nhiều mạng logic trên hạ tầng switch/hypervisor; cần cấu hình trunk/access đúng.
- **HA:** hai firewall, đồng bộ cấu hình/state và địa chỉ dự phòng; phần mở rộng, không cần cho demo cơ bản.

## 4. Cơ chế hoạt động cần nắm

### 4.1. Stateful filtering

Một kết nối mới phù hợp pass rule sẽ được ghi vào state table. Lưu lượng trả lời phù hợp state được cho qua; không cần tạo một rule đối xứng chỉ để nhận trả lời. State còn có timeout và các thuộc tính theo giao thức. [Nguồn: Netgate — Firewall Fundamentals](https://docs.netgate.com/pfsense/en/latest/firewall/fundamentals.html)

Ví dụ: client gửi SYN tới web server, kết nối được cho phép, server gửi SYN/ACK về và khớp state. “Stateful” không có nghĩa là hiểu câu SQL hoặc biết JavaScript có an toàn hay không.

Khi đổi pass thành block, kết nối cũ có thể tiếp tục nhờ state đã có. Khi kiểm thử, dùng kết nối mới và xóa **state liên quan** ở Diagnostics > States nếu cần; tránh xóa toàn bộ state làm mất phiên quản trị.

### 4.2. Rule đặt ở đâu và xét thế nào?

Rule trên tab interface thông thường áp dụng lúc gói **đi vào pfSense qua interface đó**. Client ngoài mạng khởi tạo kết nối thì xét WAN; host DMZ khởi tạo kết nối mới thì xét DMZ. Trong danh sách interface, rule phù hợp đầu tiên quyết định; vì thế đặt ngoại lệ hẹp trước rule rộng. [Nguồn: Netgate — Rule Methodology](https://docs.netgate.com/pfsense/en/latest/firewall/rule-methodology.html)

Không suy rộng thành “mọi rule luôn first match”: floating rule có chế độ khác khi không bật Quick; còn rule tự động và interface group cũng ảnh hưởng. Lab cơ bản nên tránh floating/group rule để luồng xử lý dễ kiểm chứng.

### 4.3. NAT và lọc mạng

- **Port forward/Destination NAT:** đổi địa chỉ/cổng đích để công bố dịch vụ bên trong.
- **Outbound NAT/Source NAT:** thường đổi IP nguồn private thành WAN khi đi Internet.
- **1:1 NAT:** ánh xạ địa chỉ theo cấu hình; không cần trong lab.

Với kết nối mới đi vào WAN trong cấu hình port forward thông thường, destination NAT diễn ra trước rule lọc tương ứng. Vì thế WAN pass rule gắn với port forward sẽ có đích là **IP/cổng bên trong sau dịch**, không phải lúc nào cũng là WAN address/cổng công khai. [Nguồn: Netgate — Ordering of NAT and Firewall Processing](https://docs.netgate.com/pfsense/en/latest/nat/process-order.html)

Ví dụ lab:

```text
Client 10.10.10.50:any → 10.10.10.2:80
NAT đổi đích          → 10.10.20.10:8080
WAN filter cho phép   → 10.10.20.10:8080
WAF mở kết nối khác   → app:8000 trong Docker network
```

State/NAT xử lý lưu lượng trả lời để client tiếp tục thấy endpoint đã truy cập. Trong mô hình này WAF tạo kết nối mới đến ứng dụng, nên IP TCP mà backend nhìn thấy thường là IP proxy. Header X-Forwarded-For chỉ nên được tin từ proxy đã xác thực/kiểm soát.

### 4.4. Pass, Block và Reject

| Action | Hành vi | Dấu hiệu thường gặp |
|---|---|---|
| Pass | Cho phép theo rule và state | Kết nối thiết lập được |
| Block | Bỏ gói im lặng | Timeout |
| Reject | Từ chối bằng phản hồi phù hợp TCP/UDP | Bị từ chối nhanh |

Không suy luận tuyệt đối chỉ từ timeout: route sai hoặc server tắt cũng gây timeout. Phải đối chiếu log/capture. [Nguồn: Netgate — Block vs. Reject](https://docs.netgate.com/pfsense/en/latest/firewall/fundamentals.html)

## 5. XSS, SQL Injection và lý do cần WAF

### 5.1. SQL Injection

SQLi xảy ra khi dữ liệu không tin cậy trở thành một phần cú pháp truy vấn SQL. Cách sửa chính là **parameterized query**, cùng allow-list cho tên cột/hướng sort động và quyền CSDL tối thiểu. Không coi kiểm tra chuỗi đầu vào hay escape thủ công là phương án thay thế binding. [Nguồn: OWASP — SQL Injection Prevention](https://cheatsheetseries.owasp.org/cheatsheets/SQL_Injection_Prevention_Cheat_Sheet.html)

Ví dụ minh họa, dữ liệu demo:

```python
# Có lỗi: trộn dữ liệu vào cấu trúc SQL.
sql = "SELECT name FROM products WHERE name LIKE '%" + q + "%'"

# Sửa: câu SQL cố định; dữ liệu truyền riêng.
rows = db.execute(
    "SELECT name FROM products WHERE name LIKE ?", ("%" + q + "%",)
).fetchall()
```

Các nhóm thường gặp: error-based, union-based và blind SQLi. Đề tài này chỉ cần một kiểm thử đọc dữ liệu giả để chỉ ra truy vấn bị thay đổi, không cần trích xuất dữ liệu hay khai thác sâu.

### 5.2. Cross-Site Scripting

XSS xảy ra khi dữ liệu không tin cậy được trình duyệt diễn giải thành nội dung có thể thực thi trong ngữ cảnh website. Ba nhóm cần phân biệt: reflected, stored và DOM-based. Phòng ngừa bằng encoding theo ngữ cảnh, template an toàn và sanitizer phù hợp khi cho phép HTML; CSP là lớp bổ sung. [Nguồn: OWASP — XSS Prevention](https://cheatsheetseries.owasp.org/cheatsheets/Cross_Site_Scripting_Prevention_Cheat_Sheet.html)

| Nhóm | Dữ liệu nguy hiểm đến từ đâu? | Lưu ý với WAF |
|---|---|---|
| Reflected | Request được phản chiếu vào response | WAF có thể thấy đầu vào trên đường HTTP |
| Stored | Dữ liệu được lưu rồi hiển thị lại | Phải xét cả bước ghi và bước đọc |
| DOM-based | JavaScript phía client đưa dữ liệu vào sink nguy hiểm | Có trường hợp dữ liệu không tới server |

Ví dụ fragment sau `#` trong URL không được gửi trong HTTP request. Vì vậy không thể tuyên bố WAF phía server ngăn được mọi DOM XSS.

### 5.3. Phân chia vai trò

| Lớp | Mục tiêu chính | Kiểm chứng trong lab |
|---|---|---|
| pfSense | Chỉ mở đường dịch vụ cần thiết, chặn đường khác, cô lập mạng | HTTP được vào WAF, cổng khác bị block |
| WAF | Phân tích HTTP và áp dụng bộ rule web | Mẫu SQLi/XSS bị từ chối, log có rule |
| Application | Không tạo lỗ hổng từ dữ liệu đầu vào | Sau sửa code, tắt chặn WAF vẫn không tái hiện lỗi |

### 5.4. HTTPS

Nếu TLS chỉ kết thúc ở backend, pfSense/IDS trên đường truyền không đọc được query/body HTTP. Mô hình đề xuất kết thúc TLS tại WAF để WAF xử lý nội dung rõ rồi chuyển request vào backend. Khi triển khai thực tế có thể mã hóa lại WAF → backend và kiểm tra chứng chỉ backend; quản lý private key và trust đúng.

Chứng chỉ tự ký dùng trong lab cần được client tin cậy có kiểm soát. Tùy chọn curl `-k` ở phần demo chỉ phục vụ chứng chỉ tự ký trong lab.

## 6. Thiết kế lab

### 6.1. Phạm vi

Lab sử dụng các máy ảo do bạn quản lý, dữ liệu giả và lưu lượng thử có giới hạn. Không publish website cố ý có lỗi ra Internet. Upstream NAT chỉ để tải installer/image/cập nhật; không cấu hình port forward từ router Internet vào lab.

### 6.2. Sơ đồ

```mermaid
flowchart LR
    U[Upstream NAT / Internet để tải phần mềm] --- W[WAN-LAB 10.10.10.0/24]
    C[Client thử nghiệm 10.10.10.50] --- W
    W ---|WAN 10.10.10.2| P[pfSense]
    P ---|LAN 10.10.30.1| A[Admin 10.10.30.10]
    P ---|DMZ 10.10.20.1| H[Ubuntu Docker host 10.10.20.10]
    H --- F[WAF container :8080 / :8443]
    F --- B[App container :8000, không publish]
```

Docker host và hai container cùng một VM giúp tiết kiệm RAM. Đường WAF → app nằm trong Docker network, không đi qua pfSense; phần này do Docker networking và host kiểm soát.

### 6.3. Tài nguyên gợi ý

Đây là cấu hình lab đề xuất, không phải yêu cầu tối thiểu của hãng:

| VM | CPU | RAM | Disk | NIC |
|---|---:|---:|---:|---|
| pfSense CE | 2 vCPU | 2–4 GB | 20 GB | 3 |
| Ubuntu Server + Docker | 2 vCPU | 2–4 GB | 25 GB | 1 DMZ |
| Client Linux/Windows | 1–2 vCPU | 1–2 GB hoặc hơn | Theo OS | 1 WAN-LAB |
| Admin | 1–2 vCPU | Theo OS | Theo OS | 1 LAN |

Có thể dùng máy host làm Admin qua host-only adapter nếu host có IP trong LAN. Không cấp thêm NIC LAN/DMZ cho client thử nghiệm vì dễ tạo đường đi tắt. RAM host 16 GB thuận tiện hơn; 8 GB cần giảm VM hoặc dùng host làm Admin.

Netgate công bố mức tối thiểu cho phần cứng bên thứ ba là CPU amd64, RAM 1 GB, disk 8 GB và NIC tương thích; chạy thêm package cần sizing cao hơn. [Nguồn: Netgate — Minimum Hardware Requirements](https://docs.netgate.com/pfsense/en/latest/hardware/minimum-requirements.html)

### 6.4. Kế hoạch địa chỉ

| Mạng/thiết bị | Địa chỉ | Gateway |
|---|---|---|
| Upstream NAT gateway | 10.10.10.1/24 | Do hypervisor cung cấp |
| pfSense WAN | 10.10.10.2/24 | 10.10.10.1 |
| Client thử nghiệm | 10.10.10.50/24 | 10.10.10.1 |
| pfSense DMZ | 10.10.20.1/24 | Không đặt upstream gateway |
| Ubuntu web host | 10.10.20.10/24 | 10.10.20.1 |
| pfSense LAN | 10.10.30.1/24 | Không đặt upstream gateway |
| Admin | 10.10.30.10/24 | 10.10.30.1 |

Các subnet không được trùng mạng thật/VPN/Docker network. Nếu trùng, đổi đồng bộ bảng IP, rule, URL và biến môi trường.

Với VirtualBox có thể tạo **NAT Network** tên WAN-LAB dùng subnet 10.10.10.0/24; kiểm tra gateway thực tế trong cấu hình. Đây là NAT Network dùng chung, không phải mỗi VM dùng một NAT adapter độc lập. Với VMware/Hyper-V dùng switch tương đương, thay gateway theo giá trị thực tế. DMZ dùng internal/private switch; LAN dùng internal hoặc host-only khi host làm Admin. Tắt DHCP hypervisor trên LAN/DMZ nếu đang đặt IP tĩnh hoặc dùng DHCP pfSense.

### 6.5. Luồng dịch vụ cần mở

| Đường vào | Đích công khai | NAT target | Mục đích |
|---|---|---|---|
| WAN | 10.10.10.2:80/TCP | 10.10.20.10:8080 | Demo HTTP |
| WAN | 10.10.10.2:443/TCP | 10.10.20.10:8443 | Demo HTTPS |
| LAN | 10.10.30.1:443/TCP | Không NAT | Quản trị pfSense |
| LAN | 10.10.20.10:22/TCP | Không NAT | SSH vào Ubuntu nếu bật |

Không port forward đến app:8000, SSH, database hoặc GUI pfSense. Dịch vụ web và GUI có thể cùng dùng 443 ở các địa chỉ/interface khác nhau; phải xác minh WAN:443 chuyển đến WAF, không lộ GUI.

## 7. Cài pfSense từng bước

### 7.1. Chuẩn bị

1. Tải Netgate Installer từ nguồn chính thức và đối chiếu checksum được công bố cho file đó.
2. Tạo VM x86-64, ổ đĩa riêng, gắn installer và ba NIC vào đúng switch.
3. Ghi MAC từng NIC để ánh xạ WAN/LAN/DMZ; tên NIC có thể là `em0`, `vtnet0`, `hn0`…
4. Đảm bảo WAN có Internet và DNS để installer tải dữ liệu.

Installer hiện hành tải thành phần cài đặt từ Internet; không giả định chỉ có ISO là cài offline được. [Nguồn: Netgate — Netgate Installer](https://docs.netgate.com/pfsense/en/latest/install/netinstaller.html)

### 7.2. Cài vào ổ đĩa VM

1. Boot installer, đọc license rồi chọn Install.
2. Chọn NIC WAN theo MAC và cấu hình kết nối upstream.
3. Chọn CE nếu máy không có quyền sử dụng Plus; chọn bản stable phù hợp được installer cung cấp.
4. Chọn filesystem/partition phù hợp; với VM 2–4 GB RAM có thể dùng ZFS theo mặc định. Chỉ chọn ổ ảo dành riêng cho pfSense.
5. Kiểm tra ổ đích trước bước xác nhận xóa; tải và cài hệ thống.
6. Reboot và tháo installation media.

Trình tự màn hình có thể khác theo installer. Tham khảo [Netgate — Installation Walkthrough](https://docs.netgate.com/pfsense/en/latest/install/install-walkthrough.html) khi thực hiện.

### 7.3. Gán interface và IP

Qua console, dùng chức năng Assign Interfaces và Set interface IP address theo tên hiển thị trên menu:

- WAN: `10.10.10.2/24`, gateway `10.10.10.1`.
- LAN: `10.10.30.1/24`.
- OPT1: `10.10.20.1/24`; trong GUI enable và đổi tên thành DMZ.
- Không gán upstream gateway cho LAN/DMZ.
- Dùng IPv4 cho toàn bộ lab; tắt cấu hình IPv6 trên các interface lab và tránh rule IPv6 rộng không được kiểm thử.

Nếu LAN ban đầu còn mặc định 192.168.1.1, đổi qua console trước rồi đặt Admin vào subnet mới. Không để WAN và LAN cùng subnet.

### 7.4. Setup Wizard

1. Từ Admin vào `https://10.10.30.1` và xác minh đang truy cập đúng VM.
2. Đăng nhập bằng thông tin khởi tạo của bản đã cài; trên cấu hình mặc định thông thường là `admin` / `pfsense`; đổi mật khẩu ngay trong wizard.
3. Đặt hostname `fw-lab`, domain `lab.home.arpa`, DNS upstream phù hợp mạng và timezone Asia/Ho_Chi_Minh nếu có.
4. Kiểm tra WAN/LAN, hoàn thành wizard và Apply.
5. Vì WAN-LAB dùng RFC1918, bỏ **Block private networks** trên WAN trong phạm vi lab này. Đối với bogon filtering, kiểm tra log nếu có drop không mong đợi; không tắt tùy tiện trên mạng thật.
6. Cấu hình DNS Resolver lắng nghe LAN/DMZ nếu dùng DNS tại pfSense; bảo đảm ACL cho phép các subnet đó và không mở resolver cho WAN.
7. Xác minh có default gateway WAN và pfSense phân giải được tên miền.

Tên `lab.home.arpa` phù hợp môi trường nội bộ; thời gian chính xác giúp đối chiếu log. [Nguồn: Netgate — General Configuration](https://docs.netgate.com/pfsense/en/latest/config/general.html)

Chụp Dashboard: version, interfaces, gateway và tài nguyên. Export cấu hình ở Diagnostics > Backup & Restore và giữ console VM sẵn để khôi phục.

## 8. Tạo rule pfSense

### 8.1. Đọc một rule

| Trường | Ý nghĩa | Ví dụ |
|---|---|---|
| Action | Pass/Block/Reject | Pass |
| Interface | Interface nhận kết nối mới | LAN |
| Address family | IPv4 hoặc IPv6 | IPv4 |
| Protocol | TCP, UDP, ICMP… | TCP |
| Source | IP/mạng khởi tạo | ADMIN_HOST |
| Source port | Cổng nguồn; client thường dùng cổng tạm | Any |
| Destination | IP/mạng/dịch vụ đích | WAF_HOST |
| Destination port | Cổng dịch vụ | 22 |
| Log | Ghi nhận khi khớp | Bật cho rule cần chứng minh |
| Description | Lý do tồn tại rule | LAN_ADMIN_TO_WEB_SSH |

Đừng đặt source port = 80 để “cho người dùng truy cập web”; cổng dịch vụ cần đặt ở destination port.

### 8.2. Tạo alias

Vào Firewall > Aliases:

| Alias | Type | Giá trị |
|---|---|---|
| ADMIN_HOST | Host | 10.10.30.10 |
| WAF_HOST | Host | 10.10.20.10 |
| LAB_CLIENT | Host | 10.10.10.50 |
| INTERNAL_NETS | Network | 10.10.30.0/24 và 10.10.20.0/24 |
| WEB_UPDATE_PORTS | Port | 80 và 443 |

Alias giúp sửa IP một lần thay vì sửa từng rule; tên chỉ dùng chữ, số và dấu gạch dưới, tránh tên dành riêng. [Nguồn: Netgate — Alias Configuration](https://docs.netgate.com/pfsense/en/latest/firewall/aliases-config.html)

### 8.3. LAN: quản trị có kiểm soát

Vào Firewall > Rules > LAN, tạo các rule theo thứ tự dưới đây. Ban đầu giữ rule mặc định cho đến khi đã kiểm tra rule quản trị riêng.

| Thứ tự | Action | Source | Destination | Protocol/port | Description |
|---:|---|---|---|---|---|
| 1 | Pass | ADMIN_HOST | LAN address | TCP 443 | LAN_ADMIN_PFSENSE |
| 2 | Pass | LAN net | LAN address | TCP/UDP 53 | LAN_DNS |
| 3 | Pass | ADMIN_HOST | WAF_HOST | TCP 22 | LAN_ADMIN_WEB_SSH |
| 4 | Pass | ADMIN_HOST | WAF_HOST | TCP 8080, 8443 bằng alias port/rule riêng | LAN_ADMIN_WAF |
| 5 | Pass | ADMIN_HOST | Any | TCP 80,443 | LAN_ADMIN_UPDATES |
| 6 | Block + log | LAN net | Any | Any | LAN_DEFAULT_BLOCK |

Sau khi xác nhận Admin vẫn truy cập được GUI qua một kết nối mới, bỏ/disable default LAN allow-all. Nếu muốn chứng minh chỉ ADMIN_HOST quản trị được, cần xử lý **anti-lockout rule** sau khi rule 1 hoạt động: rule tự động này thường cho cả LAN truy cập dịch vụ quản trị. Chỉ tắt anti-lockout khi console khôi phục sẵn sàng. [Nguồn: Netgate — Automatically Added Rules](https://docs.netgate.com/pfsense/en/latest/firewall/rule-methodology.html)

### 8.4. DMZ: hạn chế kết nối chủ động

| Thứ tự | Action | Source | Destination | Protocol/port | Description |
|---:|---|---|---|---|---|
| 1 | Pass | WAF_HOST | DMZ address | TCP/UDP 53 | DMZ_DNS |
| 2 | Pass | WAF_HOST | DMZ address | UDP 123 | DMZ_NTP nếu pfSense cung cấp NTP |
| 3 | Block + log | DMZ net | INTERNAL_NETS | Any | DMZ_BLOCK_INTERNAL |
| 4 | Pass | WAF_HOST | Any | TCP 80,443 | DMZ_TEMP_UPDATES |
| 5 | Block + log | DMZ net | Any | Any | DMZ_DEFAULT_BLOCK |

Rule DNS/NTP tới interface pfSense phải nằm trước rule chặn subnet nội bộ. Chỉ tạo NTP rule nếu dịch vụ được bật/lắng nghe trên DMZ. Rule 4 phục vụ apt/Docker image pull; disable sau khi chuẩn bị demo nếu không cần cập nhật. Outbound NAT automatic phải bao gồm subnet DMZ để host ra Internet qua WAN.

Traffic trả lời kết nối WAN → WAF được state cho qua; rule DMZ default block áp dụng cho kết nối mới do DMZ khởi tạo. Không cần tạo “DMZ allow any” để website trả lời client.

Nguyên tắc chỉ mở lưu lượng cần thiết phù hợp khuyến nghị của [Netgate — Firewall Rule Best Practices](https://docs.netgate.com/pfsense/en/latest/firewall/best-practices.html).

### 8.5. NAT công bố WAF

Vào Firewall > NAT > Port Forward, thêm rule HTTP:

| Trường | Giá trị |
|---|---|
| Interface / family / protocol | WAN / IPv4 / TCP |
| Source | LAB_CLIENT cho demo cô lập |
| Destination | WAN address |
| Destination port | 80 |
| Redirect target IP | WAF_HOST hoặc 10.10.20.10 |
| Redirect target port | 8080 |
| Filter rule association | Add associated filter rule |
| Description | WAN_HTTP_TO_WAF |

Tạo tương tự HTTPS: WAN 443 → WAF_HOST 8443. Save và Apply. Tại Firewall > Rules > WAN, kiểm tra associated pass rules có đúng source, target đã dịch và bật log cho lần demo.

Giữ default deny cho các kết nối WAN khác. Không thêm WAN allow any. Để chứng minh block rõ hơn, có thể thêm WAN block + log từ LAB_CLIENT tới Any phía dưới các pass rule, đặt description `WAN_LAB_BLOCK_OTHER`.

NAT và firewall rule là hai chức năng liên quan nhưng khác nhau; kiểm tra cả hai sau khi tạo. [Nguồn: Netgate — Port Forwarding](https://docs.netgate.com/pfsense/en/latest/nat/port-forwards.html)

## 9. Triển khai website demo và WAF

### 9.1. Chuẩn bị Ubuntu

Đặt IP tĩnh `10.10.20.10/24`, gateway `10.10.20.1`, DNS `10.10.20.1`. Nếu Ubuntu Server dùng Netplan, xác định tên NIC bằng `ip -br link`, sao lưu cấu hình hiện có rồi chỉnh file trong `/etc/netplan/`; ví dụ dưới đây giả định NIC tên `ens18`:

```yaml
network:
  version: 2
  ethernets:
    ens18:
      dhcp4: false
      addresses: [10.10.20.10/24]
      routes:
        - to: default
          via: 10.10.20.1
      nameservers:
        addresses: [10.10.20.1]
```

Đừng tạo thêm file có cấu hình NIC xung đột với file đã có. Dùng `sudo netplan try` từ console VM, xác nhận kết nối rồi áp dụng cấu hình. Tên NIC trên máy bạn có thể khác `ens18`.

Với Ubuntu mới dành riêng cho lab, cài Docker Engine và Compose plugin từ apt repository chính thức:

```bash
sudo apt update
sudo apt install -y ca-certificates curl
sudo install -m 0755 -d /etc/apt/keyrings
sudo curl -fsSL https://download.docker.com/linux/ubuntu/gpg \
  -o /etc/apt/keyrings/docker.asc
sudo chmod a+r /etc/apt/keyrings/docker.asc
. /etc/os-release
sudo tee /etc/apt/sources.list.d/docker.sources > /dev/null <<EOF
Types: deb
URIs: https://download.docker.com/linux/ubuntu
Suites: ${UBUNTU_CODENAME:-$VERSION_CODENAME}
Components: stable
Architectures: $(dpkg --print-architecture)
Signed-By: /etc/apt/keyrings/docker.asc
EOF
sudo apt update
sudo apt install -y docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin
sudo systemctl enable --now docker
```

Nếu đã có Docker/containerd từ nguồn khác, xem mục xử lý package xung đột trước khi cài; không gỡ phần mềm đang dùng trên host thật một cách máy móc. [Nguồn: Docker — Install on Ubuntu](https://docs.docker.com/engine/install/ubuntu/)

Các lệnh `docker` bên dưới giả định tài khoản đã có quyền truy cập daemon. Nếu chưa có quyền, thêm `sudo` trước lệnh; không sửa socket thành quyền ghi cho mọi người. Xác minh:

```bash
docker version
docker compose version
ip route
getent hosts registry-1.docker.io
```

Không dùng lệnh cài Docker cũ không rõ nguồn. Nếu bật UFW/host firewall, chỉ cho phép port cần thiết và kiểm tra tương tác với rule do Docker tạo; không coi UFW một mình là bằng chứng container đã được cô lập.

Tạo thư mục trên Ubuntu:

```bash
mkdir -p ~/pfsense-web-lab/evidence
cd ~/pfsense-web-lab
```

Tạo ba file dưới đây. Đây là website nhỏ có lỗi cố ý, dùng ba sản phẩm giả. Không cần thêm MySQL vì SQLite đủ để minh họa SQLi; ứng dụng không chứa dữ liệu thật.

### 9.2. File `app.py`

```python
import html
import os
import sqlite3
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlsplit

SAFE = os.getenv("APP_SAFE_MODE", "0") == "1"


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        url = urlsplit(self.path)
        q = parse_qs(url.query).get("q", [""])[0]
        status = 200
        if url.path == "/":
            body = (
                "<h1>pfSense + WAF Lab</h1>"
                "<p>Dummy data only. Safe mode: " + str(SAFE) + "</p>"
                '<form action="/search">Product: '
                '<input name="q"><button>Search</button></form>'
                '<form action="/xss">Message: '
                '<input name="q"><button>Show</button></form>'
            )
        elif url.path == "/xss":
            value = html.escape(q) if SAFE else q
            body = "<h1>Message</h1><div>" + value + "</div>"
        elif url.path == "/search":
            db = sqlite3.connect(":memory:")
            try:
                db.execute("CREATE TABLE products (id INTEGER, name TEXT)")
                db.executemany(
                    "INSERT INTO products VALUES (?, ?)",
                    [(1, "Keyboard"), (2, "Monitor"), (3, "Mouse")],
                )
                if SAFE:
                    rows = db.execute(
                        "SELECT id, name FROM products WHERE name LIKE ?",
                        ("%" + q + "%",),
                    ).fetchall()
                else:
                    sql = (
                        "SELECT id, name FROM products WHERE name LIKE '%"
                        + q + "%'"
                    )
                    rows = db.execute(sql).fetchall()
                body = "<h1>Products</h1><p>Rows: " + str(len(rows)) + "</p>"
                body += "<ul>" + "".join(
                    "<li>" + str(i) + ": " + html.escape(name) + "</li>"
                    for i, name in rows
                ) + "</ul>"
            except sqlite3.Error:
                status, body = 400, "<h1>Invalid search</h1>"
            finally:
                db.close()
        else:
            status, body = 404, "<h1>Not found</h1>"
        data = ("<!doctype html><meta charset='utf-8'>" + body).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)


ThreadingHTTPServer(("0.0.0.0", 8000), Handler).serve_forever()
```

Mỗi lần tìm kiếm tạo CSDL trong RAM với cùng ba dòng; không có dữ liệu lưu lâu dài. XSS ở đây là reflected XSS trong ngữ cảnh HTML. Ứng dụng chỉ hỗ trợ GET vì đủ cho demo này; không suy ra đã kiểm tra POST/JSON/upload.

### 9.3. File `Dockerfile`

```dockerfile
FROM python:3.13-slim
WORKDIR /app
COPY app.py /app/app.py
USER 10001:10001
EXPOSE 8000
CMD ["python", "-u", "app.py"]
```

### 9.4. File `compose.yaml`

```yaml
services:
  app:
    build: .
    environment:
      APP_SAFE_MODE: "${APP_SAFE_MODE:-0}"
    networks:
      - backend
    restart: unless-stopped

  waf:
    image: "${CRS_IMAGE:-owasp/modsecurity-crs:nginx}"
    environment:
      BACKEND: "http://app:8000"
      PORT: "8080"
      SSL_PORT: "8443"
      MODSEC_RULE_ENGINE: "${WAF_MODE:-DetectionOnly}"
      BLOCKING_PARANOIA: "1"
      ANOMALY_INBOUND: "5"
      MODSEC_AUDIT_ENGINE: "RelevantOnly"
      MODSEC_AUDIT_LOG: "/dev/stdout"
      MODSEC_AUDIT_LOG_FORMAT: "JSON"
      MODSEC_AUDIT_LOG_TYPE: "Serial"
      MODSEC_AUDIT_LOG_RELEVANT_STATUS: ".*"
      ERRORLOG: "/dev/stderr"
      ACCESSLOG: "/dev/stdout"
    ports:
      - "${WAF_BIND_IP:-10.10.20.10}:${WAF_HTTP_PORT:-8080}:8080"
      - "${WAF_BIND_IP:-10.10.20.10}:${WAF_HTTPS_PORT:-8443}:8443"
    depends_on:
      - app
    networks:
      - edge
      - backend
    restart: unless-stopped

networks:
  edge: {}
  backend:
    internal: true
```

Image CRS cung cấp reverse proxy với ModSecurity và rule set; `BACKEND` chỉ ứng dụng đích. Image có TLS listener và tự tạo chứng chỉ lab nếu không cấp chứng chỉ riêng. App không có `ports`, chỉ WAF được publish trên IP DMZ. [Nguồn: OWASP CRS — Docker image](https://github.com/coreruleset/modsecurity-crs-docker)

Tag `nginx` có thể thay đổi. Khi lab đã chạy ổn, ghi image digest rồi thay `CRS_IMAGE` bằng `owasp/modsecurity-crs@sha256:...` thực tế để tái lập; làm tương tự cho base Python nếu cần tái lập toàn bộ build.

### 9.5. File `.env` cho baseline

```dotenv
WAF_MODE=DetectionOnly
APP_SAFE_MODE=0
WAF_BIND_IP=10.10.20.10
WAF_HTTP_PORT=8080
WAF_HTTPS_PORT=8443
CRS_IMAGE=owasp/modsecurity-crs:nginx
```

Chạy tại thư mục lab trên Ubuntu:

```bash
docker compose config
docker compose pull
docker compose up -d --build
docker compose ps
docker compose logs --tail=80 waf
```

`depends_on` không bảo đảm ứng dụng đã sẵn sàng ở mọi tình huống. Đợi container ổn định và kiểm tra `/` trước khi đo. Nếu WAF chưa resolve được backend hoặc lỗi 502 lúc khởi động, kiểm tra app và restart WAF sau khi app sẵn sàng.

### 9.6. Kiểm tra từ trong ra ngoài

1. Trên Ubuntu: `curl -i http://10.10.20.10:8080/` phải nhận trang lab.
2. Từ Admin: kiểm tra WAF qua DMZ theo LAN rule.
3. Từ client WAN: `curl -i http://10.10.10.2/` phải nhận cùng trang qua NAT.
4. Từ client WAN: `curl -ki https://10.10.10.2/` phải đi qua WAF TLS.
5. Kiểm tra app không publish: `docker compose ps` không có ánh xạ host:8000; `docker compose config` không có `ports` ở service app.

Trình duyệt client chỉ dùng endpoint WAN `10.10.10.2` khi trình diễn. Dùng trực tiếp DMZ để thử toàn bộ sẽ không chứng minh được đường đi qua NAT WAN.

## 10. WAF hoạt động và tạo chính sách thế nào?

### 10.1. Rule engine, CRS và anomaly score

ModSecurity là engine; CRS là tập rule nhận diện hành vi web. Trong anomaly scoring, rule phù hợp cộng điểm cho transaction, sau đó bộ đánh giá so sánh ngưỡng để quyết định chặn. Request và response có đánh giá riêng. Chặn response sau khi backend đã xử lý **không đồng nghĩa ngăn request gây tác động ở backend**. [Nguồn: CRS — Anomaly Scoring](https://coreruleset.org/docs/2-how-crs-works/2-1-anomaly_scoring/)

Lab dùng ngưỡng inbound 5 và PL1 làm điểm xuất phát. Không coi ngưỡng là xác suất độc hại. Paranoia Level cao hơn bổ sung rule và tăng nhu cầu tuning, không phải chỉ cần chọn mức cao nhất là tốt nhất. [Nguồn: CRS — Paranoia Levels](https://coreruleset.org/docs/2-how-crs-works/2-2-paranoia_levels/)

| Chế độ | Ý nghĩa trong lab |
|---|---|
| DetectionOnly | Phân tích và ghi nhận, không thực thi chặn của engine |
| On | Thực thi rule/chặn khi điều kiện phù hợp |
| Off | Tắt engine; chỉ dùng có chủ đích trong bước đối chứng sửa ứng dụng |

### 10.2. Rule mạng khác rule WAF

```text
Rule pfSense: Client X được mở TCP đến WAF:8080.
Rule WAF: Nội dung tham số q có dấu hiệu XSS/SQLi và tổng điểm đạt ngưỡng.
```

Không dùng một regex chứa vài từ như `script`, `select`, `union` để thay cho toàn bộ WAF: vừa dễ bỏ sót vừa dễ chặn nhầm nội dung hợp lệ.

### 10.3. Tuning

Khi request hợp lệ bị chặn: lưu request, tìm rule ID/biến bị match, xác nhận ứng dụng có cần dữ liệu đó không rồi tạo exclusion hẹp theo endpoint/tham số/rule phù hợp. Ghi lý do và kiểm thử lại cả ca hợp lệ lẫn ca tấn công. Tránh tắt cả nhóm SQLi/XSS hoặc sửa trực tiếp file CRS do khó cập nhật. [Nguồn: CRS — False Positives and Tuning](https://coreruleset.org/docs/2-how-crs-works/2-3-false-positives-and-tuning/)

## 11. Kịch bản demo trước/sau

### 11.1. Chuẩn bị bằng chứng

Trên client tạo thư mục `evidence`. Các lệnh curl dưới đây dùng Bash trên Linux. Nếu dùng PowerShell, gọi `curl.exe` và điều chỉnh quoting; đừng dùng alias `curl` cũ một cách máy móc.

```bash
mkdir -p evidence
date -u
```

Trên Ubuntu host, lưu manifest:

```bash
date -u > evidence/manifest.txt
docker version >> evidence/manifest.txt
docker compose version >> evidence/manifest.txt
docker compose images >> evidence/manifest.txt
docker image inspect owasp/modsecurity-crs:nginx --format '{{json .RepoDigests}}' >> evidence/manifest.txt
docker compose config > evidence/effective-compose.yaml
```

Ghi thêm version pfSense, sơ đồ IP, rule export/screenshot, phiên bản CRS/engine từ startup log và thời điểm mỗi giai đoạn. Với mỗi ca phải lưu request, status, response, mode, log liên quan và kết luận.

### 11.2. Giai đoạn A — pfSense đang bảo vệ mạng, WAF DetectionOnly

Giữ `.env`: `WAF_MODE=DetectionOnly`, `APP_SAFE_MODE=0`. Mọi request sau đi qua pfSense và WAF; khác biệt là WAF chưa thực thi chặn. Đây là baseline để cô lập tác dụng của WAF, **không phải đã loại bỏ WAF khỏi đường đi**.

**Ca A1: request hợp lệ.**

```bash
curl -sS -G 'http://10.10.10.2/search' \
  --data-urlencode 'q=Keyboard' \
  -D evidence/A1.headers -o evidence/A1.html
```

Dự kiến: HTTP 200; `Rows: 1`; chỉ Keyboard xuất hiện.

**Ca A2: reflected XSS không lấy dữ liệu.**

```bash
curl -sS -G 'http://10.10.10.2/xss' \
  --data-urlencode 'q=<script>alert("LAB-XSS")</script>' \
  -D evidence/A2.headers -o evidence/A2.html
```

Dự kiến: HTTP 200; response chứa thẻ script chưa encode. curl không chạy JavaScript. Để chứng minh thực thi, mở `/` bằng trình duyệt client, nhập chính chuỗi trên vào form Message và chụp hộp thoại `LAB-XSS`. Chỉ phản chiếu chuỗi trong response chưa đủ chứng minh trình duyệt đã thực thi.

**Ca A3: SQLi chỉ đọc dữ liệu giả.**

```bash
curl -sS -G 'http://10.10.10.2/search' \
  --data-urlencode "q=missing' OR 1=1 -- " \
  -D evidence/A3.headers -o evidence/A3.html
```

Chuỗi `missing` bình thường phải trả 0 dòng. Trong chế độ lỗi cố ý, điều kiện SQL bị thay đổi nên dự kiến trả cả 3 sản phẩm giả. Dùng giá trị tiền tố không tồn tại giúp so sánh rõ hơn tìm kiếm rỗng vốn cũng trả tất cả dòng.

**Ca A4: cổng không được phép.**

```bash
curl --connect-timeout 3 --max-time 5 -v http://10.10.10.2:8000/
```

Dự kiến: không truy cập được. Lưu WAN firewall log/capture chứng minh bị rule/default deny ở pfSense. Kết luận chỉ là cổng 8000 không được công bố; không phải SQLi đã bị chặn.

### 11.3. Giai đoạn B — bật WAF blocking

Trên Ubuntu sửa `.env` thành `WAF_MODE=On`, vẫn giữ `APP_SAFE_MODE=0`. Áp dụng:

```bash
docker compose up -d --force-recreate waf
docker compose logs --tail=80 waf
```

Lặp lại A1–A3 và lưu tên B1/B2/B3. Dự kiến:

- B1: 200, vẫn tìm được Keyboard.
- B2/B3: bị WAF từ chối, thông thường HTTP 403 trong cấu hình này.
- pfSense vẫn cho TCP đi vào WAF đúng chính sách; không cần thêm network block để làm giả hiệu quả WAF.

Đối chiếu log WAF:

```bash
docker compose logs --since=10m --no-color waf > evidence/B-waf.log
docker compose logs --since=10m --no-color app > evidence/B-app.log
```

Tìm transaction/URI, thời gian, matched rule ID/message, tham số, anomaly score và quyết định từ chối. Các họ rule thường dùng cho XSS/SQLi có số bắt đầu 941/942, nhưng phải ghi **ID thực tế**; đừng chỉ thấy rule đánh giá ngưỡng rồi kết luận đã biết nguyên nhân.

Một response 403 có thể do web server hoặc ứng dụng. Chỉ kết luận WAF chặn khi log cho thấy transaction tương ứng bị engine/rule từ chối. So sánh app access log: request bị chặn ở inbound phase không nên xuất hiện như request đã được app xử lý. Trước mỗi lần thử nên ghi timestamp mới để tránh nhầm với log baseline.

### 11.4. Giai đoạn C — HTTPS

Vẫn WAF On, app lỗi cố ý; thử lại qua `https://10.10.10.2`:

```bash
curl -ksS -G 'https://10.10.10.2/search' \
  --data-urlencode "q=missing' OR 1=1 -- " \
  -D evidence/C1.headers -o evidence/C1.html
```

Lặp lại với XSS và request Keyboard. Dự kiến mẫu độc hại bị WAF chặn, request bình thường thành công. Capture WAN chỉ thấy TLS record; WAF vẫn có thể log tham số vì kết thúc TLS tại WAF. Không đưa private key vào báo cáo.

### 11.5. Giai đoạn D — sửa gốc ứng dụng

Trên Ubuntu đổi `.env`: `APP_SAFE_MODE=1`, `WAF_MODE=Off`; đây là đối chứng trong lab cô lập. Áp dụng cả hai service:

```bash
docker compose up -d --force-recreate app waf
```

Lặp lại các ca từ client:

| Ca | Dự kiến khi app đã sửa, WAF Off |
|---|---|
| Keyboard | 200, 1 dòng |
| `missing` | 200, 0 dòng |
| `missing' OR 1=1 -- ` | 200, 0 dòng vì toàn bộ được bind như dữ liệu |
| Script thử XSS | 200, hiển thị dạng text; source có entity HTML; không alert |

HTTP 200 trong ca độc hại không có nghĩa khai thác thành công; phải nhìn tác động. Ngược lại, “không alert” khi request bị 403 chưa chứng minh code đã sửa. Đó là lý do tắt chặn WAF ở giai đoạn đối chứng này.

Kết thúc đặt lại `APP_SAFE_MODE=1`, `WAF_MODE=On` và recreate để trở về mô hình nhiều lớp.

### 11.6. Giai đoạn E — phân vùng và chống đi tắt

1. Client WAN gọi WAN:8000 và WAN:22: phải bị chặn ở pfSense, có log phù hợp.
2. Xác minh chỉ có hai port forward 80/443 tới WAF; không có rule đến ứng dụng/database.
3. App không có host port; thử host:8000 không được. Nếu host trả connection refused, đây là chứng cứ không có listener/publish, không tự động là firewall block.
4. Trên Ubuntu, thử kết nối mới đến Admin `10.10.30.10:443` với timeout ngắn; đối chiếu DMZ_BLOCK_INTERNAL log. Không dùng ping làm bằng chứng duy nhất vì có thể bị host firewall chặn.
5. Kiểm tra client thật sự nằm WAN-LAB và không có NIC phụ/route bỏ qua pfSense.

Nếu cần thử từ WAN tới địa chỉ DMZ trực tiếp, phải có route DMZ qua `10.10.10.2`; khi không có route, thất bại không chứng minh firewall đã block. Luôn phân biệt thiếu route, không có listener và policy deny.

## 12. Ghi nhận và đánh giá kết quả

### 12.1. Bảng kết quả để điền

| ID | Mode WAF / app | Request | Kỳ vọng | Status/tác động thực tế | Rule/log | Đạt? |
|---|---|---|---|---|---|---|
| A1 | DetectionOnly / vulnerable | Keyboard | 200, 1 dòng | … | … | … |
| A2 | DetectionOnly / vulnerable | XSS lab | Có thực thi trên browser | … | … | … |
| A3 | DetectionOnly / vulnerable | SQLi lab | Trả 3 dòng giả | … | … | … |
| A4 | DetectionOnly / vulnerable | WAN:8000 | Firewall deny | … | … | … |
| B1 | On / vulnerable | Keyboard | 200, 1 dòng | … | … | … |
| B2 | On / vulnerable | XSS lab | WAF deny | … | … | … |
| B3 | On / vulnerable | SQLi lab | WAF deny | … | … | … |
| C1 | On / vulnerable | SQLi qua HTTPS | WAF deny | … | … | … |
| D1 | Off / safe | SQLi lab | 200, 0 dòng | … | … | … |
| D2 | Off / safe | XSS lab | Text, không thực thi | … | … | … |
| E1 | On / safe | DMZ → LAN mới | Firewall deny | … | … | … |

### 12.2. Các chỉ số có thể đo

- **Tỷ lệ chặn mẫu thử:** số mẫu tấn công được xác nhận bị chặn / số mẫu tấn công đã thử. Ghi rõ mẫu ít và đơn giản.
- **False positive quan sát được:** request hợp lệ bị chặn / request hợp lệ đã thử.
- **Độ trễ:** so sánh cùng endpoint, cùng dữ liệu, cùng môi trường giữa DetectionOnly và On; thêm baseline proxy không engine nếu cần tách chi phí inspection.
- **Tài nguyên:** CPU/RAM của pfSense và Docker host tại thời điểm đo.

Không gọi “độ chính xác 100%” chỉ từ hai payload. Có thể dùng 10–20 request lành tính: từ khóa sản phẩm, tiếng Việt, chuỗi có dấu nháy đơn, HTML được ứng dụng cho phép dưới dạng text. Nếu WAF chặn nhầm, ghi nhận và giải thích thay vì bỏ mẫu khỏi bảng.

### 12.3. Bộ ảnh nên chụp

1. Topology có IP và vị trí TLS termination.
2. Console/Dashboard pfSense và version.
3. Interface assignment và IP.
4. Aliases, LAN/DMZ/WAN rules.
5. Hai NAT port forward và associated filter rules.
6. Trang web bình thường từ client WAN.
7. Baseline XSS thực thi và SQLi trả dữ liệu giả.
8. WAF On: response từ chối và audit log đúng transaction.
9. HTTPS vẫn được kiểm tra tại WAF.
10. State table, WAN block log và DMZ isolation log.
11. App safe mode với WAF Off không tái hiện hai lỗi.

Che thông tin nhạy cảm nếu ảnh chứa secret; không để ảnh chỉ có thông báo lỗi mà thiếu URL, mode và log giải thích nguyên nhân.

## 13. Giám sát và xử lý lỗi

### 13.1. Công cụ pfSense

| Công cụ | Dùng để trả lời câu hỏi |
|---|---|
| Status > Interfaces | Interface có đúng IP và link up không? |
| Status > Gateways | Upstream gateway có hoạt động không? |
| Status > System Logs > Firewall | Rule nào đã pass/block lưu lượng? |
| Diagnostics > States | Có state cũ đang cho kết nối đi qua không? |
| Diagnostics > Packet Capture | Gói đến WAN chưa, có ra DMZ không? |
| Diagnostics > Ping/DNS Lookup | Firewall có route/DNS phù hợp không? |
| Diagnostics > Backup & Restore | Có bản cấu hình khôi phục không? |

Firewall log chỉ ghi những gì rule/log settings cho phép; không mặc định mọi pass packet đều có log. Lưu log ra ngoài nếu cần giữ lâu hơn vòng quay log của thiết bị. [Nguồn: Netgate — Viewing the Firewall Log](https://docs.netgate.com/pfsense/en/latest/monitoring/logs/firewall.html)

### 13.2. Bảng xử lý nhanh

| Hiện tượng | Khả năng | Kiểm tra/sửa |
|---|---|---|
| Installer không tải được | WAN/DNS/route/thời gian | Kiểm tra kết nối upstream trước |
| Không vào GUI | Sai NIC/IP, khác subnet | Console, MAC, IP Admin, rule LAN |
| WAN lab bị drop dù đã allow | Block private networks | Chỉnh đúng cho WAN RFC1918 của lab |
| Ubuntu không pull được image | DNS, outbound NAT, egress deny | DMZ DNS, default route, rule updates |
| `cannot assign requested address` | IP bind chưa có trên host | Kiểm tra IP 10.10.20.10 và `.env` |
| WAF restart liên tục | Config/env/certificate/permission | Đọc startup log, compose config |
| HTTP 502 | Backend chưa chạy/resolve sai | App logs, network, `BACKEND` |
| HTTP được, HTTPS không được | Thiếu 443 NAT/8443 publish/listener | Kiểm tra cả pfSense và Docker |
| NAT đúng nhưng không tới web | WAF không listen, return route sai | Curl local, capture WAN và DMZ |
| XSS/SQLi vẫn 200 ở On | Mode chưa áp dụng, rule không match | Recreate, inspect config/log thực tế |
| 403 nhưng không có WAF event | Nguồn lỗi khác | Kiểm tra app/nginx/access log |
| Đổi rule block nhưng vẫn kết nối | State cũ | Xóa state liên quan, kết nối mới |
| Hostname/URL redirect sai port | Reverse proxy/public port khác | Kiểm tra Host, Location, proxy settings |
| Log source khác IP client | Proxy/NAT/capture point | Theo dõi từng chặng; tin header có kiểm soát |
| Admin ngoài alias vẫn vào GUI | Anti-lockout/default allow còn hiệu lực | Kiểm tra rule tự động và rule rộng |

### 13.3. Quy trình debug theo đường đi

```text
Client có gửi SYN không?
 → WAN pfSense có nhận không?
 → NAT + rule có pass không?
 → DMZ có thấy gói đã đổi đích không?
 → WAF có listener/access log không?
 → ModSecurity có từ chối không?
 → Backend có nhận request không?
 → Response có quay đúng state/route không?
```

Không chỉnh nhiều lớp cùng lúc. Mỗi lần thay đổi một yếu tố, ghi lại trạng thái và thử lại đúng ca cũ.

## 14. Phương án bổ sung: IDS/IPS ngay trên pfSense

### 14.1. Khi nào dùng?

Nếu yêu cầu chấm điểm đòi pfSense tự phát hiện/chặn mẫu web bằng package, triển khai Snort hoặc Suricata và ghi rõ engine/version/mode. Nên chọn một engine cho bài cơ bản để dễ kiểm soát tài nguyên và nguồn event.

Quy trình Snort tham khảo:

1. System > Package Manager: cài Snort nếu repository của bản pfSense hỗ trợ.
2. Services > Snort: chọn rule feed phù hợp quyền sử dụng, tải và cập nhật rules.
3. Gán instance vào interface quan sát lưu lượng web; cấu hình HOME_NET, HTTP_PORTS và server IP theo địa chỉ **tại điểm quan sát**.
4. Bật nhóm signature liên quan web/SQLi/XSS có trong feed; xác nhận rules đã load, không chỉ đã download.
5. Chạy alert-only trước để xem request hợp lệ và payload lab có tạo event không.

Snort hỗ trợ rule có sẵn và rule tùy chỉnh; nguồn rule, độ mới và cách cấp quyền có khác nhau. [Nguồn: Netgate — Configuring Snort](https://docs.netgate.com/pfsense/en/latest/packages/snort/setup.html)

### 14.2. Alert, chặn host và inline không giống nhau

Với cơ chế Block Offenders của package truyền thống, engine có thể phát hiện rồi thêm IP vào bảng chặn; bật Kill States khi phù hợp để kết thúc state của host đã bị chặn. Kiểm tra lựa chọn source/destination: trong lab này thường muốn chặn **client tấn công**, tránh tự chặn web server hoặc mạng quản trị. Sau demo cần xóa blocked host liên quan để không làm sai các ca tiếp theo. [Nguồn: Netgate — Snort Interface Settings](https://docs.netgate.com/pfsense/en/latest/packages/snort/interface-settings.html)

**Chặn IP sau alert có thể xảy ra khi request đầu tiên đã tới website.** Không chứng minh “request đầu tiên đã bị ngăn” chỉ bằng việc refresh lần sau bị timeout. Nếu dùng inline IPS, phải xác nhận mode được engine/package/NIC thực tế hỗ trợ, rule có hành động drop và capture/log cho thấy request không tới backend.

### 14.3. Giới hạn HTTPS và cách kết luận

- Quan sát WAN hoặc DMZ trước WAF trong sơ đồ này vẫn thấy TLS cho lưu lượng HTTPS; IDS không tự đọc được HTTP bên trong.
- WAF → app đang nằm trong Docker network nên pfSense không quan sát được chặng plaintext này.
- Muốn IDS trên pfSense thấy HTTP phía sau TLS terminator cần thiết kế mạng khác để chặng đó thật sự đi qua pfSense; việc thêm route không tự tạo ra khả năng quan sát.
- Demo HTTP với Snort không chứng minh chặn được SQLi/XSS qua HTTPS.

Vì vậy mô hình pfSense + WAF là hướng chính rõ ràng cho website HTTPS; IDS/IPS là phần mở rộng cho năng lực phát hiện/chặn trên firewall và các loại lưu lượng khác.

## 15. Vận hành sau demo và triển khai thực tế

Checklist cho phiên bản hoàn chỉnh:

- Chỉ GUI/SSH quản trị từ mạng hoặc máy được phép; không công bố GUI WAN.
- Giữ rule tối thiểu, mô tả rõ, rà soát IPv4 và IPv6.
- Backend không có đường public bỏ qua WAF; kiểm tra cả Docker publish, host firewall và đường mạng phụ.
- Sửa code, dùng quyền CSDL tối thiểu; bí mật không đặt trong ảnh chụp hay Git.
- TLS dùng chứng chỉ hợp lệ, bảo vệ private key; xác minh backend TLS khi mã hóa lại.
- Cập nhật pfSense/package/WAF/CRS/ứng dụng có kiểm thử và khả năng rollback.
- Đồng bộ thời gian, giữ log cần thiết, giới hạn truy cập vì audit log có thể chứa đầu vào nhạy cảm.
- Theo dõi false positive, CPU/RAM/disk/log rotation và tải hợp lệ.
- Backup cấu hình pfSense; ghi image digest và cách phục hồi WAF/app.

Sau lab, giữ `WAF_MODE=On`, `APP_SAFE_MODE=1` nếu tiếp tục sử dụng; hoặc dừng các container:

```bash
docker compose down
```

Giữ lại evidence và file cấu hình cần nộp. Tắt VM hoặc gỡ port forward lab khi không còn sử dụng.

## 16. Dàn ý báo cáo

1. **Mở đầu:** bài toán, mục tiêu, phạm vi, tiêu chí đánh giá.
2. **Cơ sở lý thuyết:** firewall, stateful filtering, NAT, DMZ, XSS/SQLi, WAF, HTTPS.
3. **pfSense:** kiến trúc, vận hành, cấu trúc rule và cài đặt.
4. **Thiết kế:** topology, IP plan, vai trò từng lớp và luồng dịch vụ.
5. **Triển khai:** VM, pfSense rules/NAT, WAF và website demo.
6. **Thực nghiệm:** từng giai đoạn A–E, bảng kết quả và log.
7. **Đánh giá:** mẫu thử được chặn, traffic hợp lệ, giới hạn, false positive và chi phí vận hành.
8. **Kết luận:** kết quả đúng theo số liệu; hướng cải tiến.
9. **Phụ lục:** cấu hình, code lab, manifest phiên bản và nguồn tham khảo.

Một đoạn kết luận mẫu cần thay theo kết quả thực tế:

> Thực nghiệm cho thấy pfSense kiểm soát được các đường truy cập được cấu hình và cô lập vùng dịch vụ. WAF ModSecurity/OWASP CRS từ chối các mẫu XSS, SQLi trong bộ kiểm thử, đồng thời cho phép các request hợp lệ đã thử. Với HTTPS, nội dung được kiểm tra sau khi TLS kết thúc tại WAF. Kết quả chỉ áp dụng cho phiên bản, cấu hình và tập mẫu đã ghi nhận; việc sửa mã nguồn vẫn là biện pháp xử lý nguyên nhân gốc.

## 17. Kịch bản thuyết trình khoảng 10–15 phút

| Thời lượng | Nội dung |
|---|---|
| 1 phút | Giới thiệu bài toán và phân biệt firewall/WAF |
| 2 phút | Topology, IP, pfSense architecture/state/NAT |
| 2 phút | GUI: interface, alias, WAN/LAN/DMZ rule và port forward |
| 2 phút | Baseline request hợp lệ, XSS và SQLi |
| 2 phút | Bật WAF, lặp lại và đối chiếu log |
| 1 phút | HTTPS termination và kiểm tra lại |
| 1 phút | Chặn cổng khác và phân vùng DMZ |
| 1 phút | App safe mode, hạn chế và kết luận |

Chuẩn bị sẵn ảnh/video và log dự phòng. Không pull image hay nâng cấp package ngay trước buổi bảo vệ. Nếu demo trực tiếp thất bại, dùng evidence thật đã thu; không gọi output dự kiến là kết quả thực nghiệm.

## 18. Câu hỏi bảo vệ thường gặp

**1. Vì sao pfSense mở cổng web mà SQLi vẫn đi qua?** Vì IP/port/state hợp lệ không bảo đảm dữ liệu HTTP an toàn. Lớp WAF và ứng dụng xử lý phần nội dung.

**2. Rule nên tạo ở WAN hay DMZ?** Theo interface gói khởi tạo đi vào pfSense. Client ngoài gọi web: WAN. Host DMZ chủ động gọi LAN: DMZ.

**3. Có cần rule cho chiều trả lời không?** Thông thường không, vì state của kết nối đã cho phép lưu lượng trả lời phù hợp.

**4. NAT khác firewall rule thế nào?** NAT dịch địa chỉ/cổng; firewall rule quyết định cho phép/từ chối. Port forward thường có associated filter rule nhưng vẫn cần kiểm tra cả hai.

**5. Tại sao WAN associated rule có đích 8080 thay vì 80?** Vì trong đường port forward thông thường, destination NAT đổi 80 thành 8080 trước khi xét filter tương ứng.

**6. Tại sao không có alert XSS khi dùng curl?** curl chỉ lấy response, không thực thi JavaScript như trình duyệt.

**7. Có 403 là chứng minh WAF hoạt động chưa?** Chưa; phải có event WAF đúng transaction, rule và lý do từ chối.

**8. Tại sao WAF vẫn kiểm tra được HTTPS?** WAF là TLS endpoint trong mô hình, nên có nội dung HTTP sau giải mã. pfSense ở chặng trước chỉ thấy lưu lượng mã hóa.

**9. pfBlockerNG có thay WAF không?** Lọc IP/domain không thay thế phân tích nội dung HTTP để xử lý SQLi/XSS.

**10. Có WAF rồi còn sửa code không?** Có. Binding SQL và output encoding đúng ngữ cảnh loại bỏ cách tạo lỗ hổng; WAF bổ sung một lớp giảm thiểu.

**11. Sao đổi rule block mà kết nối cũ vẫn chạy?** State hiện có có thể vẫn còn hiệu lực; tạo kết nối mới/xóa state liên quan để kiểm tra.

**12. WAF có chặn hết DOM XSS không?** Không. Một số nguồn dữ liệu phía client không đi qua HTTP request tới WAF.

**13. Sao không chọn PL4?** Mức cao hơn thường cần tuning nhiều hơn và dễ ảnh hưởng traffic hợp lệ; phải chọn theo ứng dụng và kết quả đo.

**14. Snort đã block IP thì request đầu tiên đã an toàn?** Không chắc. Cơ chế phát hiện rồi block host có thể phản ứng sau khi request đã đi qua; phải kiểm chứng mode và thời điểm.

**15. Lab này đã chứng minh được gì?** Khả năng lọc/phân vùng của pfSense và hiệu quả WAF trên các mẫu, endpoint, phiên bản đã thử. Chưa bao phủ mọi kỹ thuật, tải thực tế hoặc mọi loại XSS/SQLi.

## 19. Lộ trình học và hoàn thành

| Buổi | Việc chính | Kết quả |
|---|---|---|
| 1 | Học firewall, TCP/IP, subnet, NAT, state và HTTP/TLS | Giải thích được đường đi một request |
| 2 | Dựng mạng ảo và cài pfSense | Truy cập GUI, IP/gateway đúng |
| 3 | Tạo alias, rule, NAT và kiểm tra phân vùng | Có bằng chứng pass/block |
| 4 | Dựng app + WAF, baseline | Tái hiện XSS/SQLi trên dữ liệu giả |
| 5 | Bật chặn, HTTPS, app safe mode, thu log | Hoàn thành bảng A–E |
| 6 | Viết báo cáo, slides, tập bảo vệ | Evidence đủ và lời giải thích nhất quán |

## 20. Nguồn chính thức để đọc thêm

Các đoạn có nguồn đã được gắn liên kết ngay tại nội dung. Danh sách tra cứu:

- [Netgate — pfSense Documentation](https://docs.netgate.com/pfsense/en/latest/)
- [Netgate — Firewall Fundamentals](https://docs.netgate.com/pfsense/en/latest/firewall/fundamentals.html)
- [Netgate — Rule Methodology](https://docs.netgate.com/pfsense/en/latest/firewall/rule-methodology.html)
- [Netgate — NAT Processing Order](https://docs.netgate.com/pfsense/en/latest/nat/process-order.html)
- [Netgate — Port Forwarding](https://docs.netgate.com/pfsense/en/latest/nat/port-forwards.html)
- [Netgate — Minimum Requirements](https://docs.netgate.com/pfsense/en/latest/hardware/minimum-requirements.html)
- [Netgate — Installation Walkthrough](https://docs.netgate.com/pfsense/en/latest/install/install-walkthrough.html)
- [Netgate — Snort Setup](https://docs.netgate.com/pfsense/en/latest/packages/snort/setup.html)
- [OWASP CRS — Official Docker Images](https://github.com/coreruleset/modsecurity-crs-docker)
- [OWASP CRS — Documentation](https://coreruleset.org/docs/)
- [OWASP — SQL Injection Prevention](https://cheatsheetseries.owasp.org/cheatsheets/SQL_Injection_Prevention_Cheat_Sheet.html)
- [OWASP — XSS Prevention](https://cheatsheetseries.owasp.org/cheatsheets/Cross_Site_Scripting_Prevention_Cheat_Sheet.html)
- [Docker — Install Docker Engine on Ubuntu](https://docs.docker.com/engine/install/ubuntu/)

## 21. Ghi nhận chạy thử bộ app/WAF của tài liệu

Ngày 20/12/2026, các block `app.py`, `Dockerfile` và `compose.yaml` đã được trích từ tài liệu và chạy bằng Docker Linux. Chỉ đổi IP bind sang `127.0.0.1`, HTTP host port thành `18080`, HTTPS host port thành `18443` để kiểm tra riêng trên máy soạn tài liệu.

| Trạng thái | Kiểm thử | Kết quả quan sát |
|---|---|---|
| DetectionOnly, app lỗi cố ý | Keyboard | HTTP 200, 1 dòng |
| DetectionOnly, app lỗi cố ý | SQLi lab | HTTP 200, 3 dòng dữ liệu giả |
| DetectionOnly, app lỗi cố ý | Script `alert(123)` | HTTP 200, response có script chưa encode |
| On, app lỗi cố ý | Keyboard | HTTP 200, 1 dòng |
| On, app lỗi cố ý | SQLi lab qua HTTP | HTTP 403; rule 942100 và 949110; transaction interrupted |
| On, app lỗi cố ý | XSS `LAB-XSS` qua HTTP | HTTP 403; gồm rule 941100, 941110 và 949110; transaction interrupted |
| On, app lỗi cố ý | SQLi lab qua HTTPS | HTTP 403; rule 942100 và 949110 |
| Off, app safe mode | SQLi lab | HTTP 200, 0 dòng |
| Off, app safe mode | XSS `LAB-XSS` | HTTP 200; thẻ và dấu nháy được HTML-encode |
| Off, app safe mode | Keyboard qua HTTPS | HTTP 200, 1 dòng |

Phiên bản quan sát từ log: **ModSecurity 3.0.18**, connector **ModSecurity-nginx 1.0.5**, **OWASP CRS 4.31.0**. Digest image WAF tại lần chạy:

```text
owasp/modsecurity-crs@sha256:254e73f5add9a16a8a18b170da893bf7604619a0ef1bf4156f9c0a20c42cbcfd
```

Log còn ghi rule 920350 do Host header là IP số. Trong ca hợp lệ trên, event này không đủ làm request bị chặn; khi phân tích phải phân biệt event phụ với rule XSS/SQLi và đánh giá ngưỡng.

**Giới hạn xác minh:** lần chạy này xác nhận app, proxy, chế độ chặn, HTTPS và audit log của bộ container. Chưa dựng VM pfSense, chưa kiểm chứng NAT/rule/DMZ bằng lưu lượng thật qua pfSense, và chưa quan sát hộp thoại JavaScript bằng trình duyệt. Phải thực hiện các phần đó trong topology của bạn trước khi đưa vào báo cáo như kết quả thực nghiệm. Container kiểm tra đã được dừng và gỡ sau khi xác minh.

## 22. Thực hiện trên macOS dùng Apple Silicon

### 22.1. Có khả thi không?

**Có hướng triển khai, nhưng pfSense là phần khó nhất.** Bản pfSense CE dùng cho máy thông thường yêu cầu amd64/x86-64; bản ARM của Netgate dành cho phần cứng Netgate được hỗ trợ, không phải image ARM chung để cài vào Mac. [Nguồn: Netgate — Hardware](https://docs.netgate.com/pfsense/en/latest/hardware/)

UTM/QEMU có thể giả lập kiến trúc x86-64 trên Apple Silicon. Đây là emulation, không có tăng tốc virtualization cho guest khác kiến trúc; dự kiến chậm hơn máy Intel/AMD, cần thử boot/cài đặt và kết nối mạng trước khi chốt dùng trong buổi demo. [Nguồn: UTM — System](https://docs.getutm.app/settings-qemu/system/)

VMware Fusion trên Apple Silicon chỉ chạy guest ARM, nên không dùng Fusion để boot trực tiếp pfSense amd64. [Nguồn: Broadcom — Fusion guest architecture](https://knowledge.broadcom.com/external/article/315609/features-of-windows-11-vm-on-vmware-fusi.html)

### 22.2. Bộ phần mềm và image cần chuẩn bị

| Nơi cài | Thành phần | Mục đích |
|---|---|---|
| macOS | UTM | Chạy VM giả lập x86-64 và VM Linux ARM |
| VM pfSense | Netgate Installer AMD64 ISO, pfSense CE | Firewall; chọn Emulate/x86_64 trong UTM |
| VM web | Ubuntu Server ARM64 | Chạy Docker Engine + Compose plugin và app/WAF |
| VM client | Ubuntu ARM64 có browser hoặc Linux ARM tương đương | Tạo request từ phía WAN lab |
| macOS | Browser, Terminal, editor tùy chọn | Quản trị và soạn cấu hình |

Không cần cài pfSense lên macOS hay thay hệ điều hành Mac. Không bắt buộc Kali, Burp Suite, MySQL riêng hoặc Docker Desktop trên Mac cho mô hình này. Docker Engine được cài **trong Ubuntu VM**.

Nếu chỉ thử riêng app/WAF trên Mac, có thể dùng Docker Desktop bản Apple Silicon; nhưng đó chưa chứng minh traffic đi qua pfSense. [Nguồn: Docker — Install on Mac](https://docs.docker.com/desktop/setup/install/mac-install/)

### 22.3. Mô hình gợi ý và điểm cần chỉnh

```text
Mac / UTM
├── pfSense amd64 — giả lập x86-64, 3 NIC
├── Ubuntu ARM64 — Docker Engine → WAF + app, NIC DMZ
└── Client Linux ARM64 — browser/curl, NIC WAN-LAB
Mac làm Admin nếu kết nối được mạng quản trị đã cấu hình.
```

Trong UTM cần tạo các mạng dùng chung phù hợp giữa VM và tách WAN-LAB/LAN/DMZ. Không bê nguyên tên switch/cách tạo NAT Network của VirtualBox sang UTM. Đặc biệt, chế độ Emulated VLAN mặc định tạo mạng riêng cho từng VM; cùng chọn chế độ đó không bảo đảm hai VM liên lạc được. Xem Host Network để chia sẻ mạng được đặt tên và đặt IP thủ công khi không có DHCP. [Nguồn: UTM — Network](https://docs.getutm.app/settings-qemu/devices/network/network/)

Kiểm tra từng chặng: client → pfSense WAN; pfSense DMZ → WAF; Mac Admin → GUI. Điều chỉnh IP plan theo gateway/subnet thực tế của UTM. VM web chỉ có NIC DMZ để tránh đường đi tắt.

Nên bắt đầu pfSense với 1 vCPU giả lập, 2 GB RAM, disk 20 GB; Ubuntu web 2 vCPU ARM, 2–4 GB RAM; client 2 GB hoặc hơn tùy desktop. Đây là cấu hình khởi đầu để thử, không phải cam kết hiệu năng. Host RAM 16 GB trở lên và khoảng 60–80 GB dung lượng trống sẽ thuận tiện hơn; 8 GB cần tinh giản và có thể dùng máy khác cho một số vai trò.

Image container phải hỗ trợ kiến trúc guest Ubuntu ARM64. Xác minh manifest của tag đã chọn trước khi dựng bằng `docker buildx imagetools inspect owasp/modsecurity-crs:nginx`; nếu tag thiếu ARM64, chọn tag phù hợp hoặc dùng guest x86-64. Không mặc định digest đã kiểm thử ở phần 21 chứng minh chạy được trên ARM64.

### 22.4. Phương án ít phụ thuộc giả lập

Nếu có PC/laptop Intel hoặc AMD, chạy toàn bộ lab trên máy đó và dùng Mac để quản trị, trình chiếu và lấy evidence. Đây là hướng nên chọn khi ưu tiên hiệu năng và giảm thời gian xử lý khác biệt kiến trúc. Không bắt buộc mua máy hay firewall vật lý; có thể dùng máy sẵn có của nhóm/phòng lab.

Chưa có kiểm thử boot pfSense trong UTM trên Apple Silicon trong lần soạn tài liệu này. Vì vậy hãy hoàn thành cột mốc “pfSense boot được + ba interface hoạt động” trước khi dành thời gian dựng toàn bộ bài trên Mac.

## 23. Checklist setup trên PC Windows hiện tại

### 23.1. Hiện trạng đã kiểm tra ngày 20/12/2026

- Windows 11 Pro 64-bit; Intel Core i7-12700K; RAM khả dụng theo phần cứng báo khoảng 31,7 GB.
- Có VMware Workstation 17.6.4 và Docker daemon Linux đang hoạt động.
- WSL có distribution Kali Linux và Docker Desktop; chưa kiểm tra bên trong Kali có những công cụ gì.
- Ổ F còn khoảng 249 GB; ổ C còn khoảng 3,9 GB tại thời điểm kiểm tra.
- VMware VMnet8 hiện dùng 192.168.190.0/24; host adapter 192.168.190.1, NAT gateway trong cấu hình là 192.168.190.2.
- VMnet1 hiện dùng 192.168.139.0/24.

Không cần cài thêm VirtualBox. Có thể dùng VMware hiện có cho lab; pfSense hỗ trợ môi trường VMware/Workstation phục vụ kiểm thử. [Nguồn: Netgate — Virtualization](https://docs.netgate.com/pfsense/en/latest/virtualization/)

### 23.2. Những gì cần tải/cài thêm

| Thành phần | Tải/cài ở đâu | Ghi chú |
|---|---|---|
| Netgate Installer AMD64 ISO | Tải về ổ F, gắn vào VM pfSense | Chọn CE khi cài; cần Internet |
| Ubuntu Server LTS amd64 ISO | Tải về ổ F, cài VM web | Có thể chọn 24.04 LTS từ previous releases |
| Ubuntu Desktop LTS amd64 ISO | Tải về ổ F, cài VM client | Hoặc dùng Kali VM sẵn có sau khi kiểm tra NIC |
| Docker Engine + Compose plugin | Cài bên trong Ubuntu Server | Docker Desktop trên Windows không thay thế bước này trong topology đề xuất |
| App + WAF | Dựng bằng file ở phần 9 trong Ubuntu Server | Không cần cài MySQL riêng |

Nguồn tải: [Netgate Installer](https://shop.netgate.com/products/netgate-installer), [Ubuntu Server](https://ubuntu.com/download/server), [Ubuntu Desktop](https://ubuntu.com/download/desktop).

VS Code/editor và Wireshark là tùy chọn. Packet Capture của pfSense và curl/browser đủ cho các kiểm thử chính. Không cần nâng cấp VMware hoặc thay đổi Hyper-V/WSL chỉ để chuẩn bị; chỉ xử lý tương thích nếu có lỗi khởi động VM thực tế.

### 23.3. Tổ chức thư mục và dung lượng

Đề xuất lưu tại `F:\Cyber Security\WebSec\lab\` với các thư mục `iso`, `vms`, `configs`, `evidence`. Chỉ tải ISO, tạo virtual disk và lưu snapshot vào ổ F. Nên giải phóng thêm dung lượng C trước khi chạy nhiều VM; mục tiêu thực dụng là còn khoảng 20–30 GB trở lên cho Windows, file tạm và ứng dụng. Không tự xóa hoặc di chuyển dữ liệu Docker/WSL để dọn dung lượng khi chưa xác định thứ gì đang dùng.

### 23.4. Ba VM đề xuất

| VM | CPU | RAM | Virtual disk | NIC |
|---|---:|---:|---:|---|
| pfSense | 2 vCPU | 2 GB; tăng 4 GB nếu thêm IDS/IPS | 20 GB | WAN + LAN + DMZ |
| Ubuntu web | 2 vCPU | 4 GB | 30 GB | Chỉ DMZ |
| Client Ubuntu Desktop/Kali | 2 vCPU | 4 GB | 25–30 GB | Chỉ WAN-LAB |

Windows host làm Admin. Tổng RAM VM khoảng 10 GB chưa gồm overhead, phù hợp tài nguyên đã kiểm tra. Cấu hình này là đề xuất cho lab, không phải chứng nhận benchmark.

### 23.5. Mạng VMware phù hợp cấu hình đang có

Mở Edit > Virtual Network Editor, dùng quyền quản trị khi cần. Kiểm tra mạng có sẵn trước; không ghi đè mạng của VM đang dùng.

| Mạng | Thiết lập đề xuất | Máy kết nối |
|---|---|---|
| WAN-LAB | Giữ VMnet8 NAT hiện có, 192.168.190.0/24 | pfSense WAN và client |
| LAN quản trị | VMnet2 nếu còn trống, host-only 10.10.30.0/24 | pfSense LAN + Windows host adapter |
| DMZ | VMnet3 nếu còn trống, host-only/custom 10.10.20.0/24 | pfSense DMZ + Ubuntu web |

LAN: bật host adapter, đặt Windows adapter của mạng này là 10.10.30.10/24, **không đặt default gateway** để giữ đường Internet hiện có của Windows. Tắt VMware DHCP cho LAN nếu dùng IP tĩnh. DMZ: tắt VMware DHCP và bỏ host adapter của riêng mạng DMZ nếu không cần host truy cập trực tiếp.

pfSense WAN ban đầu dùng DHCP từ VMnet8; ghi IP được cấp trên console/Dashboard. LAN đặt 10.10.30.1/24; DMZ đặt 10.10.20.1/24. Ubuntu web đặt 10.10.20.10/24, gateway và DNS 10.10.20.1. Client nhận IP từ VMnet8, chỉ có một NIC.

**Khác với topology mẫu ở phần 6:** WAN trên PC này là 192.168.190.0/24, không phải 10.10.10.0/24. Trong các lệnh demo thay `10.10.10.2` bằng IP WAN thật của pfSense; alias LAB_CLIENT cũng phải dùng IP thật của client. Giữ nguyên IP LAN/DMZ nếu chúng không xung đột mạng khác. NAT destination nên chọn WAN address, không ghi cứng IP.

### 23.6. Thứ tự làm

1. Dọn dung lượng C và chuẩn bị nơi lưu VM trên F.
2. Tải ISO, tạo LAN/DMZ và kiểm tra VMnet8.
3. Cài pfSense; truy cập GUI từ Windows qua LAN.
4. Cấu hình interface, DNS, rule DMZ cập nhật và outbound NAT.
5. Cài Ubuntu web, kiểm tra Internet/DNS rồi cài Docker Engine/Compose.
6. Dựng app/WAF; kiểm tra tại Ubuntu trước.
7. Tạo NAT WAN 80/443 tới WAF và associated rules.
8. Dựng client có browser ở WAN-LAB; kiểm tra đường qua WAN.
9. Chạy baseline, WAF On, HTTPS và app safe mode như phần 11.
10. Thu evidence, backup pfSense, lưu manifest và snapshot các VM sau khi cấu hình ổn định.

Đây là kế hoạch cấu hình dựa trên kiểm tra đọc trạng thái PC. Chưa tải ISO, cài thêm hệ điều hành, tạo VM hoặc thay đổi mạng Windows/VMware trong bước kiểm tra này.

## 24. Triển khai thực tế ngày 21/12/2026

Lab đã được triển khai, kiểm thử và đóng gói bằng chứng trên ổ **F** (`F:\Cyber Security\WebSec\lab`). Xem hướng dẫn vận hành tại [lab/README.md](lab/README.md), trạng thái chi tiết tại [TRANG_THAI_TRIEN_KHAI_PFSENSE.md](TRANG_THAI_TRIEN_KHAI_PFSENSE.md) và báo cáo kết quả tại [BAO_CAO_THUC_NGHIEM_PFSENSE_WAF.md](BAO_CAO_THUC_NGHIEM_PFSENSE_WAF.md).

Các hạng mục chính đã hoàn thành và có bằng chứng thực nghiệm:

- **Hạ tầng VM:** pfSense CE **2.9.2-RELEASE** (3 NIC, ZFS/GPT, BIOS), Ubuntu Server 24.04.5 LTS trong DMZ (Docker 29.10.2, Compose v5.8.1, WAF ModSecurity v3 + OWASP CRS 4.31.0 ghim SHA-256 digest + app demo SQLite), và Ubuntu Server client CLI trên WAN lab.
- **Mạng thực tế:** Giữ nguyên **VMnet8 WAN `192.168.190.0/24`** (pfSense `192.168.190.138`, client `192.168.190.137`), **VMnet1 LAN quản trị `192.168.139.0/24`** (pfSense `192.168.139.10`, Windows `192.168.139.1`, DHCP pfSense OFF) và **LAN segment riêng cho DMZ `10.10.20.0/24`** (pfSense `10.10.20.1`, web `10.10.20.10`). Quyết định này thay cho kế hoạch tạo VMnet2/VMnet3 ở phần 23 để không chỉnh mạng đang có.
- **Firewall & NAT:** 12 rule cấu hình (`DMZ_TEMP_UPDATES` đang tắt), 2 port forward `80 → 8080` và `443 → 8443` tới WAF `10.10.20.10`; đã gỡ port bootstrap `2222` khỏi alias `PF_ADMIN_PORTS` (`22 443`) và xuất backup XML cục bộ (`lab/configs/pfsense-config-backup.xml`, SHA-256 ghi trong `lab/evidence/final-config-manifest.json`). Lưu ý nhỏ đã phát hiện qua ảnh GUI: cờ `system/disableantilockout` trong script PHP không khớp path của pfSense 2.9.2 nên Anti-Lockout Rule mặc định trên `em1` vẫn đang hiển thị.
- **Kiểm thử End-to-End qua WAN pfSense:** Hoàn tất 4 chế độ (`baseline`, `blocking`, `fixed`, `secure`) và HTTPS (`lab/evidence/end-to-end-20261221T025944Z/`), đối chiếu ModSecurity rule IDs (`942100`, `941100`, `941110`, `941160`, `941390`, `949110`, `is_interrupted=true`), log block phân vùng mạng (`1900000003` WAN:8000, `1900000010` DMZ→LAN:443) và PCAP WAN/DMZ.
- **Kiểm thử đối chiếu trình duyệt Chrome headless:** Hoàn tất cả `baseline` (HTTP 200, alert `LAB-XSS`, DOM marker `LAB-XSS executed`) và `blocking` (HTTP 403, 0 alert, `403 Forbidden`) tại `lab/evidence/browser-xss/`, sau đó khôi phục chế độ mặc định `WAF_MODE=On`, `APP_SAFE_MODE=1`.
- **Vận hành & ảnh GUI:** Đã sửa lỗi quoting `UserKnownHostsFile` với khoảng trắng trong đường dẫn, dừng helper cài đặt `serial-console.js`, hoàn thiện `Start-Lab.ps1`, `Stop-Lab.ps1`, `Sync-LabNetwork.ps1`, nghiệm thu chu trình cold shutdown/boot (không cần bridge serial) và chụp 7 ảnh giao diện pfSense tại `lab/evidence/pfsense-gui/`.

Phần còn ngoài phạm vi của bài thực nghiệm này gồm: Snort/Suricata trực tiếp trên pfSense, thử nghiệm trên Mac Apple Silicon, kiểm thử mở rộng (POST/JSON/upload, stored/DOM XSS, hiệu năng), video/slide thuyết trình và triển khai production.
