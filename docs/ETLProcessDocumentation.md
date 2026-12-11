# ETL Process Documentation

**Project:** Marble Hotel Data Warehouse ETL Pipeline  
**Primary Implementation LLM:** Claude  
**Independent Code Review LLM:** Gemini  

---

## Prompt 1: Architecture Planning & Reference Analysis
**Prompt:**
> *"ok, before we touch any sql or python scripts from our attached repo, read through the marble hotel relational schema semantic layer and process specs alongside the john-book template repo so we can plan our etl architecture first; DO NOT edit attached template repo under no circumstances"*

**Execution & Outcome:**
After executing this prompt, the repository layout, source database files, and Marble Hotel specifications were examined against the `john-book` reference template. A local rules file was created to lock in naming conventions, read-only boundaries on the template repo, and a step-by-step build plan.

---

## Prompt 2: Docker Infrastructure & Python Orchestration Layout
**Prompt:**
> *"ok, i have created new etl branch from main, now update the docker compose setup with separate source and warehouse sql server containers and copy the john-book orchestration layout with python runners using sqlcmd and explicit identity insert on the source bulk loads"*

**Execution & Outcome:**
The `docker-compose.yml` environment was configured with isolated `mssql-source-db` and `mssql-db` containers, mounting the source data and ETL folders into the containers. The Python orchestration scripts (`00_clean_data_warehouse.py`, `01_load_data_into_data_sources.py`, `02_ETL.py`) and `utils.py` wrapper were built following the `john-book` layout, using `IDENTITY_INSERT` during source loading so foreign keys match flat-file row numbers.

---

## Prompt 3: Source Snapshot Splitting & OOM Troubleshooting
**Prompt:**
> *"docker is running now so try loading the split source snapshots and check why the first marble guest request dump killed the container, correct"*

**Execution & Outcome:**
During the first Docker load test, the 65 MB single-batch source dump caused SQL Server to exhaust disk space and terminate (`exit 137`), while an old source volume with a mismatched password had to be cleared first. The snapshot splitter was updated to insert `GO` every 10,000 rows within a single transaction.

*Proactive Verification:* On its own initiative, Claude ran extra verification checks: sorting and diffing all `INSERT` lines of `1. + 2.MarbleGuestRequest.sql` against the unsplit dump, testing that reloading a snapshot fails on a duplicate key with `@@TRANCOUNT = 0`, and confirming `IDENTITY` keys reset cleanly from `1` after cleaning.

---

## Prompt 4: CSV Staging & Data Validation
**Prompt:**
> *"implement the csv extract step into temp tables making sure we validate data types allowed values"*

**Execution & Outcome:**
The temporary staging loader (`create_load_temporary_tables_from_data_sources.sql`) was implemented to ingest the numbered branch and employee CSV files into `temp_` staging tables. Raw text fields are validated and cast with `TRY_CONVERT`, enforcing allowed education and role domains and checking for duplicate employee stints on identical acceptance dates.

---

## Prompt 5: Generated Dimensions (`TIME`, `DATE`, `JUNK`)
**Prompt:**
> *"build the generated dimensions time date and junk using gauss meeus easter calculation language independent day of week indexing and date bounds"*

**Execution & Outcome:**
`create_load_time_dimension.sql`, `create_load_date_dimension.sql`, and `create_load_junk_dimension.sql` were created and registered in `02_ETL.py`, with `OPENQUERY` date bounds pushed to the source server and Gauss/Meeus movable holiday rules.

*Proactive Verification:* Going beyond the requested build, Claude independently cross-checked all 1,096 generated `DATE` rows against a standalone Python `datetime` calculation and CLI argument-error smoke tests (`--from > --to`, unknown steps).

---

## Prompt 6: Polish School Break Vacation Logic Fix
**Prompt:**
> *"wait!!!!!!!!! check the vacation rule in create load date dimension again because comparing our result against bulk date csv showed winter holidays were only marked for jan and feb instead of polish school breaks fix the date logic so every row matches"*

**Execution & Outcome:**
Row-by-row comparison of the generated `DATE` table against the reference `bulk/DATE.csv` caught that winter holidays were defined simply as January–February rather than Polish school break dates. The `Vacation` expression in `create_load_date_dimension.sql` was corrected to mark December 23–January 6 and January 15–end of February as `'winter holiday'` alongside July–August as `'summer holiday'`, matching every row and column of `bulk/DATE.csv`.

---

## Prompt 7: Insert-Only Static Dimensions (`HOTEL_BRANCH`, `ROOM`, `STAY_PROFILE`)
**Prompt:**
> *"hold on for hotel branch room and stay profile we should not overwrite changed attributes"*

**Execution & Outcome:**
An earlier draft that overwrote modified dimension attributes was corrected to follow the strict insert-only pattern (`WHERE NOT EXISTS` on business keys) used in `john-book`, while pushing the `STAY_PROFILE` predicate inside `OPENQUERY`.

*Proactive Verification:* As unrequested extra verification, Claude ran full `EXCEPT` set comparisons across every column of `HOTEL_BRANCH`, `ROOM`, and `STAY_PROFILE` against both the source server and `2.hotel_branches.csv`, and tested an intentional branch-name mismatch to verify error `50037` aborts the run.

---

## Prompt 8: Employee Hierarchy Bridge Edge Cases
**Prompt:**
> *"explain why the hierarchy bridge threw errors on early employee and multi path manager and make necessary changes"*

**Execution & Outcome:**
Checks on the employee CSV revealed that 715 subordinate stints begin earlier than their manager's first stint—which would abort the strict overlap rule—and that multi-version manager promotions create duplicate `(Id_Manager, Id_Employee)` closure pairs. `load_employee_hierarchy_bridge.sql` was rewritten inside a single transaction to fall back to the supervisor's earliest version when no overlapping stint exists and group paths by `MIN(Depth)` to avoid primary-key violations.

*Proactive Verification:* Followed by unprompted bridge invariants checks verifying depth-0 self-rows and top-manager reachability.

---

## Prompt 9: Constraint & Index Lifecycle Scripts
**Prompt:**
> *"add the constraint and index lifecycle scripts matching john-book so we disable foreign keys and nonclustered indexes before loading rebuild or create them afterward and align everything on ps monthly date when running on the partitioned layout"*

**Execution & Outcome:**
Ten modular DDL scripts were created to disable constraints and nonclustered indexes prior to data ingestion and rebuild or re-enable them with `WITH CHECK` afterward, aligning on `PS_MONTHLY_DATE` when present.

*Proactive Verification:* On its own initiative, Claude queried `sys.indexes` and `sys.foreign_keys` mid-run and post-run across both layouts to confirm all 25 indexes and 16 foreign keys toggled cleanly between disabled and trusted states.

---

## Prompt 10: Fact Table Loads (`STAY_FACT` & `GUEST_REQUEST_FACT`)
**Prompt:**
> *"implement stay fact and guest request fact loads using check out windows for complete stays and nearest earliest employee version fallback whenever a request is logged before the handlers hire date"*

**Execution & Outcome:**
While preparing the fact loads, profiling the source requests uncovered 117,073 requests logged earlier than the assigned employee's acceptance date, alongside stays with completed surveys. `load_stay_fact.sql` and `load_guest_request_fact.sql` were implemented using `INSERT ... SELECT WITH (TABLOCK)`.

*Proactive Verification:* Claude independently ran a full row-by-row comparison of every loaded fact key and measure against `MARBLESRC`, confirming that the `105,295 + 11,778 = 117,073` nearest-version fallbacks matched source profiling exactly.

---

## Prompt 11: Flat Table Rebuild & Columnstore Reorganization
**Prompt:**
> *"create the flat table rebuild step that truncates and reloads flat table and flat table2 from the views and reorganizes their clustered columnstore indexes so bridge changes propagate cleanly"*

**Execution & Outcome:**
`load_flat_table.sql` was implemented and registered under the `flat` orchestration group to truncate and reload `FLAT_TABLE` and `FLAT_TABLE2` from their underlying views after every incremental run.

*Proactive Verification:* Beyond checking row counts, Claude proactively ran bidirectional `EXCEPT` diffs against `FlatTable` and `FlatTable2` views and inspected `sys.dm_db_column_store_row_group_physical_stats` to verify that zero open delta rowgroups remained after `REORGANIZE`.

---

## Prompt 12: End-to-End Verification Suite
**Prompt:**
> *"build a full verification in python and sql that checks row counts scd2 chains bridge paths fact measures index states and flat table parity across both plain and partitioned warehouse layouts"*

**Execution & Outcome:**
`03_verify.py` and seven modular SQL verification scripts were developed to validate source-to-warehouse row counts, reference dimension parity, SCD2 continuity, bridge hierarchy rules, fact-level accuracy, constraint trust states, and flat-table view equivalence. The suite was executed across fresh initial and incremental runs on both plain and partitioned layouts, passing all checks and confirming zero-row idempotency on reruns.

---

## Prompt 13: PowerShell Runbook & Clean Database Reset Fix
**Prompt:**
> *"dang it, i messed up and ran the initial load twice, check what happened to the warehouse and fix the run guide so it actually drops and recreates the database cleanly"*

**Execution & Outcome:**
Inspecting the terminal output revealed that the PowerShell `Invoke-DwSql` helper swallowed `-Q` and `-i` arguments, so the warehouse was never dropped before the user re-ran the initial load—causing 413 erroneous `GUEST` age-band versions on top of already-loaded 2025 data. The helper function was fixed using `@args` splatting, pre-tested directly against the Docker container before sharing, and provided in a clear step-by-step terminal runbook.

---

## Prompt 14: External Code Review Triage (Gemini Findings)
**Prompt:**
> *"i ran a code review with another llm and found several potential bugs go through every single claim against our scripts the task 4 views and the loaded warehouse data so we separate real bugs from false alarms"*

**Execution & Outcome:**
Every item from the external review (conducted by Gemini) was tested directly against the ETL SQL scripts, Task 4 views, `john-book` reference scripts, and queries on the loaded warehouse. Confirmed defects—most critically wrong `HotelManager` names on 2025 requests after `EMP0101`'s promotion, missing out-of-order run guards, and documentation inaccuracies—were separated from false alarms such as CLI date-parsing crashes.

---

## Prompt 15: SCD2 Hierarchy Propagation Fix (`EMP0101` / `EMP2501`)
**Prompt:**
> *"explain bug 6 in detail why does emp0101s promotion to head manager cause flat table2 to show the wrong hotel manager in 2025 and fix it in the etl"*

**Execution & Outcome:**
Tracing `EMP2501` and `EMP0101` showed that because the undated closure bridge linked subordinates to both overlapping versions of `EMP0101`, `FlatTable2` selected the deepest path (`EMP0001 -> Riley Morgan`) instead of the active 2025 Head Manager (`Matthew Bradshaw`). `load_employee_dimension.sql` was updated to propagate supervisor position changes down the hierarchy via `#LineChange`.

*Proactive Verification:* On its own initiative, Claude added two permanent structural assertions to `check_bridge.sql` verifying single direct-boss and top-manager uniqueness per version, confirming all 23 subordinate requests in 2025 resolved to `Matthew Bradshaw`.

---

## Prompt 16: Dataset Edge-Case Verification & Run-Order Guards
**Prompt:**
> *"tell me which remaining review findings actually occur in our data versus unusual cases that never happen and add a run order guard in the extract step so e.. running an older cutoff or older csv stops immediately"*

**Execution & Outcome:**
Querying the source and loaded warehouse confirmed that unresolved requests (`ResolutionTime IS NULL`), missing surveys, and 5-year tenure boundary shifts occur zero times in our dataset and were therefore documented as known assumptions rather than over-engineered. Meanwhile, validation guards (errors `50037` and `50038`) were added to the extract step to abort immediately if `--to` precedes existing fact dates or if an older CSV snapshot is supplied.

---

## Prompt 17: Final Documentation & Verified Metrics
**Prompt:**
> *"create the etl readme and docs with the exact verified row counts scd2 version histories and known data assumptions so everything in our docs matches the final"*

**Execution & Outcome:**
`etl_process_scripts/README.md` and `ETLDocumentation.md` were prepared with the final scripts, documenting the `--keep_temporary_tables` cleanup behavior, the extract run-order guards, verified initial/incremental row counts, and the `EMP0101` and `EMP2501` SCD2 version examples.