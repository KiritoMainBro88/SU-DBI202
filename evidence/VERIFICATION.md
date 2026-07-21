# Verification record

## Executed environment

- Date: `2026-07-22` (Asia/Saigon)
- Engine: Microsoft SQL Server 2022 Developer Edition
- Product version: `16.0.1000.6`
- Client: `sqlcmd`, Windows authentication
- Target database: `CosplayRentalDB`

## Executed sequence

```text
sqlcmd -S localhost -E -b -i database/CosplayRentalDB_Group3.sql
sqlcmd -S localhost -E -b -i database/CosplayRentalDB_SQL_Group3.sql
sqlcmd -S localhost -E -b -i tests/verify_database.sql
```

Result: **46 passed, 0 failed; exit code 0**.

The raw output is stored in [TEST_RESULTS.txt](TEST_RESULTS.txt). The PNG is a readable summary generated directly from that text; the TXT and SHA-256 manifest are the authoritative evidence.

## Visual/document checks

- Audited PDF: 26 A4 pages rendered to PNG and visually checked for overflow, clipping, broken Unicode and table splits.
- AI Audit evidence sheet: exported through Microsoft Excel to a 3-page preview and visually checked.
- Editable DOCX: exported through Microsoft Word to a 7-page preview and visually checked; it is a concise editable companion, while the PDF is the authoritative full report.
- Workbook integrity after update: 5 sheets and 9 embedded images; the original 8 conversation screenshots remain present.

## Safety note

The verification scripts rebuild project objects inside the database named `CosplayRentalDB`. They require the explicit `-ConfirmRebuild` switch so the target instance is reviewed first.
