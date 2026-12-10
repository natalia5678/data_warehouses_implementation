# ETL Process Development Documentation – Marble Guest Request Data Warehouse

Data Warehouses, Task 5 "ETL – Part I": how the ETL was developed, with the AI support used in each iteration.

Contents:

1. Environment and LLM model
2. Way of working with the AI
3. Course of the work
4. Decisions taken by the team
5. Additional verification (beyond the obligatory one)
6. Mistakes made by the AI and how they were found
7. Iterations: prompts, results, verification

---

## 1. Environment and LLM model

| Item | Value |
|---|---|
| LLM model | Claude Opus 5.5 (`claude-opus-5-5`, Anthropic), in all iterations |
| AI environment | iterations 1–9 (2026-11-26): VS Code with the Claude Code extension; iterations 10–22 (2026-12-09 … 2026-12-10): Claude desktop app, Code tab (Claude Code) |
| Operating system | Windows 10 Home, PowerShell and Git Bash |
| Runtime | Docker Desktop: SQL Server 2025 (`mcr.microsoft.com/mssql/server:2025-latest`) for the source database and for the warehouse, Cube (`cubejs/cube`) |
| ETL languages | Python 3 (standard library only) running T-SQL scripts with `sqlcmd` |
| Version control | Git, branch `etl_natala` (shared with the team on GitHub); each step of the plan is one commit |

The AI worked as a coding agent inside the repository: it read files, ran commands (Docker, `sqlcmd`, Python, Git) and wrote
the scripts. It had no access to the remote repository beyond what is described in the iterations; it never pushed.

## 2. Way of working with the AI

- **A rules file (`CLAUDE.md`).** Before any code was written, the AI wrote a project rules file together with the user (§7,
  iterations 1, 11, 12) and kept it up to date. It contains:
  - the Task 5 subtasks and the sources of truth (the Marble specification PDFs, the relational design's ETL mapping);
  - the requirement to follow the course sample project (john-book) as closely as possible;
  - the boundaries: the sample project is read-only, working Task 4 artefacts change only when necessary, the flat-table
    extended properties stay as they are;
  - the per-table ETL rules and the verification checklist.
- **A plan approved by the user.** The AI proposed a plan of 10 steps (sync, infrastructure and source snapshots, orchestrator
  and generated dimensions, simple dimensions, SCD2 dimensions and the bridge, constraint and index steps, facts, flat tables
  and README, verification, documentation). Open questions were put to the user as multiple-choice questions before the plan
  was approved (§4).
- **One step at a time, tested before commit.** Every step was run in Docker on the real generated data, on both warehouse
  layouts where relevant, with extra SQL checks. Only then did the AI show the full commit message. Nothing was committed
  without the user's approval ("Yes, commit"), and nothing was pushed.
- **A log of every iteration (`docs/ai_log.md`).** The AI appended the user's prompts verbatim, what it did and what it
  verified. Section 7 of this document is that log.
- **The user stays responsible.** Questions about the data and the design (how to treat requests dated before the hire date,
  how to split the data into snapshots, the open end of EMPLOYEE versions, when a stay enters the fact table) were decided by
  the user. Destructive actions (deleting a Docker volume, restarting Docker) were done or approved by the user.

## 3. Course of the work

The work had two phases.

**Phase 1 (iterations 1–9, 2026-11-26): a first ETL on the old laboratory dataset.**

- The AI started an ETL on a separate branch, using the earlier generator output of the laboratories (10 branches, 500
  employees, SCD2 change of EMP0011).
- During that work it turned out that the wrong instruction had been given: Task 4 ("Implementation") had to be finished
  first. The ETL branch was parked as `task5-etl`, and the AI fixed the Task 4 artefacts that failed when actually run.
- The parked ETL was later reused as a source of SQL ideas.

**Phase 2 (iterations 10–22, 2026-12-09 … 2026-12-10): the delivered ETL.**

- It starts on the team's branch `etl_natala`, with the current generated data (100 branches, 5,050 employees, 100,000 stays,
  159,517 requests; SCD2 change of EMP0101) and a teammate's start of the ETL infrastructure.
- The AI re-read the sample project, the Marble specification and both branches, rewrote `CLAUDE.md` and proposed the plan.
- The plan was implemented in steps 1–9, one commit each:

| Step | Commit | Content |
|---|---|---|
| 1 | `20580d7` | source snapshots `1.` / `2.` (dump and csv files), source container, source loader |
| 2 | `f5dfbc4` | `02_ETL.py`, linked server, extract of the csv files, TIME / DATE / JUNK |
| 3 | `7c0b4c7` | HOTEL_BRANCH, ROOM, STAY_PROFILE |
| 4 | `6e6874d` | GUEST and EMPLOYEE (SCD2), BRIDGE_EMPLOYEE_HIERARCHY |
| 5 | `1b690f5` | disable / create / enable steps for constraints and indexes |
| 6 | `c015eea` | STAY_FACT, GUEST_REQUEST |
| 7 | `93a1eaa` | flat tables, README of the ETL |
| 8 | `e5c90d4` | `03_verify.py`, seven check scripts, saved verification reports |
| 9 | (this commit) | ETLDocumentation, ETLProcessDocumentation |

## 4. Decisions taken by the team

| Question (asked by the AI) | Options | Decision |
|---|---|---|
| How to handle requests dated before the handling employee's hire date (a property of the generated data) | ETL fallback / fix the generator / both | **ETL fallback**: use the employee's nearest (earliest) version, as the sample does for its sellers (iteration 7, kept for the current data) |
| How to split the source data into the initial and the incremental load | date window only / numbered snapshots like the sample | **numbered snapshots** `1.` / `2.` of the dump and of `hotel_data.csv` (iteration 13) |
| Open end of an EMPLOYEE version | 2026-12-31 (example in the design) / 9999-12-31 (DDL default) | **9999-12-31** (iteration 13) |
| When does a stay that crosses the cutoff enter STAY_FACT | check-in window / check-out window | **check-out window**: a complete stay with its survey and final request counts (iteration 13) |
| How to verify | port of the sample's SQLFluff checks / SQL checks with a Python runner | **SQL checks + `03_verify.py`** (iteration 13) |
| Delete the old source Docker volume with a different password | delete / keep | **delete** (iteration 14) |
| Phase 1: Cube queries for Task 4 | JSON only / JSON + run check | **JSON + run check** (iteration 8) |
| Phase 1: what to do with the early ETL work | park it on a branch / delete it | **park it** (iteration 8) |

## 5. Additional verification (beyond the obligatory one)

The obligatory verification (subtask 4) is the run of `03_verify.py` after the initial and the incremental load on the
generated data (ETLDocumentation §9). In addition, the AI did these checks during development:

- **Snapshots.** The sorted INSERT lines of `1.` + `2.MarbleGuestRequest.sql` are identical to the combined dump;
  `2.hotel_employees.csv` equals the original file, and `1.` differs only by EMP0101's promotion row (iteration 13).
- **Source loader.** Loading a dump twice fails on a duplicate key and leaves the database unchanged; cleaning and reloading
  restarts the IDENTITY keys (iteration 14).
- **Generated dimensions.** DATE, TIME and JUNK compared row by row with the Task 4 samples `bulk/*.csv`. This comparison
  found that the vacation rule of the first version was wrong (iteration 15).
- **Simple dimensions.** Full EXCEPT comparison with the source through the linked server, and HOTEL_BRANCH equal to the csv in
  all columns (iteration 16).
- **SCD2 integrity queries** after each run: no gaps or overlaps, one current version per key, WorkExperience consistent with
  ValidFrom, no identical consecutive guest versions, bridge flags and paths (iteration 17). These later became
  `check_scd2_dimensions.sql` and `check_bridge.sql`.
- **Indexes and constraints** listed from the system views after the initial and the incremental run on both layouts: 25
  indexes and 16 foreign keys disabled during the load, everything enabled and trusted afterwards (iteration 18).
- **Facts.** Every fact row compared with the source in every key and measure. The number of nearest-version requests
  (105,295 + 11,778) equals the number of requests dated before the hire date found by the profiling (117,073)
  (iteration 19).
- **Flat tables.** EXCEPT in both directions against the views after each run on both layouts (iteration 20).
- **Idempotency.** Each period was run twice on both layouts; the second run inserted 0 rows in every table (iterations 15–21).
- **Negative test of the verification.** Two values were broken on purpose; `03_verify.py` reported 4 FAIL lines and an error,
  then passed again after the values were restored (iteration 21).
- **Cube.** The two KPI queries of the Cube Playground were run on the ETL-loaded warehouse. Their results equal an
  independent SQL computation of the MoM measures on the flat tables (iteration 22).

## 6. Mistakes made by the AI and how they were found

Using AI did not make the work error-free. These problems were caused by the AI and found by running and checking the result,
or by comparing with the sample:

- **Phase 1:**
  - A regular-expression edit of the DDL also turned foreign-key columns into IDENTITY columns; it was reverted and redone
    table by table (iteration 3).
  - A comment edit inserted a newline into a SQL comment and broke a `:setvar` (iteration 8).
  - A rewrite of DATE.csv left mixed line endings (iteration 8).
  - A dead INSERT block in the bridge script could never match and was removed (iteration 7).
- **Source dumps.** The first snapshot dump was one batch of 65 MB, and the load was killed when drive C: ran out of space.
  Comparing with the sample (one `GO` per table) led to batches of 10,000 rows (iteration 14).
- **DATE vacation rule.** The rule reused from Phase 1 ("January–February") differed from the Task 4 sample. Found by the
  row-by-row comparison with `bulk/DATE.csv` and corrected (iteration 15).
- **SCD1 overwrite.** The Phase 1 scripts overwrote changed attributes of simple dimensions. This contradicts the sample and the
  design, so they were changed to insert-only (iteration 16).
- **Error codes and report metrics.** Two THROW codes collided (HOTEL_BRANCH and the extract), and an EMPLOYEE report counted
  newly inserted rows as updated ones. Both were found while reading the test output (iterations 16–17).
- **Bridge.**
  - The rule taken over from Task 4 would have stopped the ETL for 715 stints that start before their boss's first stint.
  - The closure could produce duplicate pairs.
  - Both were found by checking the data before the run (iteration 17).
- **Documentation draft.** Two statements of the first draft of ETLDocumentation were not true for the code (the JUNK step's
  behaviour, an assumed cause of a data issue) and were corrected before the PDF was made (iteration 22).

## 7. Iterations: prompts, results, verification

Every iteration lists the user's prompt(s) verbatim (typing errors included), what the AI did, and the verification. In
iterations 1–9 the names and numbers refer to the old laboratory dataset (EMP0011, 500 employees …); from iteration 10 on they
refer to the current data.

### Iteration 1 – 2026-11-26 – project rules (CLAUDE.md)

**Prompt (user):**
> alright in task5Instuction.pdf you have exactly listed what we have to implement
> before you start coding anything help me create claude.md file
> things that you have to have in mind are
> - follow task5 instruction
> - always base on documentation attached to this prompt we are creating datawarehouse for marble hotel
> - also we have sample project on which you should base regarding implementation and structure which is in this gitlab repo https://git.pg.edu.pl/terzawad/john-book
> if you cannot see it let me now i can download the data

**Attached documents:**
- Task5 Instruction.pdf
- relational schema.pdf
- semantic layer.pdf
- Requirements specification for guest request system.pdf
- Specification of business processes in Marble Hotels.pdf

**Clarifications given by the user during the iteration:**
- The GitLab repo requires a login, so the user downloaded it locally and gave its path.
- The source data generator lives in a separate local folder.
- Both external folders are read-only, and no other folders may be accessed.
- Runtime: Docker, as in john-book.
- Initial and incremental runs are separated by a date window: up to 2024-12-31, then from 2025-01-01.

**What AI did:**
- Read the sample project (john-book) and the source data generator in read-only mode, and summarised:
  - the runner architecture
  - the SCD2 pattern
  - the source file formats
  - the T1/T2 split
  - data issues
- Wrote `CLAUDE.md`, which holds the project rules, architecture, per-table ETL rules, run procedure and verification checklist.

**Additional verification:**
- CLAUDE.md was checked against Task 5 subtasks 1–5 and the relational design's §3 ETL mapping.
- Data issues found in the source were recorded in CLAUDE.md §4, including:
  - EMP0011 is the only SCD2 change.
  - 175 T1 employees have hire dates after the cutoff.

---

### Iteration 2 – 2026-11-26 – git handling + design decisions

**Prompt (user):**
> do not push that ai log to git leave it for me also do not push that claude.md
> right know i ahve no idea how to answeer your q1 and q2

**What AI did:**
- Added `CLAUDE.md` and `docs/ai_log.md` to `.git/info/exclude`, a local-only ignore list, and checked `git status`.
- Q1 (surrogate keys): checked john-book's DDL, which uses `INT IDENTITY(1,1)` for every key. Decided to do the same.
- Q2 (WorkExperience): checked john-book's `load_seller_dimension.sql`, where WorkExperience is computed as of the sale day and is a tracked SCD2 attribute. Decided to make it an SCD2 attribute: a new version starts at the 1-year and 5-year anniversaries of DateOfAcceptance.
- Updated CLAUDE.md §3 and §6.

**Additional verification:** grep over the john-book DDL and the seller ETL script to confirm both patterns.

---

### Iteration 3 – 2026-11-26 – infrastructure + Python runner (branch feature/infra-runner)

**Prompt (user):**
> okay start doing that but remember to create seperate branch, so nothing on main, create branch called bartek and form that branch create branches for features and merge them to bartek if they work not to main okay ?

**What AI did:**
- Created branch `bartek` from main, and `feature/infra-runner` from `bartek`.
- DDL, both variants: surrogate keys of dimensions and facts became `INT IDENTITY(1,1)`. DATE (YYYYMMDD) and TIME (hour) keep their natural keys. Added `KEEPIDENTITY` to the demo bulk loads.
- `docker-compose.yml`, following john-book:
  - `mssql-db` for the DW and `mssql-source-db` for the source, plus cube.
  - The generator folder is mounted read-only at `/dw_data/sources`.
- `etl_process_scripts/` with the john-book structure:
  - `orchestration/utils/utils.py`: runs sqlcmd through docker exec.
  - Orchestration scripts: `00_clean_data_warehouse.py`, `01_load_data_into_data_sources.py`, `02_ETL.py` (link and cleanup steps for now), `create_data_warehouse.py`.
  - The source database's create, load and clean SQL scripts.
  - The linked server MARBLESRC, `delete_temporary_tables.sql` and a README.
- Source load: GuestID and BranchID are set explicitly from the line number of each file, using IDENTITY_INSERT. This keeps them consistent with STAY.FK_GuestID and ROOM.FK_BranchID.

**Issues found and fixed by AI during the iteration:**
- The first regex edit of the DDL also turned FK columns in the fact and bridge tables into IDENTITY. It was reverted and redone per table.
- `LineNo` is a reserved word in T-SQL, so the column was renamed to `RowNo`.

**Additional verification:** `--help` / `--list-steps` smoke tests of all Python scripts and the container path mapping. The Docker end-to-end test is pending: Docker Desktop was not running.

**Iteration 3 – continued after the user started Docker ("i turn docker on"):**
- Ran end to end:
  - `docker compose up -d`
  - `create_data_warehouse.py`, both variants
  - `01_load_data_into_data_sources.py`
  - `02_ETL.py` (link + cleanup)
  - `00_clean_data_warehouse.py`
  - `clean_datasources.py`
- Source row counts equal the line counts of the generated files: BRANCH 10, EMPLOYEE 500, GUEST 25000, ROOM 1600, STAY 10001, REQUEST 15849, SURVEY 10001.
- Additional verification:
  - GuestID 1 and 25000 and BranchID 10 match the first and last lines of guest.bulk / branch.bulk.
  - No STAY row points to a missing guest.
  - A second load without `--reload` is refused with a clear message.
  - The linked server sees 10001 stays and 15849 requests.
  - The DW has exactly 8 IDENTITY columns.
- Found and fixed a bug that was already in the repo: `with_partitions/06_0_flat_table.sql` failed (Msg 35316, CCI not partition-aligned after SELECT INTO). It now builds a partitioned clustered index first, then a CCI with DROP_EXISTING.
- Committed on `feature/infra-runner` and merged into `bartek` (no push).

---

### Iteration 4 – 2026-11-26 – git attribution

**Prompt (user):**
> wait, before you go, do not show yourself as co author on github changes and do not mention in commit messagees that claude was used

**What AI did:**
- Amended the unpushed commit on `feature/infra-runner` to remove the `Co-Authored-By` trailer, and rebuilt the `bartek` merge.
- Checked that no commit message mentions Claude.
- Added the rule to CLAUDE.md.

---

### Iteration 5 – 2026-11-26 – generated dimensions (branch feature/generated-dimensions)

**Prompt (user):** > go on

**What AI did:**
- Added `create_load_time_dimension.sql`, `create_load_date_dimension.sql` and `create_load_junk_dimension.sql`, and registered them in 02_ETL.py.
- DATE:
  - Covers whole years of the dates used by the stays and requests in the window. Id_Date is YYYYMMDD.
  - Holidays come only from the design's allowed list; Easter uses the Meeus algorithm.
  - WorkingDay is 'weekend' on Saturday, Sunday and public holidays, the same convention as bulk/DATE.csv.
  - Vacation: winter holiday in Jan–Feb, summer holiday in Jul–Aug (the john-book convention).
- Partition function: monthly boundaries 2023-01..2027-01. The old ones started in 2025, while the data starts in 2023.

**Decisions to confirm or document:**
- Christmas Eve (a public holiday in Poland since 2025) is not in the allowed Holiday list, so it is not marked.
- Easter Monday and 26 Dec are labelled 'Easter' and 'Christmas'.

**Verification:**
- Initial run (`--to 2024-12-31`): TIME 24, DATE 1096 days (2023–2025; 2025 is included because T1 checkouts and resolutions reach Jan 2025), JUNK 12.
- A rerun and the incremental run (`--from 2025-01-01`) added 0 rows (idempotent).
- Additional verification: every one of the 1096 DATE rows was compared with an independent Python calculation (datetime + Easter). 0 mismatches.
- Every category in the source exists in JUNK.
- Merged into `bartek`.

---

### Iteration 6 – 2026-11-26 – simple dimensions (branch feature/simple-dimensions)

**Prompt (user):** > go on (and, after an interruption, "Continue from where you left off.")

**What AI did:**
- Extract step: loads the two CSV "sheets" into `temp_CsvBranch` and `temp_CsvEmployee`, as raw text first and then typed with TRY_CONVERT.
  - Validates: numbers and dates, the allowed Role and Education values, unique BranchID, FK_BranchID present, Boss references.
  - Reports employees with several rows (EMP0011).
- HOTEL_BRANCH: source BRANCH joined with the CSV on BranchID. Stops if a branch is missing from either source or the names differ. Changes overwrite (SCD1).
- ROOM: all rooms, SCD1.
- STAY_PROFILE: stays checked in during the window, plus the stays of requests logged in the window.

**Issue found and fixed by AI:** STAY_PROFILE took 18.5 s because the filter ran across the linked server. It was moved into OPENQUERY, so it runs on the source server: 0.4 s.

**Verification:**
- Initial run: branches 10, rooms 1600, stay profiles 8004.
- Rerun: 0 new rows.
- Incremental run: +1997 stay profiles, 10001 in total (= source STAY).
- Rerun: 0.
- Additional verification:
  - EXCEPT comparison of DW vs source for ROOM, STAY_PROFILE and branch names: 0 differences.
  - SCD1 test: changed R00001 to Superior in the source container. The ETL updated 1 row; the source was then reloaded and resynced.
  - Error-path test: a branch name mismatch stopped the ETL with Msg 50037.
- Merged into `bartek`.

---

### Iteration 7 – 2026-11-26 – SCD2 dimensions (branch feature/scd2-dimensions)

**Prompt (user):** > go on

**Data profiling done by AI before coding:**
- 11,473 of 15,849 requests are dated before the handling employee's DateOfAcceptance. This is a generator bug: hire dates are relative to the day the script ran.
- 216 employees accepted after the cutoff handle T1 requests.
- EMP0011 has 0 requests after the promotion.
- Names in the source EMPLOYEE table are identical to the CSV.
- No NULL resolution times, and no stays without a survey.

**Question asked to the user (AskUserQuestion):** how to handle requests dated before the hire date. The options were an ETL fallback, fixing the generator, or both. **User chose: ETL fallback (recommended)**, i.e. use the earliest employee version, as in john-book.

**What AI did:**
- `load_guest_dimension.sql`: SCD2 with IsCurrent. A changed current row is closed and a new row inserted. The age band is computed as of the reference date.
- `load_employee_dimension.sql`: SCD2 with ValidFrom/ValidTo/IsCurrent.
  - Versions come from CSV stints × WorkExperience anniversaries.
  - The validity chain is recomputed each run; open versions end on 2026-12-31.
  - Every employee gets a first version even if it starts after the reference date.
- `load_employee_hierarchy_bridge.sql`: EMPLOYEE_SUPERVISOR_STAGE plus a version-level bridge built by recursive closure.
- Removed one dead INSERT block that AI itself had written in the bridge script (it could never match).

**Verification:**
- Initial run:
  - GUEST: 25,000 rows.
  - EMPLOYEE: 552 versions for 500 employees.
  - Bridge: 1,560 rows, max depth 2.
- Rerun: 0 changes.
- Incremental run:
  - +523 guest versions (age band changes).
  - +51 employee versions: 50 experience anniversaries plus the EMP0011 promotion.
  - Bridge: 1,699 rows.
- Rerun: 0 changes.
- Additional verification (SQL checks, all 0):
  - one current row per business key
  - no validity gaps or overlaps
  - current rows are open-ended
  - guest versions differ only by age band
  - every version has a depth-0 bridge row
  - only Head Managers are top
  - every non-HM version reaches a top manager
- EMP0011 history inspected manually: 3 versions (Receptionist ×2 by experience, then Head Manager from 2025-01-02). The subordinates' versions point to the correct EMP0011 version by date.
- Merged into `bartek`.

---

### Iteration 8 – 2026-11-26 – wrong instruction: switch back to Task 4 (Implementation)

**Prompt (user):**
> damn there is a problem - i sent you wrong instruction, this is instruction number 4 and i sent you instruction number 5 which is next step, for now we should only have implemented things from instruction 4, compare what he have now with intruction 4

(The new instruction PDF "Data Warehouses: Implementation" was attached.)

**Follow-up prompts during planning:**
> so that means that all work for task 4 is already implemented by natalia?
> explain that park it in detail to me i do not understand

**Answers chosen by the user (AskUserQuestion):**
- Cube queries: "JSON + run check".
- ETL work: "Yes, park it", after AI explained branches with a before/after diagram.

**What AI did:**
- Compared `main` against the Task 4 subtasks. All artefacts existed, but nothing beyond table creation had ever been run.
- Parked the ETL: created branch `task5-etl` from `bartek`, and reset `bartek` to `main` (local only, nothing pushed).
- `feature/task4-env`: docker-compose (SQL Server + Cube) and `dw_creation_scripts/create_data_warehouse.py`.
- `feature/task4-fixes`, fixing bugs found by actually running the scripts:
  1. The bulk load read `/var/opt/mssql/bulk`, which did not exist (Msg 4860). It now reads `/dw_data/bulk`, mounted by compose.
  2. The CSV line endings differed between the git blob (CRLF) and the working copy. Added `.gitattributes` (`bulk/*.csv -text`).
  3. DATE.csv lacked 2026-06-11, 06-12 and 06-16, which GUEST_REQUEST uses, so creating FK_REQ_REQDATE failed (Msg 547). Added the 3 rows.
  4. The partitioned flat tables' CCI was not partition-aligned (Msg 35316). Fixed.
- `feature/cube-queries`:
  - 11 requirement queries plus 2 KPI MoM queries as Cube JSON, `run_queries.py`, saved results, and READMEs.
  - Fixed the Cube AVG measures over INT columns, which were truncated (8.33 → 8). They now use `1.0 * column`.
  - Fixed `queries/00_queries.sql` Q9: `gr.Role` → `e.Role`. The whole file had failed to compile.

**Issues caused and fixed by AI during the iteration:**
- A comment edit inserted a real newline into a SQL comment, which broke `:setvar` ("BulkPath not defined"). Fixed.
- A first DATE.csv rewrite left mixed line endings and unsorted rows. Rewritten.

**Verification:**
- Both variants build end to end with the sample data.
- Row counts equal the CSVs; 16 FKs and 6 CHECKs are trusted.
- Facts and flat tables land in the May/June 2026 partitions.
- The views and flat tables have the same counts as the facts.
- The bridge computed by the recursive CTE equals `bulk/BRIDGE_EMPLOYEE_HIERARCHY.csv`.
- Cube meta: 4 cubes, no errors. 13/13 queries return rows on both variants.
- Additional verification:
  - MoM measures checked by hand: May 25.4 min, June 41 min, improvement −61.4 %.
  - Fan-out for Q9: naive join counts Receptionist as 3 rows / avg 8.0; de-duplicated SQL and Cube both give 2 stays / 7.5.
  - The SQL file's Q7 equals Cube's Q7 (8.333).
- Merged into `bartek`.

---

### Iteration 9 – 2026-11-26 – push

**Prompts (user):**
> okay explain to me where is main branch
> okay so if i push bartek branch to remote it does not affect natalias work at all
> it is github not gitlab right
> okay so push bartek to remote , also you can push the documentation pdf in docs folder but no claude files and no ai log

**What AI did:**
- Explained the Git Graph (main = f9ce8a1, bartek, task5-etl).
- Corrected its own earlier mistake: the remote is GitHub, not GitLab (checked with `git remote -v`).
- Committed the 5 PDFs from `docs/` via `feature/docs`, merged into `bartek`, and pushed `bartek` (a new remote branch).
- Checked that no CLAUDE.md or ai_log is in the tree and no commit mentions AI.
- `origin/main` was unchanged after the push.

---

### Iteration 10 – 2026-12-09 – Task 5 restart: reading the project, the sample and the docs

**Prompt (user):**
> okay before we start, here is info were you can find what
> in folder data_warehouses_implementation you have github repo with our project,
> in johnpork folder you can find repo with sample project on which we should base,
> it is a good practise to base on it as much as it is possible regarding project structure, methods used, implementation techniques,
> In PDF's you can find in DataWarehouses there is documentation of our project, process requirements, data sources specification and data warehouse specification (which we are trying to build). Do not change anything yet, go through those files  thoroughly as it is very important you know what we are working with

**Environment:** Claude desktop app (Code tab), Windows 10 Home. Model: Claude Opus 5.5 (`claude-opus-5-5`).

**What AI did (read only, nothing changed):**
- Read the Task 5 instruction and the john-book sample: Python orchestration (sqlcmd via docker exec), linked server, `temp_` tables, SCD2 loads, fact load with expected-vs-inserted check, flat table rebuild, 6-level verification.
- Found that the PDFs at the top of the DataWarehouses folder are the john-book (Bookstore) documents; read the Marble specification from the `bartek` branch (`docs/`).
- Read all branches of our repo: `etl_natala` (current, Natalia's start of the ETL and the real data) and `task5-etl` (earlier ETL for the old lab dataset).
- Profiled the source data: 100 branches, 5,050 employees, 100k stays, 159,517 requests; the only SCD2 change is EMP0101 (Receptionist → Head Manager, 2025-01-02).
- Reported problems in `etl_natala`: the loader expects T1/T2 folders that do not exist, `@droptemp` declared twice, no source container in docker-compose, CLAUDE.md out of date.

---

### Iteration 11 – 2026-12-09 – project documentation folder + CLAUDE.md rewrite

**Prompt (user):**
> okay i added our projects description in marble_documentation READ IT
> I want you to work on etl_natala branch  not on barteketl branch, you can reuse my branch but keep in mind that crucial is that our project is inline with that johnbook example,
> having that in mind update claude.md

**What AI did:**
- Read the four PDFs in `marble_documentation/`; their text is identical to the copies on the `bartek` branch.
- Profiled the current data for the facts CLAUDE.md needs: 117,073 requests dated before the handler's DateOfAcceptance, 2,162 employees hired after 2024-12-31, hierarchy depth 2, EMP0101 had 7 subordinates and branch 1 has two Head Managers after the promotion, 362 stays cross the cutoff.
- Rewrote `CLAUDE.md`: current task = Task 5 on `etl_natala`; `task5-etl` only as a reuse source; john-book alignment as the main rule (folder and step names, pipeline table, T-SQL and Python conventions); sources of truth point to `marble_documentation/`; data facts updated from EMP0011/lab data to EMP0101/current data; list of known problems and open decisions.

**Additional verification:** text diff of the new PDFs against the earlier copies (identical); Python profiling of `data_sources/` (counts quoted above).

---

### Iteration 12 – 2026-12-09 – extra project rules

**Prompt (user):**
> Also, another rules, If something was already implemented for task4 and it works do not change that if not necessary,  one thing that our tutor did not like about our solution for task4 was something regarding extended properties in flat tables , do not change that for know if not necessary
> another rule under no circumsntances change example johnpork code and not push to that repo !!!

**What AI did:**
- Added three rules to `CLAUDE.md` §3 (Boundaries):
  - the john-book sample (`johnpork/`) is read-only under all circumstances: no edits, no git operations that change it, no running tools that write into it;
  - working Task 4 artefacts are changed only when the ETL needs it, and only after asking;
  - the flat-table extended properties criticised by the tutor stay unchanged for now unless necessary.

**Additional verification:** none (documentation change only).

---

### Iteration 13 – 2026-12-09 – implementation plan + step 1 (infrastructure, source snapshots)

**Prompt (user):**
> now prepare plan of task 5 implementation  (ETL-Part1) which you can find in DataWarehouses folder

**Questions asked to the user (AskUserQuestion) and answers:**
- Source split → **numbered files like john-book** (`1.`/`2.` dump and CSV pair).
- Open EMPLOYEE ValidTo → **9999-12-31** (DDL default).
- Stays crossing the cutoff → **load a stay in the window of its check-out** (final request counts).
- Verification → **SQL checks + 03_verify.py** (no SQLFluff port).

**What AI did:**
- Wrote the plan (steps 0–9: sync, infrastructure, 02_ETL.py + generated dimensions, simple dimensions, SCD2 + bridge, constraint/index steps, facts, flat tables + README, verification, documentation); the user approved it.
- Step 0: `git fetch` – local `etl_natala` equals `origin/etl_natala` (ff95cd2).
- Step 1 (not committed yet):
  - removed the stray ignored `etl_process_scripts/` folder (only a `__pycache__` file) and renamed `etl_processing/` → `etl_process_scripts/` with `git mv`; updated `utils.py` (paths, removed the unused T1/T2 `snapshots()` helper);
  - `docker-compose.yml`: added `mssql-source-db` (port 1434, own volume) and the `data_sources` / `etl_process_scripts` mounts, copied from john-book;
  - `data_sources/split_snapshots.py`: writes `1.`/`2.MarbleGuestRequest.sql` and `1.`/`2.hotel_*.csv`, reusing `generate_inserts.py`;
  - `load_data_into_datasources/load_database_marble_guest_request.sql` (john-book `:r` + one transaction pattern) and a rewritten `01_load_data_into_data_sources.py` taking dump file names;
  - renamed `clean_db_marble.sql` → `clean_database_marble_guest_request.sql`; removed the duplicate `DECLARE @droptemp` in `clean_data_warehouse_data.sql`.

**Verification:**
- Snapshot 1: BRANCH 100, EMPLOYEE 5,050, GUEST 20,000, ROOM 14,200, STAY 80,000, REQUEST 127,232, SURVEY 79,638; snapshot 2: STAY 20,000, REQUEST 32,285, SURVEY 20,362. The script checks that snapshot 1 references only its own stays.
- Additional: the sorted INSERT lines of 1 + 2 are identical to the combined `MarbleGuestRequest.sql`; `2.hotel_employees.csv` equals the original CSV; `1.` differs only by EMP0101's Head Manager row.
- `docker compose config` lists the 3 services; `--help` smoke tests of the Python scripts; container path mapping checked. The Docker load test is pending (Docker Desktop was not running).

---

### Iteration 14 – 2026-12-10 – Docker test of step 1

**Prompts (user):**
> Docker is on

> (screenshot of the Docker Desktop dialog "Lingering processes detected")

> alright docker on go on with plan

**What AI did / problems found:**
- The old source volume from the earlier task5-etl tests had a different sa password; after the user agreed it was deleted and a fresh `mssql-source-db` started.
- The first load of `1.MarbleGuestRequest.sql` was killed (exit 137) while drive C: ran out of space; the user freed space and restarted Docker Desktop (advised to use "Stop processes" on the stuck instance).
- Cause found by comparing with the sample: john-book's dumps end each table with `go` (~10k lines per batch), ours was one 65 MB batch of 330k statements. `split_snapshots.py` now writes `go` every 10,000 rows and after each table; the load is still one transaction per file (IMPLICIT_TRANSACTIONS spans batches).

**Verification:**
- `01_… 1.MarbleGuestRequest.sql` (23 s): BRANCH 100, EMPLOYEE 5,050, GUEST 20,000, ROOM 14,200, STAY 80,000, REQUEST 127,232, SURVEY 79,638 = split counts.
- `01_… 2.MarbleGuestRequest.sql` (6 s): STAY 100,000, REQUEST 159,517, SURVEY 100,000 = full data. Loading 2 again fails on a duplicate key and leaves the counts unchanged (`@@TRANCOUNT` 0).
- `clean_datasources.py` empties all 7 tables; after reloading 1 the IDENTITY keys start at 1 again (BranchID 1–100, GuestID 1–20,000).
- `00_clean_data_warehouse.py`: all 11 DW tables empty, a dummy `temp_Test` table dropped, the bridge FKs (added for the test) recreated enabled and trusted, TIME identity back to 0, DATE to 1.

---

### Iteration 15 – 2026-12-10 – step 1 commit, step 2 (02_ETL.py, extract, TIME/DATE/JUNK)

**Prompt (user):**
> yes   (approval of the step 1 commit message; the earlier instruction "go on with plan" continues)

**What AI did:**
- Committed step 1 (`20580d7`).
- `orchestration/02_ETL.py`: copy of the sample's orchestrator (STEPS dict, groups, `--from/--to`, `--steps/--skip`, `--keep_temporary_tables`, `--force-reference`, `--list-steps`, reference dimensions skipped when complete); `--csv N` replaces the sample's `--ceo N` and picks `N.hotel_branches.csv` + `N.hotel_employees.csv`.
- `etl/create_link_to_data_source.sql` and `etl/delete_temporary_tables.sql` reused from the task5-etl branch (both mirror the sample).
- `etl/create_load_temporary_tables_from_data_sources.sql` from task5-etl, changed to the numbered LF files and with a new check (two rows of one employee with the same acceptance date).
- `etl/create_load_time_dimension.sql`, `create_load_date_dimension.sql`, `create_load_junk_dimension.sql` adapted to our DDL (IDENTITY keys instead of the YYYYMMDD smart key; rows inserted in order, looked up by `[Hour]` / `[Date]`). Source filters run on the source inside OPENQUERY.
- Found by comparing with the Task 4 sample `bulk/DATE.csv`: Vacation there follows Polish school holidays (winter 23 Dec–6 Jan and 15 Jan–end of February, summer July–August), not "January–February" as in the old script; the DATE script now follows the sample.

**Verification:**
- Initial run `--to 2024-12-31 --csv 1`: link sees 80,000 stays / 127,232 requests; extract 100 branches, 5,050 employees; TIME 24, DATE 1,096 (2023-01-01..2025-12-31), JUNK 12, no unknown source category.
- Additional: the generated DATE (all 1,096 rows, all columns), TIME and JUNK are identical to `bulk/DATE.csv`, `bulk/TIME.csv`, `bulk/JUNK.csv`; Id_Date follows the calendar without gaps.
- Rerun of the same window: TIME / DATE / JUNK reported complete and skipped; with `--force-reference` they add 0 rows.
- Incremental run after loading `2.MarbleGuestRequest.sql`, `--from 2025-01-01 --csv 2`: link sees 100,000 / 159,517; extract 5,051 employee rows, EMP0101 listed with 2 rows (the SCD2 change); cleanup dropped the 2 temp_ tables.
- Argument errors checked: unknown csv version, `--from` > `--to`, empty step list, unknown step.

---

### Iteration 16 – 2026-12-10 – step 2 commit, step 3 (simple dimensions)

**Prompt (user):**
> Yes, commit

**What AI did:**
- Committed step 2 (`f5dfbc4`).
- `etl/load_hotel_branch_dimension.sql`, `load_room_dimension.sql`, `load_stay_profile_dimension.sql`, based on the task5-etl scripts but changed to the sample's `load_author_dimension.sql` pattern: insert-only with `WHERE NOT EXISTS` on the business key, one transaction, a "rows inserted" report. task5-etl overwrote changed attributes (SCD1); the design keeps no history for these dimensions and the sample never updates such rows, so differing source rows are now only reported.
- STAY_PROFILE takes the stays checked in OR checked out in the period plus the stays of the period's requests (task5-etl had no check-out condition; STAY_FACT loads by check-out, so a custom window could otherwise miss a profile). The filter runs on the source in OPENQUERY.
- HOTEL_BRANCH joins BRANCH (linked server) with `temp_CsvBranch` and stops when a branch is missing in one source or the names differ.
- Registered the three steps in `02_ETL.py`.

**Verification:**
- Fresh run (source = snapshot 1, empty DW), `--to 2024-12-31 --csv 1`: HOTEL_BRANCH 100, ROOM 14,200, STAY_PROFILE 80,000; rerun inserts 0.
- After `2.MarbleGuestRequest.sql`, `--from 2025-01-01 --csv 2`: 20,362 stays in the period (20,000 new + 362 crossing the cutoff, already loaded) → 20,000 inserted, total 100,000; rerun inserts 0.
- Additional: full comparison with the source through MARBLESRC – 0 missing / extra / differing branches, rooms and stay profiles, no duplicate business keys; HOTEL_BRANCH equals `2.hotel_branches.csv` in all 100 rows and all columns.

---

### Iteration 17 – 2026-12-10 – step 3 commit, step 4 (SCD2 GUEST / EMPLOYEE, hierarchy bridge)

**Prompt (user):**
> Yes, commit

**What AI did:**
- Committed step 3 (`7c0b4c7`).
- `etl/load_guest_dimension.sql` (from task5-etl): SCD2 with IsCurrent only; AgeCategoryGuest as of the reference date @Ref = min(ToDate, newest source date); a changed current row gets IsCurrent = 0 and a new row is inserted. The newest source date is read with OPENQUERY.
- `etl/load_employee_dimension.sql` (from task5-etl): versions = csv stints × WorkExperience bands (+1 / +5 years), ValidTo chain recomputed, open end changed to the DDL default 9999-12-31; stints kept in a session table instead of a stage table; new check that every employee of the source system is in the csv; reports names differing between the source and the csv, versions differing from the csv and versions of earlier runs closed by a new version.
- `etl/load_employee_hierarchy_bridge.sql`: rewritten to the Task 4 semantics of `03_bulk_load.sql` (edges to the boss versions with overlapping validity, recursive closure with depth-0 rows, IsTop / IsBottom flags), rebuilt with TRUNCATE + INSERT in one transaction; the boss of a version is read from `temp_CsvEmployee` (task5-etl's EMPLOYEE_SUPERVISOR_STAGE table is not in our DDL and was dropped).
- Two problems found by checking the data before writing the bridge:
  - 715 csv stints start before the boss's first stint (hire-date issue), so some early versions have no boss version with overlapping validity and Task 4's rule would stop with an error → such a version is linked to the boss's earliest version (the same nearest-version rule as the facts); reported (38 edges).
  - The same (manager, employee) pair can be reached on two paths (e.g. through two versions of the boss), which would violate the bridge's primary key → the closure is grouped by the pair with the smallest depth.

**Verification:**
- Initial (`--to 2024-12-31 --csv 1`): GUEST 20,000; EMPLOYEE 5,463 versions of 5,050 employees, 5,050 current, 0 name differences against the source system; bridge 17,290 rows, max depth 2, 0 versions without a top manager. Rerun: 0 new rows, bridge identical.
- Incremental after `2.MarbleGuestRequest.sql` (`--from 2025-01-01 --csv 2`, @Ref 2025-04-06): EMP0101 Receptionist version closed (ValidTo 2025-01-01, IsCurrent 0), Head Manager version from 2025-01-02 current; 681 new employee versions (EMP0101 + 680 work-experience anniversaries), 413 new guest versions (age band changed); bridge 20,234 rows. EMP0101 manages 4 subordinate versions as Receptionist and 7 as Head Manager (IsTop only as Head Manager). Rerun: 0 new rows.
- Additional integrity queries, all 0: EMPLOYEE gaps / overlaps, open ValidTo without IsCurrent, keys without exactly one current version, WorkExperience inconsistent with ValidFrom; GUEST keys without exactly one current row, versions identical to the previous one; top versions that are not Head Managers and Head Manager versions that are not top (175); versions without a depth-0 row.
- The full default pipeline (all steps, including cleanup) runs in order.

---

### Iteration 18 – 2026-12-10 – step 4 commit, step 5 (constraint and index steps)

**Prompt (user):**
> Yes, commit

**What AI did:**
- Committed step 4 (`6e6874d`).
- Ten scripts with the sample's names and roles: `disable_constraints_dimensions/facts` (NOCHECK on all constraints, DISABLE on the nonclustered rowstore indexes), `create_clustered_indexes_dimensions`, `create_nonclustered_indexes_dimensions/facts` (create when missing, REBUILD when disabled), `create_foreign_keys_dimensions/facts`, `create_clustered_columnstore_index_facts` (create after the load or REORGANIZE, plus the nonclustered PKs) and `enable_constraints_dimensions/facts` (WITH CHECK CHECK CONSTRAINT ALL).
- Index, key and constraint names and definitions are taken from our Task 4 `04_*` scripts (not changed). The partitioned layout is detected per fact table by the partitioning column and the scheme PS_MONTHLY_DATE (the sample's technique); there the PKs include the date column and every index is created ON PS_MONTHLY_DATE.
- Registered the steps in `02_ETL.py` in the sample's order (dimensions: disable → loads → clustered → nonclustered → foreign keys → enable; facts: disable → (fact loads, step 6) → columnstore → nonclustered → foreign keys → enable).
- For the tests the warehouse was dropped and created again from `dw_creation_scripts` in both layouts (tables, extended properties, views, flat tables; without the Task 4 sample load and the `04_` scripts, which the ETL now replaces).

**Verification:**
- Without partitions, initial run: exactly the 38 indexes of the `04_` scripts exist and are enabled (9 clustered PKs + 8 nonclustered of the dimensions; 2 CCIs, 2 nonclustered PKs and 16 indexes of the facts); 16 foreign keys and 32 check constraints enabled and trusted.
- Incremental run: after the disable steps 25 indexes and all 16 foreign keys were disabled; after the run 0 disabled indexes, all foreign keys / checks trusted again.
- With partitions (initial + incremental): both layouts reported as partitioned; all fact indexes (CCIs, PKs, 16 indexes) on PS_MONTHLY_DATE; 38 indexes enabled, 16 FKs and 32 checks trusted.

---

### Iteration 19 – 2026-12-10 – step 5 commit, step 6 (fact loads)

**Prompt (user):**
> Yes, commit

**What AI did:**
- Committed step 5 (`1b690f5`).
- Profiled the source columns the facts need: no request without ResolutionTime, no resolution before its request, no NULL or out-of-range rating, exactly one survey per stay, no request outside its stay, 12 categories.
- `load_stay_fact.sql`: the stays CHECKED OUT in the period that are not in STAY_FACT yet (SurveyID). OPENQUERY makes the source server join STAY, SURVEY and ROOM and count the requests / complaints of each stay. Lookups: STAY_PROFILE, DATE (check-in, check-out), current GUEST version, ROOM, HOTEL_BRANCH.
- `load_guest_request_fact.sql`: the requests LOGGED in the period that are not loaded yet (RequestID). The employee version is the one valid on the request date. When the request is dated outside every version (requests before the hire date, a known issue of the generated data) the nearest version is taken, which is always the earliest one, and the number of such requests is reported.
- Both follow the sample's `load_book_sale_fact.sql`: expected count, one INSERT ... SELECT WITH (TABLOCK) ordered by date, THROW (50070 / 50071) and rollback when a key cannot be resolved, and the partitioning column (CheckoutDate / RequestDate) filled only when it exists.
- Registered `load_stay` and `load_guest_request` between `disable_facts` and `create_columnstore_facts`.

**Verification:**
- Both layouts, rebuilt from `dw_creation_scripts` each time: initial run 79,638 stays and 127,232 requests (= the snapshot split), incremental run +20,362 and +32,285, totals 100,000 and 159,517; reruns of both windows insert 0 rows.
- Requests resolved with the nearest version: 105,295 + 11,778 = 117,073, the number of requests dated before the employee's hire date found in the profiling.
- Every fact row compared with the source through the linked server: 0 rows with a different key or measure in either fact, 0 source rows missing, 0 requests given a wrong version when a valid one exists, 0 fallbacks to a version other than the earliest.
- 1,693 stays of the initial window (404 guests) point to a guest version closed by the incremental run: expected SCD2 behaviour (the fact keeps the version valid at load time).
- The views FlatTable / FlatTable2 return 100,000 / 159,517 rows on the loaded warehouse.

---

### Iteration 20 – 2026-12-10 – step 6 commit, step 7 (flat tables, README)

**Prompt (user):**
> Yes, commit

**What AI did:**
- Committed step 6 (`c015eea`).
- `load_flat_table.sql` in the sample's form: checks that the views and tables exist, rebuilds `FLAT_TABLE` and `FLAT_TABLE2` completely (TRUNCATE + one INSERT ... SELECT WITH (TABLOCK) ordered by CheckoutDate / RequestDate) and compresses the new rows (REORGANIZE of CCI_FLAT_TABLE / CCI_FLAT_TABLE2). A full rebuild because loaded rows can change: the bridge is rebuilt on every run. Column lists taken from the Task 4 `06_` scripts (identical in both layouts); the views, tables and descriptions stay owned by `dw_creation_scripts/`.
- Registered the step `flat_table` (group `flat`).
- `etl_process_scripts/README.md` with the sample's sections (initial conditions, run procedure, source cleaning, source data, script table, Python scripts and flags, temporary tables).
- Main README: the two new folders in the layout, port 1434 and Python in the requirements, and a short `ETL` section pointing to the ETL README. The rest of the Task 4 text is unchanged.

**Verification:**
- Plain layout, fully loaded warehouse: `--steps flat` gives 100,000 / 159,517 rows, equal to the facts; `FLAT_TABLE` EXCEPT `FlatTable` and the reverse are both empty, likewise for `FLAT_TABLE2`; no open delta rowgroups.
- Partitioned layout, fresh initial + incremental run: the same checks after each run (79,638 / 127,232, then 100,000 / 159,517); rows in 28 monthly partitions; all rowgroups compressed.
- Observation (Task 4 view, not changed): in `FLAT_TABLE2` HotelManager is NULL for 60,732 requests and DepartmentManager for 85,935; in every case the manager's version starts after the request date (requests dated before the hire dates, a known data issue). The 41 requests handled by EMP0101 all fall before the promotion and use the Receptionist version.

---

### Iteration 21 – 2026-12-10 – step 7 commit, step 8 (verification)

**Prompt (user):**
> Yes, commit

**What AI did:**
- Committed step 7 (`93a1eaa`).
- Seven verification scripts in `etl_process_scripts/verification/`, each printing one PASS / FAIL / INFO line per check:
  - row counts: source vs warehouse;
  - TIME / DATE / JUNK, also compared with the Task 4 samples `bulk/*.csv`;
  - the SCD2 rules of GUEST and EMPLOYEE, with the EMP0101 history;
  - the bridge flags and paths;
  - every fact row against the source, with the employee-version rule;
  - the 38 indexes, 16 foreign keys and trusted constraints;
  - flat tables equal to the views.
- `orchestration/03_verify.py` runs them. Options: `--from` / `--to` (the loaded period), `--checks`, `--save` (report file). It exits with an error when a check fails.
- READMEs: step 4 of the run procedure, a table of the check scripts, the flags of `03_verify.py`.
- Ran the whole scenario on both layouts of a freshly created warehouse: source cleaning, load T1, initial ETL, verification, rerun, load T2, incremental ETL, verification, rerun. Saved all outputs in `docs/verification/`.

**Verification:**
- Without partitions: 63 PASS, 0 FAIL after the initial and after the incremental run. With partitions: 66 PASS, 0 FAIL (3 extra partition checks).
- Reruns of both periods insert 0 rows in every table (the bridge is rebuilt with the same row count).
- Negative test: one rating of STAY_FACT changed and the current flag of EMP0101 removed → 4 FAIL lines and exit code 1; after restoring, all checks pass.
- SCD2 evidence in the reports: after the initial run EMP0101 has one open Receptionist version (7 subordinate versions); after the incremental run the Receptionist version is closed on 2025-01-01 and the Head Manager version is open from 2025-01-02 (8 subordinate versions, top of the hierarchy).

---

### Iteration 22 – 2026-12-10 – step 8 commit, step 9 (documentation)

**Prompt (user):**
> Yes, commit

**What AI did:**
- Committed step 8 (`e5c90d4`).
- `docs/ETLDocumentation.md` with the sections the Task 5 instruction asks for:
  - architecture (diagram `docs/images/etl_architecture.svg`, containers, steps, the initial / incremental arguments);
  - generating TIME, DATE and JUNK;
  - the other dimensions;
  - the SCD2 dimensions and the bridge, with before / after examples (EMP0101, EMP0103, guest 136) taken from the loaded warehouse;
  - keys and indexes, facts, flat tables and the MoM measures;
  - verification results and the known data issues.
- `docs/ETLProcessDocumentation.md`: environment and model, way of working, the user's decisions, additional verification, mistakes made by AI and corrected, and every iteration of this log with its prompts.
- Both converted to PDF (Markdown → HTML → headless Microsoft Edge "print to PDF").

**Verification:**
- Every number in ETLDocumentation was taken from the saved reports in `docs/verification/` or from queries on the loaded warehouse.
- Two claims of the draft were checked against the scripts and corrected: the JUNK step reports an unknown source category but does not stop, and the cause of the hire-date issue is not known, so it is not stated.
- Additional: the two KPI queries of the Cube Playground (`kpi1_…`, `kpi2_…`) were run through the Cube REST API on the ETL-loaded warehouse. The results equal an independent SQL computation of the MoM measures on FLAT_TABLE / FLAT_TABLE2 to six decimal places.
