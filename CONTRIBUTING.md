# Contributing

This repository is an audited educational record. Changes should keep the report, SQL objects, test IDs and AI evidence consistent.

1. Do not rewrite or fabricate historical prompts, screenshots, dates, test output or contributor roles.
2. Put behavior changes in the SQL scripts and add a regression assertion in `tests/verify_database.sql`.
3. Run `scripts/verify-database.ps1 -ConfirmRebuild` on a reviewed SQL Server instance.
4. Regenerate documents with `scripts/generate_documentation.py` when object counts, rules or tests change.
5. Regenerate the personal audit evidence only from real `evidence/TEST_RESULTS.txt` output.
6. Update `evidence/SHA256SUMS.txt` last.

Do not commit `.bak`, `.mdf`, `.ldf`, Office lock files, credentials or real customer data.
