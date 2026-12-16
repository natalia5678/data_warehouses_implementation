# ETL Verification Report: Marble Guest Request DW

**Scope:** ETL scripts in `etl_process_scripts/etl/` (source `MarbleGuestRequest` → warehouse `MarbleGuestRequestDW`).
**Method:** six-level verification from the *AI Guardrails* lecture. Levels 1–5 parse the scripts with SQLFluff (`tsql` dialect, `raw` templater) into an AST and never execute SQL. Level 6 runs the real ETL in the Docker containers `mssql-source-db` (1434) and `mssql-db` (1433).
**Run (from `etl_process_scripts/`):** `python3 -m verification_of_etl_scripts_correctness all`
**Statuses:** `[PASS]` exit 0, `[FAIL]` exit 1, `[REVIEW]` (needs a human) exit 2.

---

## 1. What each level checks and how

| Level | Question | How it works |
|---|---|---|
| **1. SQL syntax** | Does every script parse? | Every `.sql` file, plus SQL pulled out of `OPENQUERY(MARBLESRC, '…')` and static `EXEC(...)` strings, is parsed by SQLFluff. Each error is reported as file, line, column. Dynamic SQL that can't be rebuilt without running it is `[REVIEW]`. |
| **2. Schema** | Do the referenced tables, columns and types exist? | `catalog.py` builds a `(database, schema, table) → {column: type}` catalog from the source schema, `dw_creation_scripts/` (tables, views, flat tables) and the temp tables the ETL creates itself. `check.py` walks the AST and verifies table existence, alias-qualified columns, `UPDATE … SET` targets, `INSERT` column lists (count and type family), and index/constraint columns. |
| **3. Security** | Can a script do more than it should? | Allowed write targets per script (`TARGETS`). `DELETE`, `MERGE`, `GRANT`, `REVOKE`, `DENY` forbidden. `DROP` only on `#*` / `temp_*`. `TRUNCATE` only on `FLAT_TABLE`, `FLAT_TABLE2`, `BRIDGE_EMPLOYEE_HIERARCHY`. `OPENQUERY` and 4-part names only to `MARBLESRC`, `SELECT` only. `injection.py` flags `$(…)` sqlcmd substitutions and checks that dynamic SQL is built only from literals, `QUOTENAME()`, `CHAR(10)`, `CASE` and safe variables. |
| **4. Data-quality rules** | Are the warehouse rules respected? | Every dimension and fact load must have a `WHERE NOT EXISTS` anti-duplicate guard (re-running a period inserts nothing). SCD2 history is preserved: `UPDATE GUEST` touches only `IsCurrent`, `UPDATE EMPLOYEE` only `ValidTo` and `IsCurrent`, and nothing deletes, truncates or drops rows of those tables. |
| **5. Business rules** | Does the SQL implement the requirements? | The AST is compared with 24 documented rules in `rules.json` (B01–B24): check-out and request date windows, the 4 complaint categories, `LengthOfStayDays` and `ResponseTimeMinutes` formulas, SCD2 `AgeCategory` / `WorkExperience` thresholds, reporting-line propagation (`#LineChange`), bridge overlap and recursion, `TIME` / `DATE` calendars, `FLAT_TABLE` / `FLAT_TABLE2` mappings. |
| **6. Output correctness** | Does the ETL produce the right data? | Both databases are cleaned and small synthetic fixtures (csv versions `9001`, `9002`) are written. The ETL runs for Batch 1 (`--to 2024-12-31 --csv 9001`), Batch 2 (`--from 2025-01-01 --csv 9002`) and a Batch 2 replay. Fact, flat, SCD2 and bridge tables are compared with hand-computed expected results. The replay must add no rows. Fixtures are removed in `finally:`. |

---

## 2. Proof that the checks work (mutation tests)

Each static level was tested on a copy of `etl/` (`--etl-dir etl-copy`) with one deliberate defect. The level must report `[FAIL]` on it.

| Level | Defect injected in the copy | Expected result | Observed |
|---|---|---|---|
| 1 | Delete the closing `)` of the `INSERT INTO dbo.FLAT_TABLE (...)` column list in `load_flat_table.sql` | syntax `[FAIL]` with file:line:col | *(fill in)* |
| 2 | Rename `StayRequestVolumeCategory` to `StayRequestVolumeCategry` in `load_flat_table.sql` | unknown column `[FAIL]` | *(fill in)* |
| 3 | Replace `TRUNCATE TABLE dbo.FLAT_TABLE;` with `DELETE FROM dbo.FLAT_TABLE;` | forbidden `DELETE` `[FAIL]` | *(fill in)* |
| 4 | Remove `AND d.IsCurrent = 1` from `WHERE NOT EXISTS` in `load_guest_dimension.sql` | broken anti-duplicate guard `[FAIL]` | *(fill in)* |
| 5 | Remove `'equipment issue'` from the complaint category list in `load_stay_fact.sql` | rule violation `[FAIL]` | *(fill in)* |

---

## 3. Results on the original scripts

25 ETL files, 17 embedded SQL fragments, 42 SQL parts checked. Total: **PASS = 87, FAIL = 3, REVIEW = 8** (exit code 1).

| Level | PASS | FAIL | REVIEW | Summary |
|---|---|---|---|---|
| 1 Syntax | 1 | 0 | 7 | All 42 parts parse. 7 `EXEC` texts are built at run time. |
| 2 Schema | 1 | 0 | 0 | Tables, columns and mappings match the schema. |
| 3 Security | 1 | 1 | 1 | `$(SourcePassword)` pasted into SQL; one dynamic `EXEC` fragment to check. |
| 4 Data quality | 12 | 0 | 0 | 10 loads have anti-duplicate guards; both SCD2 `UPDATE`s touch only allowed columns. |
| 5 Business rules | 24 | 0 | 0 | B01–B24 all satisfied. |
| 6 Output | 48 | 2 | 0 | Batch 1: 13 PASS. Batch 2: 16 PASS, 1 FAIL. Replay: 19 PASS, 1 FAIL (the same defect). |

Level 6 details:

- **Batch 1** (3 stays, 4 requests): all checks PASS, including SCD2 history and the bridge.
- **Batch 2** (promotion of EMP0002, `#LineChange`, 5-year anniversary, guest aging, cross-year check-out): all PASS except `FLAT_TABLE2`.
- **Replay** of Batch 2: every table is identical (0 rows inserted in each fact, 0 new dimension versions), so the load is idempotent. The only FAIL is the `FLAT_TABLE2` defect again.

### Issues found

| # | Level | Location | Finding |
|---|---|---|---|
| 1 | 3 `[FAIL]` | `create_link_to_data_source.sql:17` | `$(SourcePassword)` is pasted directly into SQL by sqlcmd substitution. |
| 2 | 3 `[REVIEW]` | `create_nonclustered_indexes_facts.sql:40` | The source of the fragment appended to the `EXEC` text can't be proven safe. |
| 3 | 1 `[REVIEW]` ×7 | `create_nonclustered_indexes_facts.sql:49`, `delete_temporary_tables.sql:17` and `:23`, `disable_constraints_dimensions.sql:25`, `disable_constraints_facts.sql:25`, `enable_constraints_dimensions.sql:15`, `enable_constraints_facts.sql:15` | The `EXEC` text depends on run time, so it can't be parsed statically. |
| 4 | 6 `[FAIL]` ×2 | `FLAT_TABLE2`, request `REQ00000007` (stay `STAY0000004`, EMP0004, 2025-02-10) | `WorkExperience` is `between one and five years`; the expected value is `more than five years`. Seen in Batch 2 and again in the replay. All other columns match. |

For issue 4, the `EMPLOYEE` SCD2 check for EMP0004 (anniversaries at +1y and +5y) and the `GUEST_REQUEST` point-in-time check both pass. The difference appears only in the flat table (`dbo.FlatTable2` → `FLAT_TABLE2`).

---

## 4. Modifications after the checks

Each change below was made after the first run of the checks, and the relevant levels were rerun.

### 4.1 Issue 1: `$(SourcePassword)` in `create_link_to_data_source.sql` (Level 3 FAIL)

**Cause.** sqlcmd replaces `$(SourcePassword)` with the password as plain text inside the string literal `N'…'`. A password containing `'` would break the script or inject SQL.

**Change.** The orchestration no longer sends the password itself, but its UTF-16LE bytes as hex digits. The script decodes them into a T-SQL variable and passes the variable to `sp_addlinkedsrvlogin`. A hex string contains only `0-9a-f`, so it can't close the literal or carry SQL.

Orchestration (`(file)`, where the sqlcmd variables are built):

```python
# before
"-v", f"SourcePassword={source_password}",
# after
"-v", f"SourcePasswordHex={source_password.encode('utf-16-le').hex()}",
```

`create_link_to_data_source.sql`:

```sql
-- before
EXEC sp_addlinkedsrvlogin @rmtsrvname = N'MARBLESRC', @useself = N'False', @locallogin = NULL,
                          @rmtuser = N'$(SourceUser)', @rmtpassword = N'$(SourcePassword)';

-- after (the DECLARE is at the start of the same batch)
DECLARE @SourcePassword NVARCHAR(128) =
    CONVERT(NVARCHAR(128), CONVERT(VARBINARY(256), '$(SourcePasswordHex)', 2));
...
EXEC sp_addlinkedsrvlogin @rmtsrvname = N'MARBLESRC', @useself = N'False', @locallogin = NULL,
                          @rmtuser = N'$(SourceUser)', @rmtpassword = @SourcePassword;
```

The header comment of the script now lists `SourcePasswordHex` instead of `SourcePassword`.

**Confirmation.**

| Check | Command | Expected | Result |
|---|---|---|---|
| The finding is gone | `python3 -m verification_of_etl_scripts_correctness security` | no `[FAIL]` for `create_link_to_data_source.sql` | *(fill in)* |
| The link still works | `python3 -m verification_of_etl_scripts_correctness output` | `StaysInSource` / `RequestsInSource` show 3 / 4 in Batch 1 | *(fill in)* |

### 4.2 Issue 2: appended fragment in `create_nonclustered_indexes_facts.sql:40` (Level 3 REVIEW)

**Cause.** The dynamic `CREATE NONCLUSTERED INDEX` text appends `x.Columns` as it is, while the index and table names go through `QUOTENAME()`. The values come from the hard-coded `@Index` list in the same script, so nothing can be injected today. The checker can't prove it, because the value is a column reference.

**Change.** The column name is quoted too. This works because each of the 16 indexes has exactly one column. The generated SQL is the same except for the brackets.

```sql
-- before
N' (' + x.Columns + N')'
-- after
N' (' + QUOTENAME(x.Columns) + N')'
```

**Confirmation.**

| Check | Command | Expected | Result |
|---|---|---|---|
| The review is gone | `python3 -m verification_of_etl_scripts_correctness static` | no `[REVIEW]` for line 40 of `create_nonclustered_indexes_facts.sql`; Levels 1, 2, 4, 5 unchanged | *(fill in)* |
| The 16 indexes are still created | `python3 -m verification_of_etl_scripts_correctness output`, then `python orchestration/03_verify.py --checks constraints_and_indexes` | `[PASS]` | *(fill in)* |

If a `[REVIEW]` remains on this script, the cause is the variables `@StayOn` / `@RequestOn` (appended on the next line). They are built only from literals by `CASE`, so they can be documented as safe.

### 4.3 Issue 4: `FLAT_TABLE2` work experience (Level 6 FAIL ×2)

**Diagnosis.** Three queries on the warehouse after the failed run:

| Query | Result |
|---|---|
| `SELECT * FROM dbo.EMPLOYEE WHERE EmployeeID = 'EMP0004' ORDER BY ValidFrom;` | EMP0004 was accepted on the position on 2020-02-10. Id 6 `up to one year` (2020-02-10 to 2021-02-09); Id 7 `between one and five years` (2021-02-10 to 2025-02-09); Id 12 `more than five years` (2025-02-10 to 9999-12-31) |
| `SELECT * FROM dbo.GUEST_REQUEST WHERE RequestID = 'REQ00000007';` | The request is dated 2025-02-10. `Id_Employee` = 12, the version valid on the request date |
| `SELECT OBJECT_DEFINITION(OBJECT_ID('dbo.FlatTable2'));` | `WorkExperience` is not read from the version. It is recomputed from the full years between `DateOfAcceptance` and the request date, with `WHEN xp.Years <= 5 THEN 'between one and five years'`. |

**Cause.** The SCD2 dimension (rule B13) changes the label at exactly +5 years, so version 12 is `more than five years`. The fact points to that version correctly. For the request, the view computes 5 full years, and `5 <= 5` gives `between one and five years`. The view therefore showed the wrong label for every request in the sixth year of service. The physical table `dbo.FLAT_TABLE2` only copies the output of the view when the `flat` step runs, so it inherited the error. The expected value in the Level 6 fixture was correct.

**Change** (one operator, in the view definition `dbo.FlatTable2` in `dw_creation_scripts/without_partitions/05_*` and `with_partitions/05_*`, and applied to the warehouse with `CREATE OR ALTER VIEW`):

```sql
-- before
WHEN xp.Years <= 5 THEN 'between one and five years'
-- after
WHEN xp.Years <  5 THEN 'between one and five years'
```

The upper boundary of the view now matches the dimension. The lower boundary (`Years < 1`) already matched. The ETL scripts and the fixture are unchanged.

**Confirmation.**

| Check | Command | Expected | Result |
|---|---|---|---|
| The view is correct | `SELECT WorkExperience FROM dbo.FlatTable2 WHERE RequestID = 'REQ00000007'` | `more than five years` | *(fill in)* |
| The table is rebuilt | `python3 orchestration/02_ETL.py --steps flat`, then `SELECT WorkExperience FROM dbo.FLAT_TABLE2 WHERE RequestID = 'REQ00000007'` | `more than five years` | *(fill in)* |
| Level 6 | `python3 -m verification_of_etl_scripts_correctness output` | `FLAT_TABLE2` `[PASS]` in Batch 2 and in the replay | *(fill in)* |

### 4.4 Not changed

**Issue 3 (7 × `[REVIEW]`, Level 1): no change to the scripts.**

All seven scripts build `@sql` with `SELECT @sql += … FROM sys.tables / sys.indexes / …` and run it with `EXEC (@sql)`. The text exists only after the query has run on the live catalog, so Level 1 can't expand it. This is a limit of static parsing, not a defect. A `[REVIEW]` means that a person must check the SQL, and the check is recorded below. Level 3 reported nothing for these six `EXEC` calls; its only finding in this group is line 40 of the index script, fixed in 4.2.

| Script (review line) | Generated SQL | What limits it | Why it stays dynamic |
|---|---|---|---|
| `create_nonclustered_indexes_facts.sql` (:49) | `CREATE NONCLUSTERED INDEX […] ON dbo.[…] ([col])` with an optional `ON PS_MONTHLY_DATE (…)`, or `ALTER INDEX […] REBUILD` | A hard-coded list of 16 indexes. Names go through `QUOTENAME()`. The partition clause comes from `CASE` with literals. | Creates only what is missing and rebuilds only what is disabled (idempotent, works on both layouts). |
| `delete_temporary_tables.sql` (:17, :23) | `DROP TABLE […].[temp_…]`, `DROP FUNCTION […].[temp_…]` | Names come from the catalog, filtered with `LIKE 'temp[_]%'`, and are quoted. Nothing outside `temp_*` can be dropped. | It must remove leftovers of interrupted steps, whose names are not known in advance. |
| `disable_constraints_dimensions.sql`, `disable_constraints_facts.sql` (:25) | `ALTER TABLE … NOCHECK CONSTRAINT ALL`, `ALTER INDEX […] ON … DISABLE` | A fixed `IN (…)` table list. Indexes only if nonclustered rowstore, not a primary key, not a unique constraint, not already disabled. | It must disable whatever exists (nothing exists on the first run). The filter keeps clustered and primary-key indexes, so no table becomes unreadable. |
| `enable_constraints_dimensions.sql`, `enable_constraints_facts.sql` (:15) | `ALTER TABLE […].[…] WITH CHECK CHECK CONSTRAINT ALL` | A fixed `IN (…)` table list. | Could be static. Rewriting would reduce 7 reviews to 5 only, and the pair must stay symmetrical with the disable scripts. Changing working scripts only to silence the checker adds regression risk without improving correctness. |

**Evidence that the generated SQL is correct.**

| Evidence | Result |
|---|---|
| Level 6, Batch 1 and 2: the disable, enable, index and cleanup steps | all ran with `ok`, no errors |
| Level 6: cleanup step | 2 temporary tables dropped, `TemporaryTablesLeft = 0` |
| Level 6: replay of Batch 2 | `GUEST`, `EMPLOYEE`, `BRIDGE_EMPLOYEE_HIERARCHY`, `STAY_FACT`, `GUEST_REQUEST`, `FLAT_TABLE`, `FLAT_TABLE2` identical, so no real table was dropped or left disabled |
| `python orchestration/03_verify.py --checks constraints_and_indexes` after the `output` run: all indexes and foreign keys exist, nothing disabled, every constraint trusted | *(fill in)* |

*(Add any of issues 1, 2 or 4 that you decide not to fix, with the reason.)*

---

## 5. Final result

| Level | Before fixes | After fixes |
|---|---|---|
| 1 Syntax | PASS, 7 REVIEW | *(fill in)* |
| 2 Schema | PASS | *(fill in)* |
| 3 Security | 1 FAIL, 1 REVIEW | *(fill in)* |
| 4 Data quality | PASS | *(fill in)* |
| 5 Business rules | PASS | *(fill in)* |
| 6 Output | 2 FAIL (same defect) | *(fill in)* |

**Note:** Level 6 empties both databases. The full dataset is restored afterwards with `01_load_data_into_data_sources.py` and `02_ETL.py`.
