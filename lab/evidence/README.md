# Bằng chứng công khai

Snapshot chọn lọc từ lab ngày 21/12/2026:

- `smoke-summary.json`: HTTP status ở bốn chế độ.
- `end-to-end-20261221T025944Z/result.json`: kết quả end-to-end; đã bỏ đường dẫn ổ đĩa của máy chạy.
- `status-audit-summary.json`: client lab, URI kiểm thử, status, trạng thái chặn và rule IDs; đã bỏ đường dẫn raw log cục bộ.
- `browser-xss/baseline.json`, `blocking.json` và PNG tương ứng: Chrome ghi nhận XSS thực thi ở baseline và HTTP 403 khi blocking; đã bỏ đường dẫn profile trình duyệt.
- `cold-boot-verification.json`: trạng thái sau chu trình shutdown/boot.
- `final-config-manifest.json`: phiên bản, image digest, alias, số rule và NAT; đã bỏ metadata của XML backup riêng tư.

Raw audit/console/firewall logs, PCAP, XML backup, ảnh pfSense GUI và dữ liệu máy ảo được giữ riêng. Các tài liệu thực nghiệm có thể mô tả những bằng chứng gốc đó; các liên kết tới artifact không công khai được chuyển về trang này. Không giả định có thể tái tạo toàn bộ phép kiểm chứng chỉ từ các tóm tắt public.