from __future__ import annotations

from pathlib import Path
from textwrap import dedent

from PIL import Image, ImageDraw, ImageFont
from docx import Document
from docx.enum.section import WD_SECTION
from docx.enum.text import WD_ALIGN_PARAGRAPH
from docx.enum.table import WD_TABLE_ALIGNMENT, WD_CELL_VERTICAL_ALIGNMENT
from docx.oxml import OxmlElement
from docx.oxml.ns import qn
from docx.shared import Cm, Inches, Pt, RGBColor
from reportlab.lib import colors
from reportlab.lib.enums import TA_CENTER, TA_LEFT
from reportlab.lib.pagesizes import A4
from reportlab.lib.styles import ParagraphStyle, getSampleStyleSheet
from reportlab.lib.units import mm
from reportlab.pdfbase import pdfmetrics
from reportlab.pdfbase.ttfonts import TTFont
from reportlab.platypus import (
    BaseDocTemplate,
    Frame,
    Image as RLImage,
    KeepTogether,
    LongTable,
    PageBreak,
    PageTemplate,
    Paragraph,
    Preformatted,
    Spacer,
    Table,
    TableStyle,
)


ROOT = Path(__file__).resolve().parents[1]
DIAGRAM_DIR = ROOT / "docs" / "diagrams"
EDITABLE_DIR = ROOT / "docs" / "editable"
PDF_DIR = ROOT / "output" / "pdf"

NAVY = colors.HexColor("#102A43")
BLUE = colors.HexColor("#1F5A94")
CYAN = colors.HexColor("#00A6A6")
ORANGE = colors.HexColor("#F59E0B")
INK = colors.HexColor("#243B53")
MUTED = colors.HexColor("#627D98")
LIGHT = colors.HexColor("#EAF2F8")
PALE = colors.HexColor("#F6F9FC")
GREEN = colors.HexColor("#16803A")
RED = colors.HexColor("#B42318")


TEAM = [
    ("Nguyễn Đình Chương", "SE204330", "Project leader; post-submission SQL audit, verification and repository curation"),
    ("Cù Xuân Thắng", "SE204282", "Group contributor in the original course submission"),
    ("Đỗ Nguyễn Anh Quân", "SE204291", "Group contributor in the original course submission"),
    ("Nguyễn Huy Trọng", "SE204270", "Group contributor in the original course submission"),
]


TEST_GROUPS = {
    "Catalog and seed fixture": [
        "Catalog contains 11 application tables",
        "Catalog contains 4 scalar functions",
        "Catalog contains 5 stored procedures",
        "Catalog contains 6 DML triggers",
        "Catalog contains 4 reporting views",
        "LineTotal is a persisted computed column",
        "All 12 foreign keys are present",
        "Redundant non-unique Users.Email index was removed",
        "Seed row counts match the documented fixture",
        "Seed includes a separate late-fee payment",
        "Customer and staff profiles match their Users.Role values",
        "Seed availability states match active rental and maintenance states",
    ],
    "Functions and boundaries": [
        "Rental total function calculates a valid line",
        "Rental total function rejects an invalid date range",
        "Rental total function rejects a negative rate",
        "Late-fee function calculates overdue days",
        "Late-fee function rejects a negative fee rate",
        "Availability function rejects a missing variant",
        "Availability function rejects an invalid date range",
        "Availability function accepts a free future interval",
        "Active-rental count matches the seed fixture",
    ],
    "Constraints and trigger rules": [
        "Negative payment amount is rejected",
        "Returned order without ActualReturnDate is rejected",
        "Duplicate variant inside one order is rejected",
        "Open maintenance record with EndDate is rejected",
        "Customer profile with non-customer role is rejected",
        "Staff profile with non-staff role is rejected",
        "User role update conflicting with subtype is rejected",
        "Cancelled order detail may overlap an active order",
        "Overlapping active rental detail is rejected",
        "Reactivating a cancelled overlapping order is rejected",
        "Active-rental limit cannot be reduced below current usage",
        "Second open maintenance record for one variant is rejected",
        "Maintenance conflicting with an active rental is rejected",
    ],
    "Procedures and end-to-end workflows": [
        "Create-order procedure supports multiple variants",
        "Create-order payment equals the sum of line totals",
        "Create-order ExpectedReturnDate uses the latest item end date",
        "Create-order procedure rejects an empty item list",
        "Create-order procedure rejects a missing variant",
        "Return procedure rejects a missing order",
        "Return procedure rejects an order that is only reserved",
        "Late return creates a pending penalty and releases inventory",
        "Maintenance procedures keep record and variant state synchronized",
        "Revenue procedure rejects a reversed date range",
        "Deleting the final detail from an active order is rejected",
        "Multiple payment records per order remain supported",
    ],
}


DATA_DICTIONARY = [
    ("Users", "UserID", "Email", "Identity and role root; optional Customer or Staff subtype"),
    ("Customers", "CustomerID", "UserID", "Customer profile and active-rental limit"),
    ("Staff", "StaffID", "UserID", "Staff profile and operational position"),
    ("Categories", "CategoryID", "CategoryName", "Costume taxonomy"),
    ("PricingPolicies", "PolicyID", "PolicyName", "Current default daily rate, deposit and late fee"),
    ("Costumes", "CostumeID", "—", "Character/theme master linked to category and policy"),
    ("CostumeVariants", "VariantID", "—", "Physical rentable unit with size, condition and current state"),
    ("RentalOrders", "OrderID", "—", "Rental header, customer/staff, lifecycle and return dates"),
    ("RentalOrderDetails", "DetailID", "OrderID + VariantID", "Item/date fact with historical price snapshots"),
    ("Payments", "PaymentID", "—", "1:N monetary transactions per order, including late fees"),
    ("MaintenanceRecords", "MaintenanceID", "—", "Service history for a physical variant"),
]


OBJECTS = [
    ("Functions", "4", "Rental total, late fee, active count, date-range availability"),
    ("Procedures", "5", "Create/return rental, add/close maintenance, revenue summary"),
    ("Triggers", "6", "Rental, maintenance and user-subtype invariants; set-based and multi-row-safe"),
    ("Views", "4", "Rental history, monthly revenue, available variants, order financial summary"),
    ("Indexes", "10", "Foreign-key, status/date and reporting access paths"),
]


DEFECTS = [
    ("D-01", "Bootstrap required client-specific QUOTED_IDENTIFIER behavior", "Declare all required SET options before persisted computed-column creation", "Catalog/bootstrap"),
    ("D-02", "Missing variant and invalid ranges returned available", "Validate identity and date contract in fn_CheckVariantAvailable", "Function tests"),
    ("D-03", "Negative late-fee rates produced negative fees", "Reject invalid fee inputs with a zero-safe function contract", "Function tests"),
    ("D-04", "Return procedure silently accepted a missing order", "Lock and validate order existence and eligible status; THROW on failure", "Procedure tests"),
    ("D-05", "Late return did not create a separate fee transaction", "Create a Pending LateFee payment using snapshotted detail rates", "Workflow test"),
    ("D-06", "Closing one maintenance row could release a still-maintained variant", "Recompute current state from all remaining open records", "Maintenance test"),
    ("D-07", "Cancelled details incorrectly blocked valid reservations", "Evaluate overlap only when both orders are active", "Trigger tests"),
    ("D-08", "Reactivating a cancelled order could evade overlap checks", "Validate order-status transitions against existing details", "Trigger tests"),
    ("D-09", "Trigger logic was not reliably multi-row-safe", "Use inserted/deleted sets and ROWCOUNT_BIG before SET NOCOUNT", "46-test run"),
    ("D-10", "Create procedure supported one item despite a 1:N detail model", "Accept a table-valued item request and create all rows atomically", "Procedure tests"),
    ("D-11", "Customer rental limit had a concurrency gap", "Use XACT_ABORT plus UPDLOCK/HOLDLOCK during validation", "Code review + tests"),
    ("D-12", "Lab 3 treated a 1:N Payment as if dependent only on OrderID", "Separate PaymentID fact and correct the key/FD/normalization narrative", "Normalization review"),
]


BUSINESS_RULES = [
    ("BR-01", "Each physical CostumeVariant belongs to exactly one Costume."),
    ("BR-02", "A rental order belongs to one Customer and may be processed by one Staff member."),
    ("BR-03", "An active order must retain at least one rental detail."),
    ("BR-04", "The same Variant may not appear twice in one order."),
    ("BR-05", "Active date intervals for the same Variant may not overlap; cancelled orders do not reserve inventory."),
    ("BR-06", "A Customer may not exceed ActiveRentalLimit, including concurrent creation attempts."),
    ("BR-07", "Maintenance/Retired variants cannot enter an active rental workflow."),
    ("BR-08", "Only one Open/InProgress maintenance record is allowed per Variant."),
    ("BR-09", "Detail rates are snapshots so historical invoices survive policy changes."),
    ("BR-10", "A returned order has ActualReturnDate; non-returned orders do not."),
    ("BR-11", "Late fee = overdue days × snapshotted LateFeePerDay and is a separate Payment."),
    ("BR-12", "A User subtype must agree with Users.Role for Customer and Staff profiles."),
]


def font_path(name: str) -> str:
    path = Path("C:/Windows/Fonts") / name
    if not path.exists():
        raise FileNotFoundError(path)
    return str(path)


def register_pdf_fonts() -> None:
    pdfmetrics.registerFont(TTFont("Arial", font_path("arial.ttf")))
    pdfmetrics.registerFont(TTFont("Arial-Bold", font_path("arialbd.ttf")))
    pdfmetrics.registerFont(TTFont("Arial-Italic", font_path("ariali.ttf")))
    pdfmetrics.registerFont(TTFont("Consolas", font_path("consola.ttf")))


def pil_font(size: int, bold: bool = False) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(font_path("arialbd.ttf" if bold else "arial.ttf"), size=size)


def rounded_box(draw: ImageDraw.ImageDraw, xy, radius=18, fill="#FFFFFF", outline="#1F5A94", width=3):
    draw.rounded_rectangle(xy, radius=radius, fill=fill, outline=outline, width=width)


def draw_erd(path: Path) -> None:
    img = Image.new("RGB", (2100, 1550), "#F6F9FC")
    d = ImageDraw.Draw(img)
    positions = {
        "Users": (70, 70), "Customers": (650, 70), "Staff": (1230, 70),
        "Categories": (60, 430), "PricingPolicies": (520, 430), "Costumes": (1040, 430), "CostumeVariants": (1570, 430),
        "RentalOrders": (430, 850), "RentalOrderDetails": (1110, 850),
        "Payments": (340, 1230), "MaintenanceRecords": (1510, 1230),
    }
    fields = {
        "Users": ["PK UserID", "UK Email", "FullName, Phone, Role"],
        "Customers": ["PK CustomerID", "FK/UK UserID", "Address, ActiveRentalLimit"],
        "Staff": ["PK StaffID", "FK/UK UserID", "Position"],
        "Categories": ["PK CategoryID", "UK CategoryName", "Description"],
        "PricingPolicies": ["PK PolicyID", "UK PolicyName", "DailyRate, Deposit, LateFee"],
        "Costumes": ["PK CostumeID", "FK CategoryID, PolicyID", "Name, Character, Theme"],
        "CostumeVariants": ["PK VariantID", "FK CostumeID", "Size, Condition, Availability"],
        "RentalOrders": ["PK OrderID", "FK CustomerID, StaffID", "Dates, Status"],
        "RentalOrderDetails": ["PK DetailID", "FK OrderID, VariantID", "Dates, price snapshots, LineTotal"],
        "Payments": ["PK PaymentID", "FK OrderID", "Amount, Method, Status, Type"],
        "MaintenanceRecords": ["PK MaintenanceID", "FK VariantID, StaffID", "Dates, Issue, Cost, Status"],
    }
    widths = {name: 410 for name in positions}
    widths["RentalOrderDetails"] = 480
    widths["MaintenanceRecords"] = 500
    h = 220

    def center(name):
        x, y = positions[name]
        return x + widths[name] // 2, y + h // 2

    relations = [
        ("Users", "Customers", "1 : 0..1"), ("Users", "Staff", "1 : 0..1"),
        ("Customers", "RentalOrders", "1 : N"), ("Staff", "RentalOrders", "0..1 : N"),
        ("Categories", "Costumes", "1 : N"), ("PricingPolicies", "Costumes", "1 : N"),
        ("Costumes", "CostumeVariants", "1 : N"), ("RentalOrders", "RentalOrderDetails", "1 : N"),
        ("CostumeVariants", "RentalOrderDetails", "1 : N"), ("RentalOrders", "Payments", "1 : N"),
        ("CostumeVariants", "MaintenanceRecords", "1 : N"), ("Staff", "MaintenanceRecords", "0..1 : N"),
    ]
    for a, b, label in relations:
        ax, ay = center(a); bx, by = center(b)
        d.line((ax, ay, bx, by), fill="#829AB1", width=5)
        lx, ly = (ax + bx) // 2, (ay + by) // 2
        box = d.textbbox((0, 0), label, font=pil_font(22, True))
        tw, th = box[2] - box[0], box[3] - box[1]
        d.rounded_rectangle((lx - tw//2 - 8, ly - th//2 - 5, lx + tw//2 + 8, ly + th//2 + 5), 8, fill="#FFFFFF")
        d.text((lx - tw//2, ly - th//2), label, font=pil_font(22, True), fill="#486581")

    for name, (x, y) in positions.items():
        w = widths[name]
        rounded_box(d, (x, y, x+w, y+h), fill="#FFFFFF", outline="#1F5A94", width=4)
        d.rounded_rectangle((x, y, x+w, y+58), radius=18, fill="#102A43")
        d.rectangle((x, y+35, x+w, y+58), fill="#102A43")
        d.text((x+18, y+13), name, font=pil_font(28, True), fill="#FFFFFF")
        for idx, field in enumerate(fields[name]):
            fill = "#16803A" if field.startswith("PK") else "#243B53"
            d.text((x+20, y+78+idx*42), field, font=pil_font(23, idx == 0), fill=fill)
    d.text((70, 1495), "Notation: PK = primary key, FK = foreign key, UK = unique key; relationship lines show logical cardinality.", font=pil_font(24), fill="#486581")
    img.save(path, quality=95)


def draw_workflow(path: Path) -> None:
    img = Image.new("RGB", (1900, 1080), "#F6F9FC")
    d = ImageDraw.Draw(img)
    nodes = [
        ("1", "Validate customer, staff, item list\nand date ranges"),
        ("2", "BEGIN TRANSACTION\nXACT_ABORT ON"),
        ("3", "Lock customer and requested variants\nUPDLOCK + HOLDLOCK"),
        ("4", "Check active limit, maintenance\nand date overlap"),
        ("5", "Insert order and all details\nwith price snapshots"),
        ("6", "Insert one Pending Rental payment\nfor SUM(LineTotal)"),
        ("7", "COMMIT and return OrderID\nor THROW + ROLLBACK"),
    ]
    x_positions = [80, 560, 1040, 1450, 1040, 560, 80]
    y_positions = [100, 100, 100, 430, 760, 760, 760]
    for i in range(len(nodes)-1):
        x1, y1 = x_positions[i]+190, y_positions[i]+100
        x2, y2 = x_positions[i+1]+190, y_positions[i+1]+100
        d.line((x1, y1, x2, y2), fill="#00A6A6", width=10)
        d.ellipse((x2-9, y2-9, x2+9, y2+9), fill="#00A6A6")
    for (num, text), x, y in zip(nodes, x_positions, y_positions):
        rounded_box(d, (x, y, x+380, y+200), fill="#FFFFFF", outline="#1F5A94", width=5)
        d.ellipse((x+22, y+22, x+84, y+84), fill="#F59E0B")
        d.text((x+43, y+34), num, font=pil_font(28, True), fill="#102A43", anchor="mm")
        d.multiline_text((x+25, y+105), text, font=pil_font(25, True), fill="#243B53", spacing=9)
    d.text((80, 1015), "Atomicity boundary: no order header, detail or payment survives a rejected request.", font=pil_font(28, True), fill="#102A43")
    img.save(path, quality=95)


def draw_normalization(path: Path) -> None:
    img = Image.new("RGB", (1900, 1000), "#F6F9FC")
    d = ImageDraw.Draw(img)
    rounded_box(d, (80, 90, 700, 315), fill="#FFF7E6", outline="#F59E0B", width=5)
    d.text((115, 120), "UNF RENTAL DOCUMENT", font=pil_font(34, True), fill="#102A43")
    d.multiline_text((115, 180), "Order header\n{Rental items}*\n{Payments}*", font=pil_font(29), fill="#243B53", spacing=10)
    rounded_box(d, (80, 610, 700, 865), fill="#EAF2F8", outline="#1F5A94", width=5)
    d.text((115, 640), "1NF FLAT FORM", font=pil_font(34, True), fill="#102A43")
    d.multiline_text((115, 700), "Atomic cells, but item × payment\nfan-out and repeated master data", font=pil_font(29), fill="#243B53", spacing=10)
    d.line((390, 315, 390, 610), fill="#00A6A6", width=10)
    d.polygon([(390, 610), (365, 570), (415, 570)], fill="#00A6A6")
    groups = [
        ("MASTER DATA", "Users · Customers · Staff\nCategories · Policies\nCostumes · Variants", 850, 70),
        ("ORDER FACT", "RentalOrders", 850, 380),
        ("LINE FACT", "RentalOrderDetails\nprice snapshots", 1360, 380),
        ("PAYMENT FACT", "Payments (1:N)", 850, 700),
        ("SERVICE FACT", "MaintenanceRecords", 1360, 700),
    ]
    for title, text, x, y in groups:
        rounded_box(d, (x, y, x+430, y+220), fill="#FFFFFF", outline="#16803A", width=5)
        d.text((x+25, y+25), title, font=pil_font(30, True), fill="#16803A")
        d.multiline_text((x+25, y+82), text, font=pil_font(27), fill="#243B53", spacing=8)
    for y in (180, 490, 810):
        d.line((700, 730 if y == 810 else 735-y//4, 850, y), fill="#00A6A6", width=8)
    d.line((700, 735, 1360, 490), fill="#00A6A6", width=8)
    d.line((700, 735, 1360, 810), fill="#00A6A6", width=8)
    d.text((80, 935), "3NF/BCNF claim applies to stored base facts; LineTotal is a derived persisted expression, not a determinant.", font=pil_font(26, True), fill="#102A43")
    img.save(path, quality=95)


def pdf_styles():
    s = getSampleStyleSheet()
    return {
        "title": ParagraphStyle("Title", fontName="Arial-Bold", fontSize=29, leading=34, textColor=colors.white, alignment=TA_LEFT),
        "subtitle": ParagraphStyle("Subtitle", fontName="Arial", fontSize=13, leading=19, textColor=colors.HexColor("#D9EAF7")),
        "h1": ParagraphStyle("H1", fontName="Arial-Bold", fontSize=20, leading=25, textColor=NAVY, spaceAfter=8*mm, keepWithNext=True),
        "h2": ParagraphStyle("H2", fontName="Arial-Bold", fontSize=13, leading=17, textColor=BLUE, spaceBefore=3*mm, spaceAfter=2*mm, keepWithNext=True),
        "body": ParagraphStyle("Body", fontName="Arial", fontSize=9.4, leading=14, textColor=INK, spaceAfter=2.6*mm),
        "small": ParagraphStyle("Small", fontName="Arial", fontSize=7.8, leading=10.4, textColor=INK),
        "tiny": ParagraphStyle("Tiny", fontName="Arial", fontSize=6.7, leading=8.4, textColor=INK),
        "callout": ParagraphStyle("Callout", fontName="Arial-Bold", fontSize=10, leading=15, textColor=NAVY),
        "caption": ParagraphStyle("Caption", fontName="Arial-Italic", fontSize=7.5, leading=10, textColor=MUTED, alignment=TA_CENTER),
        "code": ParagraphStyle("Code", fontName="Consolas", fontSize=7.3, leading=9.5, textColor=INK, leftIndent=4*mm, rightIndent=4*mm),
        "toc": ParagraphStyle("TOC", fontName="Arial", fontSize=10, leading=17, textColor=INK),
    }


def p(text, style):
    return Paragraph(text, style)


def bullet(text, style):
    return Paragraph(f"• {text}", style)


def styled_table(data, widths, styles, header=True, font_size=7.7, repeat=1):
    converted = []
    for r, row in enumerate(data):
        converted.append([Paragraph(str(v), styles["small"] if r else styles["small"]) for v in row])
    t = LongTable(converted, colWidths=widths, repeatRows=repeat if header else 0, hAlign="LEFT")
    commands = [
        ("FONTNAME", (0, 0), (-1, -1), "Arial"),
        ("FONTSIZE", (0, 0), (-1, -1), font_size),
        ("VALIGN", (0, 0), (-1, -1), "TOP"),
        ("GRID", (0, 0), (-1, -1), 0.35, colors.HexColor("#BCCCDC")),
        ("LEFTPADDING", (0, 0), (-1, -1), 5),
        ("RIGHTPADDING", (0, 0), (-1, -1), 5),
        ("TOPPADDING", (0, 0), (-1, -1), 5),
        ("BOTTOMPADDING", (0, 0), (-1, -1), 5),
        ("ROWBACKGROUNDS", (0, 1 if header else 0), (-1, -1), [colors.white, PALE]),
    ]
    if header:
        commands += [
            ("BACKGROUND", (0, 0), (-1, 0), NAVY),
            ("TEXTCOLOR", (0, 0), (-1, 0), colors.white),
            ("FONTNAME", (0, 0), (-1, 0), "Arial-Bold"),
        ]
    t.setStyle(TableStyle(commands))
    return t


class NumberedDocTemplate(BaseDocTemplate):
    def __init__(self, filename, **kwargs):
        super().__init__(filename, **kwargs)
        self._saved_page_states = []


def page_decor(canvas, doc):
    canvas.saveState()
    page = canvas.getPageNumber()
    if page > 1:
        canvas.setStrokeColor(colors.HexColor("#D9E2EC"))
        canvas.line(18*mm, A4[1]-15*mm, A4[0]-18*mm, A4[1]-15*mm)
        canvas.setFont("Arial-Bold", 7.5)
        canvas.setFillColor(NAVY)
        canvas.drawString(18*mm, A4[1]-11.5*mm, "DBI202 · COSPLAY RENTAL DATABASE")
        canvas.setFont("Arial", 7.5)
        canvas.setFillColor(MUTED)
        canvas.drawRightString(A4[0]-18*mm, A4[1]-11.5*mm, "Audited release · 22 July 2026")
        canvas.line(18*mm, 14*mm, A4[0]-18*mm, 14*mm)
        canvas.drawString(18*mm, 9.5*mm, "Group 3 · Class SE2027")
        canvas.drawRightString(A4[0]-18*mm, 9.5*mm, f"Page {page}")
    canvas.restoreState()


def section_title(story, number, title, styles, kicker=None):
    story.append(p(f"{number}  {title}", styles["h1"]))
    if kicker:
        story.append(p(kicker, styles["callout"]))
        story.append(Spacer(1, 3*mm))


def callout(text, styles, accent=CYAN):
    t = Table([[Paragraph(text, styles["callout"])]], colWidths=[174*mm])
    t.setStyle(TableStyle([
        ("BACKGROUND", (0,0),(-1,-1), LIGHT),
        ("BOX", (0,0),(-1,-1), 0.8, accent),
        ("LINEBEFORE", (0,0),(0,-1), 5, accent),
        ("LEFTPADDING", (0,0),(-1,-1), 10),
        ("RIGHTPADDING", (0,0),(-1,-1), 10),
        ("TOPPADDING", (0,0),(-1,-1), 9),
        ("BOTTOMPADDING", (0,0),(-1,-1), 9),
    ]))
    return t


def build_pdf(path: Path, erd_path: Path, workflow_path: Path, norm_path: Path) -> None:
    styles = pdf_styles()
    doc = NumberedDocTemplate(
        str(path), pagesize=A4, rightMargin=18*mm, leftMargin=18*mm,
        topMargin=20*mm, bottomMargin=19*mm,
        title="Cosplay Costume Rental Management Database — Audited Report",
        author="DBI202 Group 3",
        subject="Database design, normalization, algorithms and executable regression evidence",
    )
    frame = Frame(doc.leftMargin, doc.bottomMargin, doc.width, doc.height, id="body")
    doc.addPageTemplates([PageTemplate(id="main", frames=[frame], onPage=page_decor)])
    story = []

    # Cover
    cover = Table([[""]], colWidths=[174*mm], rowHeights=[82*mm])
    cover.setStyle(TableStyle([("BACKGROUND", (0,0),(-1,-1), NAVY), ("BOX", (0,0),(-1,-1), 0, NAVY)]))
    story += [cover, Spacer(1, -68*mm), p("DBI202 · DATABASE SYSTEMS", styles["subtitle"]), Spacer(1, 7*mm),
              p("COSPLAY COSTUME<br/>RENTAL MANAGEMENT<br/>DATABASE", styles["title"]),
              Spacer(1, 11*mm), p("Audited technical report", styles["subtitle"]), Spacer(1, 45*mm)]
    metadata = [
        ["Course / class", "DBI202 / SE2027"],
        ["Lecturer", "Mai Thanh Tuấn"],
        ["Team", "Group 3 · four contributors"],
        ["Verified platform", "Microsoft SQL Server 2022 Developer (16.0.1000.6)"],
        ["Release date", "22 July 2026"],
        ["Repository", "github.com/KiritoMainBro88/SU-DBI202"],
    ]
    mt = Table([[p(a, styles["small"]), p(b, styles["small"])] for a,b in metadata], colWidths=[40*mm, 128*mm])
    mt.setStyle(TableStyle([
        ("LINEBELOW", (0,0),(-1,-1), 0.35, colors.HexColor("#D9E2EC")),
        ("TEXTCOLOR", (0,0),(0,-1), MUTED), ("FONTNAME", (0,0),(0,-1), "Arial-Bold"),
        ("LEFTPADDING", (0,0),(-1,-1), 4), ("TOPPADDING", (0,0),(-1,-1), 6), ("BOTTOMPADDING", (0,0),(-1,-1), 6),
    ]))
    story += [mt, Spacer(1, 10*mm), callout("This release is a post-submission audit. It preserves team attribution, documents corrections explicitly, and does not rewrite the history of the original submission.", styles, ORANGE), PageBreak()]

    section_title(story, "00", "Document control", styles, "One source of truth for the report, SQL scripts, test harness and personal AI evidence.")
    story.append(styled_table([
        ["Field", "Value"], ["Document ID", "DBI202-G3-COSPLAY-AUDIT-2026-07-22"],
        ["Status", "Audited portfolio release"], ["Scope", "Labs 1–5 consolidated around the final relational implementation"],
        ["Authoring basis", "Original dated submissions, executable T-SQL, the personal AI Audit Log and regression results"],
        ["Change policy", "Corrections are dated; original source folders remain untouched outside this repository"],
    ], [42*mm,132*mm], styles))
    story += [Spacer(1, 6*mm), p("Team attribution", styles["h2"]), styled_table([["Contributor", "Student ID", "Recorded role / scope"]] + [list(x) for x in TEAM], [45*mm,27*mm,102*mm], styles),
              Spacer(1, 5*mm), p("Revision history", styles["h2"]), styled_table([
                  ["Version", "Date", "Description"],
                  ["Course submissions", "19 May–1 July 2026", "Original Lab 1–5 and final package"],
                  ["1.0.0 audited", "22 July 2026", "Corrected SQL, normalization, diagrams and executable evidence"],
              ], [30*mm,38*mm,106*mm], styles), PageBreak()]

    section_title(story, "01", "Executive summary", styles)
    story.append(p("The system manages the rental of physical cosplay costume variants. It separates customer/staff identities, catalog and pricing master data, dated rental transactions, multiple payments and maintenance history. The reviewed release uses 11 application tables, 12 foreign keys, 4 scalar functions, 5 stored procedures, 6 DML triggers, 4 reporting views and 10 supporting indexes.", styles["body"]))
    story.append(callout("Verification result: <font color='#16803A'>46 passed, 0 failed</font> on SQL Server 2022 Developer. The scripts run with standard sqlcmd settings; no client-specific -I workaround is required.", styles))
    story += [Spacer(1, 6*mm), p("Audit conclusions", styles["h2"])]
    for text in [
        "The physical design now matches the business rules claimed by the report.",
        "Payment is correctly modeled as a 1:N fact identified by PaymentID; it is not collapsed into the order key.",
        "Date-overlap, maintenance and active-limit rules are enforced in transactional procedures and set-based triggers.",
        "Historical rates are snapshots on RentalOrderDetails; policy changes do not rewrite past invoices.",
        "AI evidence remains personal and authentic: eight original core-prompt screenshots are retained, with a dated post-submission verification sheet added separately.",
    ]:
        story.append(bullet(text, styles["body"]))
    story += [Spacer(1, 5*mm), p("Primary evidence", styles["h2"]), styled_table([
        ["Artifact", "Purpose"],
        ["database/CosplayRentalDB_Group3.sql", "Repeatable schema, constraints and deterministic seed fixture"],
        ["database/CosplayRentalDB_SQL_Group3.sql", "Queries, functions, procedures, triggers, views and indexes"],
        ["tests/verify_database.sql", "46 executable regression assertions"],
        ["docs/ai-audit-logs/*.xlsx", "Nguyễn Đình Chương's personal AI use, screenshots and Human Delta"],
        ["evidence/", "Environment, results, correction map and cryptographic checksums"],
    ], [64*mm,110*mm], styles), PageBreak()]

    section_title(story, "02", "Problem definition and scope", styles)
    story.append(p("A costume rental business owns multiple physical variants of each costume. Customers reserve those variants for date intervals; staff process rentals and maintenance; the system calculates charges, records independent payment transactions and produces operational reports.", styles["body"]))
    story.append(p("Actors and responsibilities", styles["h2"]))
    story.append(styled_table([
        ["Actor", "Supported responsibilities", "Out of scope"],
        ["Customer", "Identity, active-rental limit, rental history", "Authentication UI, identity verification"],
        ["Rental staff", "Create/return orders, inspect payment state", "Cash-register integration"],
        ["Maintenance staff", "Open/close service records, update actions/cost", "Parts inventory and vendors"],
        ["Manager/admin", "Revenue, utilization and financial summaries", "Payroll and accounting ledger"],
    ], [34*mm,78*mm,62*mm], styles))
    story += [Spacer(1, 6*mm), p("Boundary of the database", styles["h2"])]
    for text in [
        "Authoritative: relational keys, state/date consistency, price snapshots, overlap protection and audit-friendly payment/maintenance history.",
        "Operational cache: CostumeVariants.AvailabilityStatus summarizes the current state and is synchronized by triggers.",
        "Not claimed: a production authentication system, external payment gateway, full accounting, image storage or web application.",
    ]:
        story.append(bullet(text, styles["body"]))
    story += [Spacer(1, 5*mm), callout("Design principle: keep master data, order header, line facts, monetary facts and service facts separate. This avoids fan-out, update anomalies and false one-payment-per-order assumptions.", styles), PageBreak()]

    section_title(story, "03", "Business rules", styles, "Every rule below is mapped to a key, constraint, procedure, trigger or regression test.")
    story.append(styled_table([["ID", "Rule"]] + [list(x) for x in BUSINESS_RULES], [21*mm,153*mm], styles, font_size=7.5))
    story += [Spacer(1, 6*mm), p("State vocabulary", styles["h2"]), styled_table([
        ["Domain", "Allowed values", "Interpretation"],
        ["Rental order", "Reserved · CheckedOut · Returned · Cancelled · Overdue", "Lifecycle state; active set is Reserved/CheckedOut/Overdue"],
        ["Variant", "Available · Reserved · Rented · Maintenance · Retired", "Current operational summary, not a future calendar"],
        ["Payment", "Pending · Paid · Refunded · Failed", "Transaction settlement state"],
        ["Payment type", "Rental · LateFee · Refund · DepositAdjustment", "Business reason for the transaction"],
        ["Maintenance", "Open · InProgress · Closed", "Open/InProgress blocks active rental"],
    ], [30*mm,72*mm,72*mm], styles), PageBreak()]

    section_title(story, "04", "Entity–relationship model", styles, "The ERD is the structural artifact used in place of an application-class UML diagram for this database-centered project.")
    story += [RLImage(str(erd_path), width=174*mm, height=128.4*mm), Spacer(1, 3*mm), p("Figure 1. Audited physical ERD. The editable Mermaid source is stored in docs/diagrams/erd.mmd.", styles["caption"]),
              Spacer(1, 4*mm), callout("The two deliberate 1:N facts are visible: RentalOrders → Payments and RentalOrders → RentalOrderDetails. A payment therefore requires PaymentID and must never be keyed only by OrderID.", styles, ORANGE), PageBreak()]

    section_title(story, "05", "Relational schema and cardinality", styles)
    story.append(styled_table([["Relation", "Primary key", "Alternate key", "Purpose"]] + [list(x) for x in DATA_DICTIONARY], [35*mm,28*mm,35*mm,76*mm], styles, font_size=7.2))
    story += [Spacer(1, 6*mm), p("Cardinality decisions", styles["h2"])]
    for text in [
        "Users–Customers and Users–Staff are optional 1:0..1 subtypes; unique UserID prevents duplicate subtype rows.",
        "RentalOrders–RentalOrderDetails is 1:N; an active order cannot lose its final detail.",
        "RentalOrders–Payments is 1:N to support rental charge, late fee, refund and deposit adjustment independently.",
        "Costumes–CostumeVariants is 1:N because the rentable unit is the variant, not the character/theme master.",
        "CostumeVariants–MaintenanceRecords is 1:N historically, with at most one open record at a time.",
    ]:
        story.append(bullet(text, styles["body"]))
    story.append(PageBreak())

    section_title(story, "06", "Physical design: keys and integrity", styles)
    story.append(styled_table([
        ["Layer", "Mechanism", "Examples"],
        ["Entity integrity", "11 primary keys", "UserID, VariantID, OrderID, DetailID, PaymentID, MaintenanceID"],
        ["Referential integrity", "12 foreign keys", "Order → Customer/Staff; Detail → Order/Variant; Payment → Order"],
        ["Alternate identity", "UNIQUE constraints", "Users.Email; subtype UserID; category/policy name; order+variant"],
        ["Row-local rules", "CHECK constraints", "positive money, status domains, start < end, return-state/date agreement"],
        ["Cross-row rules", "DML triggers", "overlap, active limit, one open maintenance, subtype role"],
        ["Workflow rules", "Stored procedures", "atomic create/return/maintenance transitions"],
        ["Concurrency", "UPDLOCK + HOLDLOCK", "customer limit and requested variant ranges are serialized"],
    ], [35*mm,45*mm,94*mm], styles))
    story += [Spacer(1, 6*mm), p("Price-history decision", styles["h2"]), p("PricingPolicies stores current defaults. When an order is created, DailyRate, DepositAmount and LateFeePerDay are copied to RentalOrderDetails. These are historical snapshots and intentionally remain unchanged when a policy is edited. LineTotal is a persisted computed expression over the snapshot fields and date interval.", styles["body"]),
              p("Required SET options", styles["h2"]), p("The bootstrap explicitly enables ANSI_NULLS, ANSI_PADDING, ANSI_WARNINGS, ARITHABORT, CONCAT_NULL_YIELDS_NULL and QUOTED_IDENTIFIER, and disables NUMERIC_ROUNDABORT. This removes dependence on the SSMS/sqlcmd client profile when creating the persisted computed column.", styles["body"]),
              PageBreak()]

    section_title(story, "07", "Normalization: corrected derivation", styles)
    story += [RLImage(str(norm_path), width=174*mm, height=91.6*mm), Spacer(1, 3*mm), p("Figure 2. Corrected normalization path. Repeating items and payments are independent facts.", styles["caption"]), Spacer(1, 4*mm)]
    story.append(p("UNF to 1NF", styles["h2"]))
    story.append(p("A rental document naturally contains an order header plus repeating item and payment groups. Flattening both groups produces an item × payment fan-out. A candidate identifier for such a flat row would need OrderID, DetailID and PaymentID; the original claim that (OrderID, VariantID) identifies payment rows was therefore invalid.", styles["body"]))
    story.append(p("Functional dependencies", styles["h2"]))
    for fd in [
        "OrderID → CustomerID, StaffID, OrderDate, Status, ExpectedReturnDate, ActualReturnDate",
        "DetailID → OrderID, VariantID, RentalStartDate, RentalEndDate, DailyRate, DepositAmount, LateFeePerDay",
        "PaymentID → OrderID, PaymentDate, Amount, PaymentMethod, PaymentStatus, PaymentType",
        "VariantID → CostumeID, SizeCode, Color, ConditionStatus, AvailabilityStatus",
        "MaintenanceID → VariantID, StaffID, StartDate, EndDate, IssueDescription, ActionTaken, Cost, Status",
    ]:
        story.append(bullet(fd, styles["small"]))
    story.append(PageBreak())

    section_title(story, "08", "Normalization: 2NF, 3NF and BCNF qualification", styles)
    story.append(p("2NF", styles["h2"]))
    story.append(p("Once each fact has its own surrogate key, non-key attributes depend on the whole key. The unique business key (OrderID, VariantID) on RentalOrderDetails also prevents duplicate item rows, but Payment remains identified independently by PaymentID.", styles["body"]))
    story.append(p("3NF", styles["h2"]))
    story.append(p("Customer, staff, category, pricing policy, costume and variant attributes are moved to their own relations. Order rows store foreign keys rather than repeated names or prices. Detail price snapshots are not a transitive dependency on PolicyID: they are copied transaction-time facts whose values may deliberately differ from the current policy.", styles["body"]))
    story.append(p("BCNF qualification", styles["h2"]))
    story.append(p("For stored base facts, every declared determinant is a candidate key or an enforced alternate key. LineTotal is a derived persisted computed column, so the report does not use it as a determinant when claiming normal form. AvailabilityStatus is an operational summary whose consistency is maintained by trigger logic; it is documented as controlled denormalization rather than hidden as a perfect historical calendar.", styles["body"]))
    story += [Spacer(1, 5*mm), styled_table([
        ["Anomaly", "Wide-table failure", "Normalized prevention"],
        ["Update", "Changing an email/policy repeats across transactions", "Master row changes once"],
        ["Insert", "Cannot add a costume before an order exists", "Catalog tables exist independently"],
        ["Delete", "Deleting the final rental could erase customer/costume facts", "FK-linked facts retain separate identity"],
        ["Fan-out", "Two items × two payments becomes four rows", "Detail and Payment are independent 1:N tables"],
    ], [28*mm,70*mm,76*mm], styles), PageBreak()]

    section_title(story, "09", "Core algorithm overview", styles)
    story += [RLImage(str(workflow_path), width=174*mm, height=98.9*mm), Spacer(1, 3*mm), p("Figure 3. sp_CreateRentalOrder transaction and rejection path.", styles["caption"]), Spacer(1, 5*mm)]
    story.append(callout("All validation and writes occur in one transaction. XACT_ABORT and TRY/CATCH guarantee rollback; UPDLOCK/HOLDLOCK prevent two sessions from both passing the same availability or active-limit check.", styles))
    story += [Spacer(1, 5*mm), p("Interval rule", styles["h2"]), p("Two half-open intervals [a, b) and [c, d) overlap exactly when a < d AND c < b. Adjacent bookings where b = c are allowed. This rule is used consistently by the availability function, create procedure and triggers.", styles["body"]), PageBreak()]

    section_title(story, "10", "Algorithm A — create a multi-item rental", styles)
    code = dedent("""
    INPUT CustomerID, optional StaffID, table Items(VariantID, StartDate, EndDate), PaymentMethod
    VALIDATE non-empty Items, valid dates, existing customer/staff/variants, no duplicate VariantID
    BEGIN TRANSACTION
      lock Customer row and count active orders under UPDLOCK + HOLDLOCK
      reject when active count >= ActiveRentalLimit
      lock requested Variant/date rows
      reject Maintenance/Retired variants or overlap with active order details
      create RentalOrders row with Status = Reserved and max item EndDate
      insert every RentalOrderDetails row with current policy values copied as snapshots
      insert one Pending Rental payment for SUM(LineTotal)
    COMMIT
    RETURN NewOrderID, ItemCount, ExpectedReturnDate
    ON ERROR: ROLLBACK and rethrow the original SQL error
    """).strip()
    story += [Preformatted(code, styles["code"]), Spacer(1, 5*mm), styled_table([
        ["Concern", "Decision"],
        ["Multiple items", "Table type dbo.RentalItemRequest mirrors the 1:N detail model"],
        ["Historical pricing", "Rates are snapshotted before payment is calculated"],
        ["Failure atomicity", "No orphan header or partial item list can remain"],
        ["Race condition", "Key/range locks are held until commit"],
        ["Result contract", "Returns identity, count and expected date; errors are explicit"],
    ], [40*mm,134*mm], styles), PageBreak()]

    section_title(story, "11", "Algorithm B — return and late fee", styles)
    code = dedent("""
    INPUT OrderID, ActualReturnDate, LateFeePaymentMethod
    BEGIN TRANSACTION
      lock Order row
      reject missing order or status not in {CheckedOut, Overdue}
      reject ActualReturnDate before OrderDate
      LateFee = SUM(max(0, ActualReturnDate - detail.RentalEndDate) × detail.LateFeePerDay)
      update order to Returned with ActualReturnDate
      if LateFee > 0: insert a separate Pending Payment with PaymentType = LateFee
      rental-order trigger recomputes each affected Variant current state
    COMMIT and return OrderID + LateFee
    ON ERROR: ROLLBACK and THROW
    """).strip()
    story += [Preformatted(code, styles["code"]), Spacer(1, 6*mm), p("Why a separate payment row?", styles["h2"]), p("The rental charge and penalty may have different dates, methods and settlement states. Combining them would destroy transaction history and recreate the normalization defect. The seed fixture demonstrates this with Order 2: one Paid Rental payment and one Paid LateFee payment.", styles["body"]),
              p("Fee boundary", styles["h2"]), p("The number of overdue days is evaluated per detail against its own RentalEndDate and snapshotted LateFeePerDay. A return on the contractual date produces zero fee; negative rates are rejected by storage constraints and return zero in the defensive function contract.", styles["body"]), PageBreak()]

    section_title(story, "12", "Algorithm C — maintenance and state synchronization", styles)
    code = dedent("""
    OPEN MAINTENANCE
      validate Variant, Staff, dates, cost and issue text
      lock Variant; reject any active rental or existing open maintenance
      insert InProgress record; trigger sets Variant = Maintenance

    CLOSE MAINTENANCE
      lock record; reject missing/already closed/invalid end date
      set EndDate, action, optional final cost and Status = Closed
      trigger recalculates Variant from all remaining maintenance and rental facts
    """).strip()
    story += [Preformatted(code, styles["code"]), Spacer(1, 6*mm), styled_table([
        ["Priority when recomputing Variant state", "Result"],
        ["Already Retired", "Retired remains terminal"],
        ["Any Open/InProgress maintenance", "Maintenance"],
        ["Any CheckedOut/Overdue order detail", "Rented"],
        ["Any Reserved order detail", "Reserved"],
        ["None of the above", "Available"],
    ], [92*mm,82*mm], styles), Spacer(1, 5*mm), callout("The recomputation checks all remaining facts. Closing one maintenance row therefore cannot release a variant while another open record still exists.", styles), PageBreak()]

    section_title(story, "13", "Programmable objects and reporting", styles)
    story.append(styled_table([["Object class", "Count", "Responsibility"]] + [list(x) for x in OBJECTS], [32*mm,19*mm,123*mm], styles))
    story += [Spacer(1, 5*mm), p("Reporting views", styles["h2"]), styled_table([
        ["View", "Grain", "Use"],
        ["vw_RentalHistory", "one rental detail", "Customer, costume, dates, staff and lifecycle"],
        ["vw_RevenueByMonth", "one year/month", "Paid-payment count and revenue"],
        ["vw_AvailableCostumeVariants", "one currently available variant", "Catalog lookup with default pricing"],
        ["vw_OrderFinancialSummary", "one order", "Item count, rental total, paid/pending/refunded amounts"],
    ], [56*mm,38*mm,80*mm], styles), Spacer(1, 5*mm), p("Query coverage", styles["h2"]), p("The advanced script retains examples from basic filtering and joins through aggregation, subqueries, window functions, set operations and reporting queries. Mutating examples are not auto-executed; executable workflow behavior is isolated in procedures and the rollback-based regression harness.", styles["body"]), PageBreak()]

    section_title(story, "14", "Test strategy", styles, "The report claims only results produced by the checked-in test harness on the recorded SQL Server instance.")
    story.append(styled_table([
        ["Test layer", "What it proves", "Isolation"],
        ["Catalog", "Object counts, keys and persisted expression", "Read-only metadata queries"],
        ["Fixture", "Deterministic rows, role consistency and current states", "Read-only assertions"],
        ["Function", "Happy paths plus invalid identity/date/money boundaries", "Pure scalar evaluation"],
        ["Constraint/trigger", "Invalid row/cross-row transitions are rejected", "Explicit transaction + rollback"],
        ["Procedure/workflow", "Multi-item creation, return, fee and maintenance side effects", "Explicit transaction + rollback"],
    ], [35*mm,94*mm,45*mm], styles))
    story += [Spacer(1, 6*mm), p("Pass criterion", styles["h2"]), p("Each assertion inserts one row into #Results. Expected failures count as PASS only when SQL Server rejects the DML. The script prints every row, calculates passed/failed totals and raises error 51000 if any test fails, allowing sqlcmd to return a failing exit code with -b.", styles["body"]),
              p("Environment", styles["h2"]), styled_table([
                  ["Component", "Recorded value"], ["Database engine", "Microsoft SQL Server 2022 Developer Edition"],
                  ["Product version", "16.0.1000.6"], ["Client", "sqlcmd with Windows authentication"],
                  ["Run date", "22 July 2026 (Asia/Saigon)"], ["Result", "46 passed · 0 failed"],
              ], [48*mm,126*mm], styles), PageBreak()]

    test_id = 1
    group_items = list(TEST_GROUPS.items())
    for page_no, (group, tests) in enumerate(group_items, start=1):
        section_title(story, f"15.{page_no}", "Executable test matrix", styles)
        rows = [["ID", "Group", "Assertion", "Expected / actual"]]
        for name in tests:
            if group == "Constraints and trigger rules":
                expected = "Allowed → PASS" if "may overlap" in name else "Rejected → PASS"
            elif group == "Procedures and end-to-end workflows" and "reject" in name.lower():
                expected = "Rejected → PASS"
            elif group == "Functions and boundaries" and "rejects" in name:
                expected = "Returns safe 0 → PASS"
            else:
                expected = "Assertion true → PASS"
            rows.append([f"T{test_id:02d}", group, name, expected])
            test_id += 1
        story.append(styled_table(rows, [16*mm,40*mm,86*mm,32*mm], styles, font_size=6.7))
        story += [Spacer(1, 5*mm), callout("Observed result for every test on 22 July 2026: PASS.", styles, GREEN), PageBreak()]

    section_title(story, "16", "Defect-to-evidence traceability", styles)
    story.append(styled_table([["ID", "Observed defect", "Correction", "Verification"]] + [list(x) for x in DEFECTS], [16*mm,56*mm,70*mm,32*mm], styles, font_size=6.5))
    story += [Spacer(1, 5*mm), p("Interpretation", styles["h2"]), p("A correction is not accepted because the SQL compiles. Each row above maps either to an executable assertion, a catalog check or an explicit normalization review. This separation prevents the report from overstating what automated tests prove.", styles["body"]), PageBreak()]

    section_title(story, "17", "AI assistance and human verification", styles)
    story.append(p("The personal AI Audit Log belongs to Nguyễn Đình Chương (SE204330). It records eight selected core prompts from approximately 46 total interactions and embeds eight original conversation screenshots. Three hallucination/quality-risk cases are retained: unsupported anomalies, CHECK-based cross-row overlap, and an insufficient UNIQUE(VariantID, RentalStartDate) proposal.", styles["body"]))
    story.append(styled_table([
        ["Requirement", "Recorded evidence", "Status"],
        ["5–8 core prompts", "8 detailed entries", "Met"],
        ["At least 2 hallucinations", "3 documented cases", "Met"],
        ["Human Delta", "Critical thinking, context, synthesis and decision ownership", "Met"],
        ["Evidence", "8 embedded screenshots plus report/SQL references", "Met"],
        ["Post-submission verification", "Dated sheet mapping defects to real tests and repository paths", "Added 22 Jul 2026"],
    ], [49*mm,91*mm,34*mm], styles))
    story += [Spacer(1, 6*mm), callout("Integrity boundary: the audit update does not invent historical prompts or screenshots. New evidence is labeled post-submission and tied to executable files and hashes.", styles, ORANGE),
              Spacer(1, 5*mm), p("Consistency with this report", styles["h2"])]
    for text in [
        "Eight core prompts and three hallucination cases are identical in both artifacts.",
        "Both artifacts identify relational SQL Server as the core model and Payment as a separate fact.",
        "Both artifacts reference the same audited scripts, 46-test result and release date.",
        "Only the student's personal Audit Log is published; other team members' logs remain outside this repository.",
    ]:
        story.append(bullet(text, styles["body"]))
    story.append(PageBreak())

    section_title(story, "18", "Known limitations and honest claims", styles)
    limits = [
        ("Current-state cache", "AvailabilityStatus summarizes present operational state. Future availability must still be calculated from dated details."),
        ("Workflow scheduler", "The database does not automatically move Reserved to CheckedOut/Overdue based on wall-clock time."),
        ("Payments", "Settlement/refund authorization is not integrated with an external gateway or accounting ledger."),
        ("Concurrency evidence", "Locking is implemented and reviewed, but no high-volume parallel load benchmark is claimed."),
        ("Security", "Authentication, row-level security, encryption policy and least-privilege production roles are outside the course scope."),
        ("Deletion policy", "Foreign keys intentionally do not cascade-delete financial or maintenance history."),
        ("Seed data", "The fixture is deterministic demonstration data, not real customer or financial data."),
        ("License", "MIT covers repository materials; course names and third-party trademarks remain with their owners."),
    ]
    story.append(styled_table([["Area", "Boundary"]] + [list(x) for x in limits], [39*mm,135*mm], styles))
    story += [Spacer(1, 7*mm), p("What the 46 tests do not prove", styles["h2"]), p("They do not prove production security, disaster recovery, performance at scale or compatibility with engines other than SQL Server 2022. The evidence supports course-level schema correctness and the enumerated business workflows only.", styles["body"]), PageBreak()]

    section_title(story, "19", "Reproduction guide", styles)
    story.append(p("Prerequisites: Microsoft SQL Server 2022 or compatible SQL Server with sqlcmd, and Windows authentication permission to create/use CosplayRentalDB.", styles["body"]))
    story.append(Preformatted(dedent(r"""
    Set-Location "D:\path\to\SU-DBI202"
    .\scripts\verify-database.ps1 -Server localhost -ConfirmRebuild
    """).strip(), styles["code"]))
    story += [Spacer(1, 5*mm), callout("Safety: the command rebuilds all project objects inside the database named CosplayRentalDB. Review the target instance before supplying -ConfirmRebuild.", styles, RED), Spacer(1, 5*mm)]
    story.append(styled_table([
        ["Step", "Expected observable result"],
        ["1. Base script", "Database context changes; 11 tables and deterministic fixture are created; CHECKCONSTRAINTS is clean"],
        ["2. Advanced script", "4 functions, 5 procedures, 6 triggers, 4 views and 10 indexes compile"],
        ["3. Test harness", "46 PASS rows and final line: RESULT: 46 passed, 0 failed"],
        ["4. Failure behavior", "Any failed assertion raises SQL error 51000; PowerShell exits with an error"],
    ], [34*mm,140*mm], styles))
    story += [Spacer(1, 6*mm), p("Manual inspection", styles["h2"]), p("Open vw_RentalHistory, vw_RevenueByMonth and vw_OrderFinancialSummary after the run to inspect reporting output. The test harness rolls workflow mutations back, so the deterministic seed remains stable.", styles["body"]), PageBreak()]

    section_title(story, "20", "Repository evidence map", styles)
    story.append(styled_table([
        ["Question from reviewer", "Best evidence"],
        ["Can the database be rebuilt?", "database/CosplayRentalDB_Group3.sql"],
        ["Where are algorithms implemented?", "Stored procedures in database/CosplayRentalDB_SQL_Group3.sql"],
        ["How is overlap prevented?", "fn_CheckVariantAvailable, rental triggers and T29–T31"],
        ["How was normalization corrected?", "Sections 7–8, docs/diagrams/normalization.mmd"],
        ["Are claims executable?", "tests/verify_database.sql and evidence/TEST_RESULTS.txt"],
        ["How was AI used?", "Personal workbook in docs/ai-audit-logs/"],
        ["Can artifacts be checked for tampering?", "evidence/SHA256SUMS.txt"],
        ["Who owns the work?", "Team table, CITATION.cff and Git history"],
    ], [63*mm,111*mm], styles))
    story += [Spacer(1, 8*mm), p("Final verification statement", styles["h2"]), p("On 22 July 2026, the audited scripts were rebuilt from scratch on SQL Server 2022 Developer and the checked-in harness completed with 46 passed and 0 failed. The report, diagrams, README and personal AI Audit Log were then aligned to that verified object inventory and correction map.", styles["body"]),
              Spacer(1, 7*mm), callout("Release decision: suitable as a transparent DBI202 learning portfolio. It should not be represented as a production-ready rental platform or as an individual-only project.", styles), PageBreak()]

    section_title(story, "A", "References", styles)
    references = [
        "Microsoft Learn. CREATE TRIGGER (Transact-SQL). https://learn.microsoft.com/sql/t-sql/statements/create-trigger-transact-sql",
        "Microsoft Learn. Use the inserted and deleted tables. https://learn.microsoft.com/sql/relational-databases/triggers/use-the-inserted-and-deleted-tables",
        "Microsoft Learn. Table hints (Transact-SQL): UPDLOCK and HOLDLOCK. https://learn.microsoft.com/sql/t-sql/queries/hints-transact-sql-table",
        "Microsoft Learn. SET XACT_ABORT (Transact-SQL). https://learn.microsoft.com/sql/t-sql/statements/set-xact-abort-transact-sql",
        "Microsoft Learn. SET QUOTED_IDENTIFIER (Transact-SQL). https://learn.microsoft.com/sql/t-sql/statements/set-quoted-identifier-transact-sql",
        "DBI202 course project guideline and Lab 1–5 submissions supplied by Group 3 (May–July 2026).",
    ]
    for i, ref in enumerate(references, 1):
        story.append(p(f"[{i}] {ref}", styles["body"]))
    story += [Spacer(1, 12*mm), p("Appendix note", styles["h2"]), p("The repository contains the audited report rather than silently replacing the dated originals. Anyone reviewing the portfolio can distinguish the course submission timeline from the later verification release.", styles["body"]),
              Spacer(1, 30*mm), callout("END OF AUDITED REPORT · DBI202 GROUP 3 · 22 JULY 2026", styles, NAVY)]

    doc.build(story)


def set_cell_shading(cell, fill):
    tc_pr = cell._tc.get_or_add_tcPr()
    shd = tc_pr.find(qn("w:shd"))
    if shd is None:
        shd = OxmlElement("w:shd")
        tc_pr.append(shd)
    shd.set(qn("w:fill"), fill)


def set_docx_cell_text(cell, text, bold=False, color="243B53", size=8):
    cell.text = ""
    para = cell.paragraphs[0]
    run = para.add_run(str(text))
    run.bold = bold
    run.font.name = "Arial"
    run.font.size = Pt(size)
    run.font.color.rgb = RGBColor.from_string(color)
    cell.vertical_alignment = WD_CELL_VERTICAL_ALIGNMENT.CENTER


def add_docx_table(doc, headers, rows, widths=None):
    table = doc.add_table(rows=1, cols=len(headers))
    table.alignment = WD_TABLE_ALIGNMENT.CENTER
    table.style = "Table Grid"
    for i, h in enumerate(headers):
        set_docx_cell_text(table.rows[0].cells[i], h, True, "FFFFFF", 8)
        set_cell_shading(table.rows[0].cells[i], "102A43")
    header_properties = table.rows[0]._tr.get_or_add_trPr()
    repeat_header = OxmlElement("w:tblHeader")
    repeat_header.set(qn("w:val"), "true")
    header_properties.append(repeat_header)
    for ridx, row in enumerate(rows):
        cells = table.add_row().cells
        for i, value in enumerate(row):
            set_docx_cell_text(cells[i], value, False, "243B53", 8)
            if ridx % 2:
                set_cell_shading(cells[i], "F6F9FC")
    if widths:
        for row in table.rows:
            for cell, width in zip(row.cells, widths):
                cell.width = Cm(width)
    doc.add_paragraph()
    return table


def add_docx_heading(doc, text, level=1):
    para = doc.add_heading(text, level=level)
    para.style.font.name = "Arial"
    for run in para.runs:
        run.font.color.rgb = RGBColor(16, 42, 67) if level == 1 else RGBColor(31, 90, 148)
    return para


def add_docx_body(doc, text, bold=False):
    para = doc.add_paragraph()
    para.paragraph_format.space_after = Pt(6)
    para.paragraph_format.line_spacing = 1.15
    run = para.add_run(text)
    run.bold = bold
    run.font.name = "Arial"
    run.font.size = Pt(9.5)
    run.font.color.rgb = RGBColor(36, 59, 83)
    return para


def build_docx(path: Path, erd_path: Path, workflow_path: Path, norm_path: Path) -> None:
    doc = Document()
    section = doc.sections[0]
    section.page_height = Cm(29.7); section.page_width = Cm(21)
    section.top_margin = Cm(1.8); section.bottom_margin = Cm(1.8)
    section.left_margin = Cm(1.8); section.right_margin = Cm(1.8)
    styles = doc.styles
    styles["Normal"].font.name = "Arial"; styles["Normal"].font.size = Pt(9.5)
    styles["Title"].font.name = "Arial"; styles["Title"].font.color.rgb = RGBColor(16,42,67)
    doc.core_properties.title = "Cosplay Costume Rental Management Database — Audited Report"
    doc.core_properties.author = "DBI202 Group 3"
    doc.core_properties.subject = "Database design, normalization, algorithms and regression evidence"
    doc.core_properties.keywords = "DBI202, SQL Server, T-SQL, ERD, normalization, testing"

    title = doc.add_paragraph()
    title.alignment = WD_ALIGN_PARAGRAPH.CENTER
    title.paragraph_format.space_before = Pt(80)
    r = title.add_run("DBI202 · DATABASE SYSTEMS\n\nCOSPLAY COSTUME RENTAL\nMANAGEMENT DATABASE")
    r.bold = True; r.font.name = "Arial"; r.font.size = Pt(28); r.font.color.rgb = RGBColor(16,42,67)
    sub = doc.add_paragraph("AUDITED TECHNICAL REPORT\nGroup 3 · Class SE2027 · 22 July 2026")
    sub.alignment = WD_ALIGN_PARAGRAPH.CENTER
    for rr in sub.runs:
        rr.font.name = "Arial"; rr.font.size = Pt(13); rr.font.color.rgb = RGBColor(31,90,148)
    doc.add_paragraph()
    add_docx_table(doc, ["Field", "Value"], [
        ("Lecturer", "Mai Thanh Tuấn"), ("Verified platform", "SQL Server 2022 Developer 16.0.1000.6"),
        ("Repository", "github.com/KiritoMainBro88/SU-DBI202"), ("Verification", "46 passed, 0 failed"),
    ], [4, 12])
    doc.add_page_break()

    add_docx_heading(doc, "00  Document control", 1)
    add_docx_body(doc, "This is a post-submission audit. Original dated submissions remain untouched outside the clean repository.")
    add_docx_table(doc, ["Contributor", "Student ID", "Recorded role / scope"], TEAM, [4.2,2.5,9.5])
    add_docx_heading(doc, "01  Executive summary", 1)
    add_docx_body(doc, "The reviewed release uses 11 application tables, 12 foreign keys, 4 scalar functions, 5 stored procedures, 6 DML triggers, 4 reporting views and 10 supporting indexes. It was rebuilt and verified on SQL Server 2022 Developer with 46 passed and 0 failed.")
    add_docx_table(doc, ["Artifact", "Purpose"], [
        ("database/CosplayRentalDB_Group3.sql", "Schema, constraints and deterministic data"),
        ("database/CosplayRentalDB_SQL_Group3.sql", "Queries and programmable objects"),
        ("tests/verify_database.sql", "46 executable checks"),
        ("docs/ai-audit-logs/*.xlsx", "Personal prompt evidence and Human Delta"),
    ], [6,10])

    add_docx_heading(doc, "02  Problem and business scope", 1)
    add_docx_body(doc, "The database manages physical cosplay variants, dated rentals, customer/staff responsibilities, independent payments and maintenance history. Authentication UI, payment-gateway integration and full accounting remain outside scope.")
    add_docx_heading(doc, "03  Business rules", 1)
    add_docx_table(doc, ["ID", "Rule"], BUSINESS_RULES, [2,14])

    add_docx_heading(doc, "04  Entity–relationship model", 1)
    doc.add_picture(str(erd_path), width=Inches(6.6))
    cap = doc.add_paragraph("Figure 1. Audited physical ERD. Editable Mermaid source: docs/diagrams/erd.mmd.")
    cap.alignment = WD_ALIGN_PARAGRAPH.CENTER
    add_docx_heading(doc, "05  Relational schema", 1)
    add_docx_table(doc, ["Relation", "PK", "Alternate key", "Purpose"], DATA_DICTIONARY, [3.2,2.4,3.4,7])

    add_docx_heading(doc, "06  Integrity architecture", 1)
    add_docx_body(doc, "Primary/foreign/unique keys enforce identity. CHECK constraints protect row-local domains. Set-based triggers protect overlap, active limits, subtype roles and maintenance state. Procedures provide atomic workflows with XACT_ABORT, TRY/CATCH, UPDLOCK and HOLDLOCK.")
    add_docx_table(doc, ["Object class", "Count", "Responsibility"], OBJECTS, [3.2,2,10.8])

    add_docx_heading(doc, "07  Corrected normalization", 1)
    doc.add_picture(str(norm_path), width=Inches(6.6))
    add_docx_body(doc, "An UNF rental document contains repeating items and repeating payments. Flattening them creates an item × payment fan-out; therefore (OrderID, VariantID) cannot identify payment rows. PaymentID identifies each payment fact independently.")
    for text in [
        "OrderID determines the order header.", "DetailID determines item dates and price snapshots.",
        "PaymentID determines payment date, amount, method, status and type.", "MaintenanceID determines service facts.",
        "3NF/BCNF claims apply to stored base facts; LineTotal is a derived persisted expression.",
    ]:
        para = doc.add_paragraph(style="List Bullet"); para.add_run(text)

    add_docx_heading(doc, "08  Core algorithms", 1)
    doc.add_picture(str(workflow_path), width=Inches(6.6))
    add_docx_heading(doc, "Algorithm A — multi-item rental", 2)
    add_docx_body(doc, "Validate inputs; begin transaction; lock customer and variants; enforce active limit and interval availability; create the order; snapshot rates into all details; create one pending rental payment; commit. Any error rolls back the complete unit.")
    add_docx_heading(doc, "Algorithm B — return and late fee", 2)
    add_docx_body(doc, "Lock and validate a CheckedOut/Overdue order; sum per-detail overdue days times snapshotted late-fee rates; mark returned; create a separate pending LateFee payment; let the trigger recompute variant state; commit.")
    add_docx_heading(doc, "Algorithm C — maintenance", 2)
    add_docx_body(doc, "Open only when the variant has no active rental or open maintenance. On close, validate dates/cost/action and recompute state from every remaining maintenance and rental fact.")

    add_docx_heading(doc, "09  Test strategy and matrix", 1)
    add_docx_body(doc, "Each assertion records PASS/FAIL in #Results. Invalid-action tests pass only when SQL Server rejects the operation. Any failed assertion raises error 51000 and a failing sqlcmd exit code.")
    tid = 1
    test_rows = []
    for group, tests in TEST_GROUPS.items():
        for name in tests:
            test_rows.append((f"T{tid:02d}", group, name, "PASS")); tid += 1
    add_docx_table(doc, ["ID", "Group", "Assertion", "Result"], test_rows, [1.5,3.7,9.3,1.5])

    add_docx_heading(doc, "10  Defect traceability", 1)
    add_docx_table(doc, ["ID", "Observed defect", "Correction", "Evidence"], DEFECTS, [1.4,5.4,6.4,2.8])
    add_docx_heading(doc, "11  AI assistance and human verification", 1)
    add_docx_body(doc, "Nguyễn Đình Chương's personal workbook retains eight original core prompts, eight embedded screenshots and three hallucination/quality-risk cases. A fifth sheet adds dated post-submission verification without inventing historical prompts or evidence.")

    add_docx_heading(doc, "12  Limitations", 1)
    add_docx_table(doc, ["Area", "Boundary"], [
        ("Current state", "AvailabilityStatus is a present-state cache; future availability is calculated from dated details."),
        ("Scheduling", "No wall-clock job automatically advances order states."),
        ("External systems", "No authentication UI, payment gateway or accounting ledger."),
        ("Performance", "No high-volume parallel benchmark is claimed."),
        ("Security", "Production roles, encryption and disaster recovery are outside course scope."),
    ], [4,12])

    add_docx_heading(doc, "13  Reproduction", 1)
    add_docx_body(doc, r'Run: .\scripts\verify-database.ps1 -Server localhost -ConfirmRebuild')
    add_docx_body(doc, "Safety: this rebuilds the project objects inside CosplayRentalDB. Expected final output: RESULT: 46 passed, 0 failed.")
    add_docx_heading(doc, "14  References", 1)
    for ref in [
        "Microsoft Learn — CREATE TRIGGER (Transact-SQL)",
        "Microsoft Learn — inserted and deleted tables",
        "Microsoft Learn — Table hints: UPDLOCK and HOLDLOCK",
        "Microsoft Learn — SET XACT_ABORT and SET QUOTED_IDENTIFIER",
        "DBI202 project guideline and Group 3 Lab 1–5 submissions (May–July 2026)",
    ]:
        para = doc.add_paragraph(style="List Number"); para.add_run(ref)

    footer = doc.sections[0].footer.paragraphs[0]
    footer.alignment = WD_ALIGN_PARAGRAPH.CENTER
    run = footer.add_run("DBI202 Group 3 · Audited release · 22 July 2026")
    run.font.name = "Arial"; run.font.size = Pt(8); run.font.color.rgb = RGBColor(98,125,152)
    doc.save(path)


def main() -> None:
    DIAGRAM_DIR.mkdir(parents=True, exist_ok=True)
    EDITABLE_DIR.mkdir(parents=True, exist_ok=True)
    PDF_DIR.mkdir(parents=True, exist_ok=True)
    register_pdf_fonts()
    erd = DIAGRAM_DIR / "erd.png"
    workflow = DIAGRAM_DIR / "rental-workflow.png"
    normalization = DIAGRAM_DIR / "normalization.png"
    draw_erd(erd)
    draw_workflow(workflow)
    draw_normalization(normalization)
    build_pdf(PDF_DIR / "FinalReport_Group3_Audited.pdf", erd, workflow, normalization)
    build_docx(EDITABLE_DIR / "FinalReport_Group3_Audited.docx", erd, workflow, normalization)
    print("Generated diagrams, audited PDF and editable DOCX.")


if __name__ == "__main__":
    main()
