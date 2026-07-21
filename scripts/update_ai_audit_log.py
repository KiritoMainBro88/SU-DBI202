from __future__ import annotations

from copy import copy
from hashlib import sha256
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont
from openpyxl import load_workbook
from openpyxl.drawing.image import Image as XLImage
from openpyxl.styles import Alignment, Border, Font, PatternFill, Side
from openpyxl.utils import get_column_letter
from openpyxl.worksheet.pagebreak import Break


ROOT = Path(__file__).resolve().parents[1]
WORKBOOK = ROOT / "docs" / "ai-audit-logs" / "SE2027_SE204330_NguyenDinhChuong_AI_AuditLog_Group3_VI.xlsx"
RESULTS = ROOT / "evidence" / "TEST_RESULTS.txt"
SUMMARY_IMAGE = ROOT / "evidence" / "sql-server-verification.png"
SHEET_NAME = "5. Minh chứng sau nộp"
REPO_URL = "https://github.com/KiritoMainBro88/SU-DBI202"

NAVY = "102A43"
BLUE = "1F5A94"
CYAN = "00A6A6"
ORANGE = "F59E0B"
PALE = "F6F9FC"
LIGHT = "EAF2F8"
GREEN = "16803A"
RED = "B42318"
INK = "243B53"
MUTED = "627D98"
WHITE = "FFFFFF"
GRID = "BCCCDC"


CORRECTIONS = [
    ("D-01", "Bootstrap phụ thuộc QUOTED_IDENTIFIER của client", "Khai báo đầy đủ SET options trước computed column", "TEST_RESULTS + base script", "ĐẠT"),
    ("D-02", "Variant không tồn tại/range sai vẫn báo available", "Validate identity và start < end", "T18–T20", "ĐẠT"),
    ("D-03", "Late-fee rate âm tạo phí âm", "Hợp đồng hàm trả 0 an toàn; CHECK chặn lưu âm", "T17, T22", "ĐẠT"),
    ("D-04", "Return OrderID không tồn tại không báo lỗi", "Lock, validate existence/status và THROW", "T40–T41", "ĐẠT"),
    ("D-05", "Trả trễ không tạo giao dịch phạt riêng", "Thêm PaymentType=LateFee, trạng thái Pending", "T10, T42", "ĐẠT"),
    ("D-06", "Đóng một maintenance có thể mở khóa sai variant", "Tính lại trạng thái từ toàn bộ record còn mở", "T33, T43", "ĐẠT"),
    ("D-07", "Order Cancelled vẫn chặn overlap", "Chỉ xét overlap khi cả hai order active", "T29–T30", "ĐẠT"),
    ("D-08", "Re-activate Cancelled order né overlap check", "Trigger kiểm tra chuyển trạng thái Order", "T31", "ĐẠT"),
    ("D-09", "Trigger thoát sớm vì đọc ROWCOUNT sau SET", "Đọc ROWCOUNT_BIG trước SET NOCOUNT; dùng inserted/deleted", "T30–T34, T45", "ĐẠT"),
    ("D-10", "Create procedure chỉ hỗ trợ một variant", "Table-valued parameter + insert nhiều details atomically", "T35–T37", "ĐẠT"),
    ("D-11", "Active limit/availability có race condition", "XACT_ABORT + UPDLOCK/HOLDLOCK", "T32 + code review", "ĐẠT"),
    ("D-12", "Lab 3 gộp Payment 1:N vào key của order/detail", "Tách PaymentID fact; sửa FD và claim BCNF", "T46 + Report §7–8", "ĐẠT"),
]


ARTIFACTS = [
    "database/CosplayRentalDB_Group3.sql",
    "database/CosplayRentalDB_SQL_Group3.sql",
    "tests/verify_database.sql",
    "output/pdf/FinalReport_Group3_Audited.pdf",
    "docs/diagrams/erd.png",
    "evidence/TEST_RESULTS.txt",
]


def font_path(name: str) -> str:
    return str(Path("C:/Windows/Fonts") / name)


def digest(path: Path) -> str:
    h = sha256()
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            h.update(chunk)
    return h.hexdigest()


def create_summary_image() -> None:
    lines = RESULTS.read_text(encoding="utf-8").splitlines()
    meta = lines[:10]
    pass_lines = [line for line in lines if line.startswith("PASS|")]
    result = next(line for line in reversed(lines) if line.startswith("RESULT:"))
    sample = pass_lines[:5] + ["… 36 checks omitted from this preview …"] + pass_lines[-5:]

    image = Image.new("RGB", (1800, 1080), "#0B1622")
    draw = ImageDraw.Draw(image)
    title_font = ImageFont.truetype(font_path("arialbd.ttf"), 54)
    sub_font = ImageFont.truetype(font_path("arial.ttf"), 28)
    mono_font = ImageFont.truetype(font_path("consola.ttf"), 23)
    result_font = ImageFont.truetype(font_path("arialbd.ttf"), 40)

    draw.rounded_rectangle((60, 55, 1740, 1020), radius=24, fill="#102A43", outline="#00A6A6", width=5)
    draw.text((105, 95), "SQL SERVER VERIFICATION — ACTUAL RUN", font=title_font, fill="#FFFFFF")
    draw.text((108, 165), "Generated from evidence/TEST_RESULTS.txt · 22 July 2026", font=sub_font, fill="#9FB3C8")
    y = 235
    for line in meta[2:10]:
        draw.text((110, y), line, font=mono_font, fill="#D9E2EC")
        y += 38
    y += 20
    for line in sample:
        color = "#74D99F" if line.startswith("PASS|") else "#F6C85F"
        display = line if len(line) <= 112 else line[:109] + "..."
        draw.text((110, y), display, font=mono_font, fill=color)
        y += 39
    draw.rounded_rectangle((108, 905, 1692, 975), radius=12, fill="#EAF2F8")
    draw.text((135, 919), f"{result}  ·  sqlcmd exit code 0", font=result_font, fill="#16803A")
    image.save(SUMMARY_IMAGE, quality=95)


def border():
    side = Side(style="thin", color=GRID)
    return Border(left=side, right=side, top=side, bottom=side)


def style_range(sheet, min_row, max_row, min_col=1, max_col=8):
    for row in sheet.iter_rows(min_row=min_row, max_row=max_row, min_col=min_col, max_col=max_col):
        for cell in row:
            cell.font = Font(name="Arial", size=10, color=INK)
            cell.alignment = Alignment(vertical="top", wrap_text=True)
            cell.border = border()


def merged_label(sheet, cell_range, text, fill=NAVY, size=13):
    sheet.merge_cells(cell_range)
    cell = sheet[cell_range.split(":")[0]]
    cell.value = text
    cell.fill = PatternFill("solid", fgColor=fill)
    cell.font = Font(name="Arial", size=size, bold=True, color=WHITE)
    cell.alignment = Alignment(horizontal="left", vertical="center")


def update_summary_sheet(workbook) -> None:
    sheet = workbook["1. Thông tin & Tóm tắt"]
    source_header = sheet["A15"]
    sheet.merge_cells("A19:F19")
    sheet["A19"] = "KHO MINH CHỨNG KIỂM CHỨNG SAU NỘP"
    sheet["A19"]._style = copy(source_header._style)
    sheet["A19"].font = copy(source_header.font)
    sheet["A19"].alignment = copy(source_header.alignment)
    sheet["A20"] = "Repository:"
    sheet["C20"] = REPO_URL
    sheet["C20"].hyperlink = REPO_URL
    sheet["C20"].style = "Hyperlink"
    sheet["A21"] = "Bản kiểm chứng:"
    sheet["C21"] = "22/07/2026 · SQL Server 2022 · 46 passed, 0 failed"
    for coord in ("A20", "A21"):
        sheet[coord].font = Font(name="Arial", size=10, bold=True, color=INK)
    for coord in ("C20", "C21"):
        sheet[coord].alignment = Alignment(wrap_text=True, vertical="top")


def create_evidence_sheet(workbook) -> None:
    if SHEET_NAME in workbook.sheetnames:
        del workbook[SHEET_NAME]
    sheet = workbook.create_sheet(SHEET_NAME)
    sheet.sheet_view.showGridLines = False
    sheet.freeze_panes = "A14"
    sheet.print_title_rows = "1:2"
    sheet.sheet_properties.pageSetUpPr.fitToPage = True
    sheet.page_setup.orientation = "landscape"
    sheet.page_setup.paperSize = sheet.PAPERSIZE_A4
    sheet.page_setup.fitToWidth = 1
    sheet.page_setup.fitToHeight = 0
    sheet.sheet_properties.outlinePr.summaryBelow = True
    widths = [13, 34, 46, 38, 23, 21, 21, 21]
    for idx, width in enumerate(widths, 1):
        sheet.column_dimensions[get_column_letter(idx)].width = width

    merged_label(sheet, "A1:H1", "MINH CHỨNG KIỂM CHỨNG SAU NỘP — DBI202 GROUP 3", NAVY, 18)
    sheet.row_dimensions[1].height = 34
    sheet.merge_cells("A2:H2")
    sheet["A2"] = (
        "Sheet này được thêm ngày 22/07/2026 sau khi bài môn học đã nộp. "
        "Đây là evidence kiểm chứng/sửa lỗi, KHÔNG phải prompt lịch sử mới và không thay thế 8 ảnh hội thoại gốc ở Sheet 2."
    )
    sheet["A2"].fill = PatternFill("solid", fgColor="FFF7E6")
    sheet["A2"].font = Font(name="Arial", size=10, bold=True, color=RED)
    sheet["A2"].alignment = Alignment(wrap_text=True, vertical="center")
    sheet.row_dimensions[2].height = 42

    metadata = [
        (4, "Sinh viên", "Nguyễn Đình Chương", "MSSV", "SE204330"),
        (5, "Môn / lớp", "DBI202 / SE2027", "Nhóm", "Group 3"),
        (6, "Repository", REPO_URL, "Release", "Audited 1.0.0"),
        (7, "Môi trường", "SQL Server 2022 Developer 16.0.1000.6", "Ngày chạy", "22/07/2026 (Asia/Saigon)"),
        (8, "Kết quả", "46 passed, 0 failed; sqlcmd exit code 0", "Phạm vi", "Schema + functions + triggers + procedures + workflows"),
    ]
    for row, left_label, left_value, right_label, right_value in metadata:
        sheet.cell(row, 1, left_label); sheet.merge_cells(start_row=row, start_column=2, end_row=row, end_column=4); sheet.cell(row, 2, left_value)
        sheet.cell(row, 5, right_label); sheet.merge_cells(start_row=row, start_column=6, end_row=row, end_column=8); sheet.cell(row, 6, right_value)
        for col in (1, 5):
            sheet.cell(row, col).fill = PatternFill("solid", fgColor=LIGHT)
            sheet.cell(row, col).font = Font(name="Arial", size=10, bold=True, color=NAVY)
        for col in range(1, 9):
            sheet.cell(row, col).border = border()
            sheet.cell(row, col).alignment = Alignment(wrap_text=True, vertical="center")
    sheet["B6"].hyperlink = REPO_URL; sheet["B6"].style = "Hyperlink"

    merged_label(sheet, "A10:H10", "ĐỐI CHIẾU LỖI — BẢN SỬA — TEST THỰC THI", BLUE, 13)
    sheet.merge_cells("A11:H11")
    sheet["A11"] = (
        "Nguyên tắc: không coi compile thành công là đủ. Mỗi correction bên dưới phải có executable test, catalog check "
        "hoặc normalization review tương ứng trong Report và repository."
    )
    sheet["A11"].font = Font(name="Arial", size=10, italic=True, color=MUTED)
    sheet["A11"].alignment = Alignment(wrap_text=True, vertical="center")
    sheet.row_dimensions[11].height = 32

    headers = ["Mã", "Lỗi quan sát ở bản cũ", "Cách sửa trong audited release", "Minh chứng", "Kết quả"]
    for col, value in enumerate(headers, 1):
        sheet.cell(13, col, value)
    sheet.merge_cells("E13:H13")
    for cell in sheet[13]:
        cell.fill = PatternFill("solid", fgColor=NAVY)
        cell.font = Font(name="Arial", size=10, bold=True, color=WHITE)
        cell.alignment = Alignment(horizontal="center", vertical="center", wrap_text=True)
        cell.border = border()
    sheet.row_dimensions[13].height = 30
    row = 14
    for code, defect, correction, evidence, result in CORRECTIONS:
        values = [code, defect, correction, evidence, result]
        for col, value in enumerate(values, 1):
            sheet.cell(row, col, value)
        sheet.merge_cells(start_row=row, start_column=5, end_row=row, end_column=8)
        style_range(sheet, row, row)
        sheet.cell(row, 1).font = Font(name="Arial", size=10, bold=True, color=BLUE)
        sheet.cell(row, 5).font = Font(name="Arial", size=10, bold=True, color=GREEN)
        sheet.cell(row, 5).alignment = Alignment(horizontal="center", vertical="center")
        if row % 2 == 0:
            for col in range(1, 9):
                sheet.cell(row, col).fill = PatternFill("solid", fgColor=PALE)
        sheet.row_dimensions[row].height = 42
        row += 1
    sheet.auto_filter.ref = f"A13:H{row-1}"
    sheet.row_breaks.append(Break(id=row - 1))

    merged_label(sheet, f"A{row+1}:H{row+1}", "TỆP MINH CHỨNG VÀ SHA-256", BLUE, 13)
    header_row = row + 2
    for col, value in enumerate(("Repository path", "SHA-256", "Mục đích"), 1):
        sheet.cell(header_row, col, value)
    sheet.merge_cells(start_row=header_row, start_column=1, end_row=header_row, end_column=3)
    sheet.merge_cells(start_row=header_row, start_column=4, end_row=header_row, end_column=6)
    sheet.merge_cells(start_row=header_row, start_column=7, end_row=header_row, end_column=8)
    for cell in sheet[header_row]:
        cell.fill = PatternFill("solid", fgColor=NAVY)
        cell.font = Font(name="Arial", size=10, bold=True, color=WHITE)
        cell.alignment = Alignment(horizontal="center", vertical="center")
        cell.border = border()
    purposes = {
        "database/CosplayRentalDB_Group3.sql": "Schema, constraints, seed fixture",
        "database/CosplayRentalDB_SQL_Group3.sql": "Functions, procedures, triggers, views, indexes",
        "tests/verify_database.sql": "46 executable assertions",
        "output/pdf/FinalReport_Group3_Audited.pdf": "Report đã đồng bộ object/test/normalization",
        "docs/diagrams/erd.png": "ERD vật lý",
        "evidence/TEST_RESULTS.txt": "Raw sqlcmd result và environment",
    }
    file_row = header_row + 1
    for rel in ARTIFACTS:
        path = ROOT / rel
        sheet.cell(file_row, 1, rel); sheet.merge_cells(start_row=file_row, start_column=1, end_row=file_row, end_column=3)
        sheet.cell(file_row, 4, digest(path)); sheet.merge_cells(start_row=file_row, start_column=4, end_row=file_row, end_column=6)
        sheet.cell(file_row, 7, purposes[rel]); sheet.merge_cells(start_row=file_row, start_column=7, end_row=file_row, end_column=8)
        style_range(sheet, file_row, file_row)
        sheet.cell(file_row, 1).hyperlink = f"{REPO_URL}/blob/main/{rel}"
        sheet.cell(file_row, 1).font = Font(name="Arial", size=9, color="0563C1", underline="single")
        sheet.cell(file_row, 4).font = Font(name="Consolas", size=8, color=INK)
        sheet.row_dimensions[file_row].height = 28
        file_row += 1

    sheet.row_breaks.append(Break(id=file_row - 1))

    merged_label(sheet, f"A{file_row+1}:H{file_row+1}", "MINH CHỨNG TRỰC QUAN TỪ LẦN CHẠY THỰC", CYAN, 13)
    note_row = file_row + 2
    sheet.merge_cells(start_row=note_row, start_column=1, end_row=note_row, end_column=8)
    sheet.cell(note_row, 1, "Ảnh dưới đây được dựng trực tiếp từ evidence/TEST_RESULTS.txt để xem nhanh. File TXT và SHA-256 là nguồn kiểm chứng chính.")
    sheet.cell(note_row, 1).font = Font(name="Arial", size=10, italic=True, color=MUTED)
    sheet.cell(note_row, 1).alignment = Alignment(wrap_text=True)
    image_row = note_row + 1
    img = XLImage(str(SUMMARY_IMAGE))
    img.width = 900
    img.height = 540
    sheet.add_image(img, f"A{image_row}")
    for r in range(image_row, image_row + 31):
        sheet.row_dimensions[r].height = 15


def main() -> None:
    if not WORKBOOK.exists():
        raise FileNotFoundError(WORKBOOK)
    if not RESULTS.exists():
        raise FileNotFoundError(RESULTS)
    create_summary_image()
    workbook = load_workbook(WORKBOOK)
    before_images = sum(len(sheet._images) for sheet in workbook.worksheets if sheet.title != SHEET_NAME)
    update_summary_sheet(workbook)
    create_evidence_sheet(workbook)
    workbook.properties.title = "DBI202 Group 3 — AI Audit Log — Nguyễn Đình Chương"
    workbook.properties.subject = "Personal AI use, Human Delta and post-submission verification evidence"
    workbook.properties.creator = "Nguyễn Đình Chương"
    workbook.properties.lastModifiedBy = "Nguyễn Đình Chương"
    workbook.properties.keywords = "DBI202, AI Audit Log, SQL Server, evidence, Human Delta"
    workbook.properties.description = (
        "Eight original core-prompt entries and screenshots, three hallucination cases, "
        "plus a dated post-submission verification sheet added on 22 July 2026."
    )
    workbook.save(WORKBOOK)
    check = load_workbook(WORKBOOK)
    after_images = sum(len(sheet._images) for sheet in check.worksheets)
    if after_images != before_images + 1:
        raise RuntimeError(f"Expected {before_images + 1} workbook images, found {after_images}")
    if check[SHEET_NAME]["A8"].value != "Kết quả":
        raise RuntimeError("Evidence sheet verification failed")
    print(f"Updated workbook: {len(check.sheetnames)} sheets, {after_images} embedded images.")


if __name__ == "__main__":
    main()
