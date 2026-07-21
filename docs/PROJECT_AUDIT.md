# DBI202 Project Audit

Ngày audit: **22/07/2026** · Phạm vi: bản mới nhất của Labs 1–5 và final package trong thư mục môn học gốc.

## Kết luận

Bản nộp cũ thể hiện đúng topic và có đủ hướng tiếp cận ERD → schema → SQL nâng cao, nhưng còn lỗi giữa claim trong report và hành vi SQL thật. Audited release sửa trực tiếp trong repository tách riêng; không sửa các thư mục bài nộp gốc.

Kết quả cuối được tái tạo trên SQL Server 2022 Developer `16.0.1000.6`: **46 passed, 0 failed**.

## Các lỗi quan trọng đã xác nhận

1. Persisted computed column phụ thuộc client bật `QUOTED_IDENTIFIER`; plain `sqlcmd` có thể fail.
2. Availability function trả `1` cho VariantID không tồn tại và date range đảo ngược.
3. Late-fee function có thể tạo số âm khi fee rate âm.
4. Return procedure không báo lỗi khi OrderID không tồn tại.
5. Return workflow không tạo transaction phí trễ riêng.
6. Đóng một maintenance record có thể đặt variant thành `Available` dù còn record khác đang mở.
7. Detail của order `Cancelled` vẫn có thể chặn booking active hợp lệ.
8. Re-activate một cancelled order có thể né overlap validation.
9. Trigger kiểm tra row count sau `SET NOCOUNT ON`, dẫn đến thoát sớm và bỏ qua business rules.
10. Create procedure chỉ tạo một variant mặc dù schema là order 1:N details.
11. Active limit và availability validation có race window nếu hai session chạy đồng thời.
12. Lab 3 mô tả payment 1:N nhưng lại dùng key `(OrderID, VariantID)` và đặt payment attributes phụ thuộc OrderID; claim normalization này không đúng.

## Correction map

| ID | Correction | Evidence |
|---|---|---|
| D-01 | Khai báo đầy đủ required SET options | Base script chạy bằng plain `sqlcmd` |
| D-02–D-03 | Function contract kiểm tra identity/date/money | T14–T20 |
| D-04–D-05 | Return validation và separate late-fee payment | T40–T42 |
| D-06 | Recompute state từ mọi maintenance/rental fact | T33, T43 |
| D-07–D-08 | Chỉ active orders giữ inventory; validate status transition | T29–T31 |
| D-09 | `ROWCOUNT_BIG()` trước `SET NOCOUNT`; set-based inserted/deleted | T30–T34, T45 |
| D-10 | TVP multi-item create workflow | T35–T37 |
| D-11 | `XACT_ABORT`, `UPDLOCK`, `HOLDLOCK` | T32 + code review |
| D-12 | Tách `PaymentID` fact; sửa FD/BCNF qualification | Report §7–8, T46 |

## Normalization được sửa

Raw rental document có hai repeating groups độc lập: items và payments. Khi flatten, hai nhóm tạo fan-out `items × payments`; vì vậy một row không thể được nhận diện chỉ bằng `(OrderID, VariantID)`. Bản audited tách:

- `RentalOrders`: order header fact.
- `RentalOrderDetails`: dated item fact và historical pricing snapshots.
- `Payments`: monetary fact có `PaymentID`, hỗ trợ nhiều transaction/order.
- `MaintenanceRecords`: service fact riêng, không được thêm vào decomposition nếu raw relation ban đầu không chứa nó mà không giải thích nguồn.

Claim 3NF/BCNF chỉ áp dụng cho stored base facts. `LineTotal` là derived persisted expression; `AvailabilityStatus` là controlled operational cache và được ghi rõ giới hạn.

## AI Audit consistency

- 8 core prompts / khoảng 46 tổng interactions.
- 8 embedded conversation screenshots.
- 3 hallucination/quality-risk cases.
- 4 phần Human Delta cho từng entry.
- Sheet thứ 5 chỉ ghi evidence audit ngày 22/07/2026; không thêm prompt lịch sử giả.

## Những điều chưa tuyên bố

Không có bằng chứng để tuyên bố production security, external payment integration, disaster recovery hay high-volume concurrency performance. Các phần này được ghi là out of scope trong Report và README.
