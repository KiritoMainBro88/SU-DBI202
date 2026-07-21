# Cosplay Costume Rental Management Database

[![SQL Server 2022](https://img.shields.io/badge/SQL%20Server-2022-CC2927?logo=microsoftsqlserver&logoColor=white)](https://learn.microsoft.com/sql/sql-server/)
[![Regression tests](https://img.shields.io/badge/regression-46%20passed-16803A)](evidence/TEST_RESULTS.txt)
[![Audited release](https://img.shields.io/badge/audited-22%20July%202026-1F5A94)](docs/PROJECT_AUDIT.md)
[![License: MIT](https://img.shields.io/badge/license-MIT-F59E0B.svg)](LICENSE)

Đồ án nhóm môn **DBI202 – Database Systems** xây dựng cơ sở dữ liệu SQL Server cho quy trình thuê trang phục cosplay: catalog và physical variants, đơn thuê theo khoảng ngày, nhiều payment trên một đơn, phí trả trễ và lịch sử bảo trì.

Đây là **audited portfolio release ngày 22/07/2026**, thực hiện sau khi các Lab 1–5 đã nộp. Bản này sửa và ghi rõ các lỗi phát hiện ở bản cũ; không thay đổi các thư mục bài nộp gốc và không mô tả đây là sản phẩm cá nhân-only.

## Kết quả đã xác minh

- SQL Server 2022 Developer `16.0.1000.6`.
- `46 passed, 0 failed`; `sqlcmd` exit code `0`.
- 11 tables, 12 foreign keys, 4 functions, 5 procedures, 6 triggers, 4 views và 10 supporting indexes.
- 8 core prompts, 8 ảnh hội thoại gốc và 3 hallucination/quality-risk cases trong AI Audit Log cá nhân.
- Report, ERD, normalization, algorithms, testcase và AI Audit evidence dùng cùng object inventory và test IDs.

Raw output: [evidence/TEST_RESULTS.txt](evidence/TEST_RESULTS.txt) · Phân tích sửa lỗi: [docs/PROJECT_AUDIT.md](docs/PROJECT_AUDIT.md)

## ERD

![Audited physical ERD](docs/diagrams/erd.png)

`RentalOrders → RentalOrderDetails` và `RentalOrders → Payments` đều là quan hệ 1:N. Vì vậy payment được nhận diện bằng `PaymentID`; không gộp payment vào key của order/detail như phần normalization cũ.

## Điểm kỹ thuật chính

- `sp_CreateRentalOrder` nhận table-valued parameter để tạo nhiều variants trong một transaction.
- `XACT_ABORT`, `TRY/CATCH`, `UPDLOCK` và `HOLDLOCK` bảo vệ atomicity, active-rental limit và date-range availability.
- Overlap sử dụng quy tắc half-open interval: `startA < endB AND startB < endA`.
- Giá thuê, deposit và late fee được snapshot ở `RentalOrderDetails` để không viết lại lịch sử khi policy thay đổi.
- Late fee là một `Payment` riêng với `PaymentType = 'LateFee'`.
- Trigger dùng `inserted`/`deleted` theo tập hợp và xử lý multi-row DML.
- Variant state được tính lại từ toàn bộ rental/maintenance facts còn hiệu lực; đóng một maintenance row không thể vô tình mở khóa variant còn record khác.

## Chạy lại database và tests

Yêu cầu: SQL Server 2022 (hoặc phiên bản tương thích), `sqlcmd`, Windows authentication và quyền tạo/sửa database dự án.

> [!WARNING]
> Lệnh dưới đây rebuild toàn bộ project objects bên trong database có tên chính xác `CosplayRentalDB`. Hãy kiểm tra đúng SQL Server instance trước khi thêm `-ConfirmRebuild`.

```powershell
Set-Location "D:\path\to\SU-DBI202"
.\scripts\verify-database.ps1 -Server localhost -ConfirmRebuild
```

Kết quả cuối mong đợi:

```text
RESULT: 46 passed, 0 failed
Verification completed successfully.
```

Muốn tạo lại file evidence từ một lần chạy mới:

```powershell
.\scripts\capture-verification.ps1 -Server localhost -ConfirmRebuild
```

## Tài liệu nên xem

- [Audited Report – PDF](output/pdf/FinalReport_Group3_Audited.pdf): bản trình bày chính, 26 trang A4.
- [Editable Report – DOCX](docs/editable/FinalReport_Group3_Audited.docx): bản chỉnh sửa cô đọng.
- [Personal AI Audit Log](docs/ai-audit-logs/SE2027_SE204330_NguyenDinhChuong_AI_AuditLog_Group3_VI.xlsx): của Nguyễn Đình Chương; có sheet evidence sau nộp tách biệt.
- [ERD source](docs/diagrams/erd.mmd), [normalization source](docs/diagrams/normalization.mmd), [rental workflow source](docs/diagrams/rental-workflow.mmd).
- [SHA-256 manifest](evidence/SHA256SUMS.txt): kiểm tra tính toàn vẹn của release artifacts.

## Cấu trúc repository

```text
database/                 schema, seed data, queries và programmable objects
tests/                    executable regression harness (T01–T46)
scripts/                  verify, capture evidence và generate documentation
docs/diagrams/            ERD, normalization, workflow (Mermaid + PNG)
docs/editable/            report DOCX
docs/ai-audit-logs/       AI Audit Log cá nhân có evidence thật
output/pdf/               audited report PDF
evidence/                 raw result, screenshot summary, checksum, verification notes
```

## Team attribution

| Contributor | Student ID | Attribution được xác nhận |
|---|---:|---|
| Nguyễn Đình Chương | SE204330 | Project leader; post-submission SQL audit, verification và repository curation |
| Cù Xuân Thắng | SE204282 | Group contributor trong bài nộp môn học gốc |
| Đỗ Nguyễn Anh Quân | SE204291 | Group contributor trong bài nộp môn học gốc |
| Nguyễn Huy Trọng | SE204270 | Group contributor trong bài nộp môn học gốc |

Class `SE2027` · Lecturer `Mai Thanh Tuấn`.

## AI evidence và tính trung thực

Workbook công khai chỉ là Audit Log cá nhân của Nguyễn Đình Chương. Tám prompt và tám ảnh hội thoại gốc được giữ nguyên. Sheet thứ 5 ghi rõ evidence được bổ sung **sau khi nộp bài**, liên kết lỗi → correction → test → hash; nó không biến công việc audit sau này thành prompt lịch sử giả. Audit Log của các thành viên khác không được đưa lên repository này.

## Giới hạn

Đây là đồ án học tập, không phải production rental platform. Repository chưa tuyên bố đã kiểm thử authentication, payment gateway, accounting ledger, disaster recovery, production security hoặc high-volume concurrency benchmark. `AvailabilityStatus` là current-state cache; availability tương lai vẫn phải tính từ dated rental details.

## License

Source code và tài liệu trong audited release được phát hành theo [MIT License](LICENSE), giữ nguyên attribution cho toàn bộ DBI202 Group 3. Tên môn học và trademark của bên thứ ba thuộc về chủ sở hữu tương ứng.
