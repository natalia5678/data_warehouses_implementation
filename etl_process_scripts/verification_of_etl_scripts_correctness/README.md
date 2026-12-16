# ETL Verification (Levels 1–6)

This package implements the six-level ETL verification methodology from the *AI Guardrails – Verification of generated ETL scripts correctness* lecture (Task 5 – Part II), adapted to the **Marble Guest Request** data warehouse (`MarbleGuestRequestDW`) on the pattern of the `john-book` reference project.

Levels 1–5 use [SQLFluff](https://sqlfluff.com/) (`tsql` dialect, `raw` templater) to parse every ETL script into an Abstract Syntax Tree (AST) without executing SQL. Level 6 executes the full ETL (`orchestration/02_ETL.py`) against the existing Docker SQL Server containers (`mssql-source-db` and `mssql-db`) on small synthetic boundary-case fixtures.

> Note: the Part I verification suite (`orchestration/03_verify.py` and `verification/check_*.sql`, which verifies the full generated dataset) remains untouched alongside this package.

## Getting started

Open a terminal in the repository root (`data_warehouses_implementation`). Python 3.10+ is required.

```powershell
python -m venv .venv
.\.venv\Scripts\pip install -r etl_process_scripts/verification_of_etl_scripts_correctness/requirements.txt
.\.venv\Scripts\python -m etl_process_scripts.verification_of_etl_scripts_correctness
```

Start Docker (`docker compose up -d`) before running `all` or `output` so Level 6 can reach `mssql-source-db` and `mssql-db`.

### CLI options

- `syntax`, `schema`, `security`, `data-quality`, `business`, `output` — run a single level.
- `technical` — run Levels 1–4.
- `static` — run Levels 1–5 without Docker.
- `all` (default) — run Levels 1–6.
- `--partitioned` — validate static checks against `dw_creation_scripts/with_partitions/`.
- `--etl-dir <path>` — run static checks against a copy of `etl_process_scripts/etl` (e.g. for mutation exercises).
- `--dw-container`, `--source-container`, `--sa-password` — override container names or `sa` password for Level 6 (defaults: `mssql-db`, `mssql-source-db`, `MSSQL_SA_PASSWORD`).

| Status | Meaning | Exit code |
|---|---|---|
| `[PASS]` | Check passed. | `0` (when no FAIL or REVIEW) |
| `[FAIL]` | Error found. | `1` (any FAIL) |
| `[REVIEW]` | Requires human review (e.g., runtime-assembled dynamic SQL). | `2` (no FAIL, ≥1 REVIEW) |

---

## Levels overview

### `level_1_sql_syntax_correctness/` — SQL Syntax Correctness
```powershell
.\.venv\Scripts\python -m etl_process_scripts.verification_of_etl_scripts_correctness syntax
```
Parses all `.sql` files in `etl_process_scripts/etl/` plus SQL fragments extracted from `OPENQUERY` and static `EXEC` strings with SQLFluff (`tsql`). Reports file, line, and column on any syntax error. Unexpandable runtime `EXEC` calls are flagged as `[REVIEW]`.

### `level_2_schema/` — Schema
```powershell
.\.venv\Scripts\python -m etl_process_scripts.verification_of_etl_scripts_correctness schema
.\.venv\Scripts\python -m etl_process_scripts.verification_of_etl_scripts_correctness schema --partitioned
```
- `catalog.py` builds `(database, schema, table) -> {column: type}` from `data_sources/MarbleGuestRequest_schema.sql`, `dw_creation_scripts/*/01_*`, `06_*`, both views in `05_*` (`dbo.FlatTable`, `dbo.FlatTable2`), plus temporary working tables (`CREATE TABLE`, `SELECT ... INTO`, and table variables) defined in `etl/*.sql`.
- `check.py` verifies table existence, alias-qualified column references, `UPDATE ... SET`, `INSERT` column lists/counts/type families, and index/constraint columns.

### `level_3_security/` — Security
```powershell
.\.venv\Scripts\python -m etl_process_scripts.verification_of_etl_scripts_correctness security
```
- `check.py` enforces per-script allowed write targets (`TARGETS`), forbids `DELETE`, `MERGE`, `GRANT`, `REVOKE`, `DENY`, restricts `DROP` to working objects (`#*`, `temp_*`), restricts `TRUNCATE` to `FLAT_TABLE` / `FLAT_TABLE2` and `BRIDGE_EMPLOYEE_HIERARCHY` rebuilds, restricts `OPENQUERY` and 4-part names to `MARBLESRC` (`SELECT` only), and restricts `EXEC` procedures.
- `injection.py` inspects raw `$(...)` `sqlcmd` substitutions (`$(SourcePassword)` is a `[FAIL]`) and checks that dynamic SQL passed to `EXEC` / `sp_executesql` is assembled only from literals, `+`, `QUOTENAME()`, `CHAR(10)`, `CASE` branches, and safe variables.

### `level_4_data_warehouse_data_quality_rules_compliance/` — Data Quality Rules
```powershell
.\.venv\Scripts\python -m etl_process_scripts.verification_of_etl_scripts_correctness data-quality
```
- Verifies `WHERE NOT EXISTS` anti-duplicate guards on every fact and dimension load (`STAY_FACT`, `GUEST_REQUEST`, `GUEST`, `EMPLOYEE`, `HOTEL_BRANCH`, `ROOM`, `STAY_PROFILE`, `DATE`, `TIME`, `JUNK`).
- Verifies SCD2 history preservation: `UPDATE` on `GUEST` touches only `IsCurrent`, `UPDATE` on `EMPLOYEE` touches only `ValidTo` and `IsCurrent`, and no `DELETE`/`TRUNCATE`/`DROP` removes rows from either SCD2 table.

### `level_5_compliance_with_business_requirements_and_assumptions/` — Business Rules
```powershell
.\.venv\Scripts\python -m etl_process_scripts.verification_of_etl_scripts_correctness business
```
Compares the parsed SQL AST against 24 documented Marble business rules in `rules.json` (`B01`–`B24`): check-out vs request date windows, 4 complaint categories, `LengthOfStayDays` and `ResponseTimeMinutes` formulas, SCD2 `AgeCategory` / `WorkExperience` thresholds, `#LineChange` reporting-line propagation, bridge overlap & recursion, `TIME`/`DATE` calendars, and `FLAT_TABLE` / `FLAT_TABLE2` view mappings.

### `level_6_output_correctness/` — Output Correctness
```powershell
.\.venv\Scripts\python -m etl_process_scripts.verification_of_etl_scripts_correctness output
```
Cleans `MarbleGuestRequest` and `MarbleGuestRequestDW` in the existing Docker containers, writes temporary CSV fixtures `9001` and `9002` (removed automatically in `finally:`), runs `02_ETL.py` for **Batch 1** (`--to 2024-12-31 --csv 9001`), **Batch 2** (`--from 2025-01-01 --csv 9002`), and a **Batch 2 replay**, and compares all fact, flat, SCD2, and bridge tables against hand-computed expected outputs.

> Note: Level 6 resets the data inside the existing `MarbleGuestRequest` and `MarbleGuestRequestDW` databases. To restore the full generated dataset afterward, re-run `01_load_data_into_data_sources.py` and `02_ETL.py`.

---

## Try it out (mutation checks)

Copy `etl_process_scripts/etl` to `etl-copy` in the repository root before each static exercise (delete `etl-copy` afterward):

1. **Level 1 (syntax):** Delete the closing `)` of the `INSERT INTO dbo.FLAT_TABLE (...)` column list in `etl-copy/load_flat_table.sql`, then run `syntax --etl-dir etl-copy`.
2. **Level 2 (schema):** Rename `StayRequestVolumeCategory` to `StayRequestVolumeCategry` in `etl-copy/load_flat_table.sql`, then run `schema --etl-dir etl-copy`.
3. **Level 3 (security):** Replace `TRUNCATE TABLE dbo.FLAT_TABLE;` with `DELETE FROM dbo.FLAT_TABLE;` in `etl-copy/load_flat_table.sql`, then run `security --etl-dir etl-copy`.
4. **Level 4 (data quality):** Remove `AND d.IsCurrent = 1` from `WHERE NOT EXISTS` in `etl-copy/load_guest_dimension.sql`, then run `data-quality --etl-dir etl-copy`.
5. **Level 5 (business rules):** Remove `'equipment issue'` from the complaint category list in `etl-copy/load_stay_fact.sql`, then run `business --etl-dir etl-copy`.
