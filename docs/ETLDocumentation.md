# ETL Documentation – Marble Guest Request Data Warehouse

Data Warehouses, Task 5 "ETL – Part I": the initial and incremental ETL process that fills `MarbleGuestRequestDW`.

Contents:

1. Architecture
2. Running the ETL
3. Generated dimensions: TIME, DATE, JUNK
4. Other dimensions: HOTEL_BRANCH, ROOM, STAY_PROFILE
5. SCD2 dimensions: GUEST, EMPLOYEE and the hierarchy bridge
6. Keys, constraints and indexes
7. Facts: STAY_FACT, GUEST_REQUEST
8. Flat tables and their measures
9. Verification on the generated source data
10. Known data issues and how the ETL handles them
11. Assumptions and known limits

The run procedure and every flag are also described in `etl_process_scripts/README.md`.

---

## 1. Architecture

![ETL architecture](images/etl_architecture.svg)

The structure follows the course sample project (john-book): the same folders, the same step and script names (with our
tables), the same Python runner and the same T-SQL techniques.

**Containers** (`docker-compose.yml`):

| Container | Port | Role |
|---|---|---|
| `mssql-source-db` | 1434 | SQL Server with the source database `MarbleGuestRequest` (the hotel's operational system) |
| `mssql-db` | 1433 | SQL Server with the data warehouse `MarbleGuestRequestDW`; the ETL's temporary tables live here too |
| `cube-core` | 4000 | Cube semantic layer (Task 4), reads the warehouse |

`./data_sources` and `./etl_process_scripts` are mounted read-only in both SQL Server containers
(`/dw_data/sources`, `/dw_data/etl_process_scripts`), so `sqlcmd` inside a container runs the scripts and reads the csv files
directly from the repository.

**Source data** (`data_sources/`): the generated data is split into two snapshots at 2024-12-31 23:59:59 by
`split_snapshots.py`, in the style of the sample's numbered files:

| File | Content |
|---|---|
| `1.MarbleGuestRequest.sql` | T1: all 100 branches, 5,050 employees, 20,000 guests, 14,200 rooms; 80,000 stays checked in, 127,232 requests logged and 79,638 surveys of stays checked out up to the cutoff |
| `2.MarbleGuestRequest.sql` | T2: the remaining 20,000 stays, 32,285 requests and 20,362 surveys |
| `1.hotel_branches.csv`, `1.hotel_employees.csv` | `hotel_data.csv` as known at the cutoff (5,050 employee rows) |
| `2.hotel_branches.csv`, `2.hotel_employees.csv` | `hotel_data.csv` complete (5,051 rows): the extra row promotes EMP0101 to Head Manager on 2025-01-02 |

**Python orchestration** (`etl_process_scripts/orchestration/`, standard library only):

| Script | What it does |
|---|---|
| `utils/utils.py` | `Server` class: runs `sqlcmd -b -I` through `docker exec` in a container, passes sqlcmd variables, stops on the first error (`EtlError`) |
| `00_clean_data_warehouse.py` | removes all data from the warehouse (the tables, indexes, constraints and views stay) |
| `01_load_data_into_data_sources.py` | loads the named dump files into `MarbleGuestRequest`, one transaction per file |
| `02_ETL.py` | the ETL: runs the scripts of `etl/` in a fixed order (steps grouped into extract, dimensions, facts, flat, cleanup) |
| `03_verify.py` | runs the checks of `verification/` and reports PASS / FAIL / INFO |

**How the source is read.** The source database gets no temporary tables. The step `link_source` creates the linked server
`MARBLESRC` from the warehouse to the source instance. The scripts that read part of the source (DATE, JUNK, STAY_PROFILE, the
two facts, the reference date of GUEST and EMPLOYEE) use `OPENQUERY(MARBLESRC, '…')`, so the joins and the period filter run on
the source server (sqlcmd puts the dates into the query text). The small tables read whole (BRANCH, ROOM, GUEST, EMPLOYEE) are
read with four-part names, `MARBLESRC.MarbleGuestRequest.dbo.<table>`. Only the two csv files of
`hotel_data.csv` are copied into temporary tables (`temp_CsvBranch`, `temp_CsvEmployee`) by `BULK INSERT`. They are typed and
validated, and dropped by the last step.

**Steps of `02_ETL.py`** (`--list-steps`):

| Group | Step | Script |
|---|---|---|
| extract | link_source | `create_link_to_data_source.sql` |
| extract | extract | `create_load_temporary_tables_from_data_sources.sql` |
| dimensions | disable_dimensions | `disable_constraints_dimensions.sql` |
| dimensions | time, date, junk | `create_load_time_dimension.sql`, `create_load_date_dimension.sql`, `create_load_junk_dimension.sql` |
| dimensions | load_hotel_branch, load_room, load_stay_profile | `load_hotel_branch_dimension.sql`, `load_room_dimension.sql`, `load_stay_profile_dimension.sql` |
| dimensions | load_guest, load_employee | `load_guest_dimension.sql`, `load_employee_dimension.sql` |
| dimensions | load_employee_hierarchy | `load_employee_hierarchy_bridge.sql` |
| dimensions | create_clustered / nonclustered / foreign_keys_dimensions, enable_dimensions | `create_clustered_indexes_dimensions.sql`, `create_nonclustered_indexes_dimensions.sql`, `create_foreign_keys_dimensions.sql`, `enable_constraints_dimensions.sql` |
| facts | disable_facts | `disable_constraints_facts.sql` |
| facts | load_stay, load_guest_request | `load_stay_fact.sql`, `load_guest_request_fact.sql` |
| facts | create_columnstore / nonclustered / foreign_keys_facts, enable_facts | `create_clustered_columnstore_index_facts.sql`, `create_nonclustered_indexes_facts.sql`, `create_foreign_keys_facts.sql`, `enable_constraints_facts.sql` |
| flat | flat_table | `load_flat_table.sql` |
| cleanup | delete_temporary | `delete_temporary_tables.sql` |

**Initial and incremental load: one pipeline.** The same steps serve an empty and a loaded warehouse. The difference is only in
the arguments:

- `--from` / `--to` select the source rows of the period: the stays **checked out** and the requests **logged** in it.
- `--csv N` selects the version of `hotel_data.csv`. A newer version is what creates new EMPLOYEE versions.

Every script is idempotent: rows are inserted with `WHERE NOT EXISTS` on the business key; keys and indexes are created only
when missing; the bridge and the flat tables are rebuilt. Running the same period again inserts 0 rows (shown in §9). The
periods and the csv versions must be loaded in time order; the extract step stops when an older one follows a newer one (§11).

**Common T-SQL pattern of a load script:**

- `:on error exit`, `SET XACT_ABORT ON`.
- A guard that stops with `THROW` when a prerequisite is missing, for example "the linked server does not exist – run
  link_source first".
- `BEGIN TRY / BEGIN TRANSACTION … COMMIT / CATCH: ROLLBACK; THROW`, so a failed step leaves the warehouse unchanged.
- At the end, a report of the form `SELECT '<TABLE>: rows inserted', n`, printed by `02_ETL.py`.

**Two warehouse layouts.** The ETL works with both variants of `dw_creation_scripts/` (without and with monthly partitions). It
detects the partitioned layout by the partitioning column (`STAY_FACT.CheckoutDate`, `GUEST_REQUEST.RequestDate`) and the
partition scheme `PS_MONTHLY_DATE`, the technique of the sample.

## 2. Running the ETL

Prerequisite: the warehouse is created from one variant of `dw_creation_scripts/` (tables, extended properties, views `05_`,
flat tables `06_`). The Task 4 sample load `03_` and the `04_` scripts are not needed, because the ETL creates the keys and
indexes itself. From the `etl_process_scripts` folder:

```powershell
python orchestration/00_clean_data_warehouse.py
python orchestration/01_load_data_into_data_sources.py 1.MarbleGuestRequest.sql
python orchestration/02_ETL.py --to 2024-12-31 --csv 1        # initial load
python orchestration/03_verify.py --to 2024-12-31
python orchestration/01_load_data_into_data_sources.py 2.MarbleGuestRequest.sql
python orchestration/02_ETL.py --from 2025-01-01 --csv 2      # incremental load
python orchestration/03_verify.py
```

Other options of `02_ETL.py`:

| Option | Meaning |
|---|---|
| `--steps A B` | run only these steps or groups, in the given order |
| `--skip A B` | leave these steps or groups out |
| `--keep_temporary_tables` | keep the `temp_` tables for inspection |
| `--force-reference` | run TIME / DATE / JUNK even when they are complete |
| `--list-steps` | print the steps with their scripts and exit |

## 3. Generated dimensions: TIME, DATE, JUNK

These three dimensions are not copied from a source table; they are generated. Each script only adds the rows that are
missing. `02_ETL.py` skips the step when the dimension is already complete (unless `--force-reference`). The keys are
`IDENTITY` columns; the facts look the rows up by their natural value (`[Hour]`, `[Date]`, `Category`).

### TIME (`create_load_time_dimension.sql`)

The 24 hours 0–23 are inserted in order, so `Id_Time` (`IDENTITY(0,1)`) equals the hour. TimeOfDay:

| TimeOfDay | Hours |
|---|---|
| Morning | 6–11 |
| Afternoon | 12–16 |
| Evening | 17–21 |
| Night | 22–5 |

### DATE (`create_load_date_dimension.sql`)

**Range.** Every day from 1 January of the earliest to 31 December of the latest year of any date the facts of the run will
reference: check-in and check-out of the stays checked out in the period, request and resolution time of the requests logged
in the period. These dates are read from the source with one OPENQUERY. Whole years keep the calendar regular; an incremental
run extends it only when new data reach a new year. The initial run already creates 2023-01-01 … 2025-12-31 (1,096 days),
because 8 requests logged at the end of 2024 were resolved in January 2025.

**Attributes**, with the same conventions as the Task 4 sample `bulk/DATE.csv`:

| Column | Rule |
|---|---|
| Year, Month, MonthNo | from the date; English month names |
| DayOfWeek, DayOfWeekNo | 1 = Monday … 7 = Sunday, computed as `DATEDIFF(DAY, '19000101', date) % 7 + 1` (1900-01-01 was a Monday), so the result does not depend on `SET DATEFIRST` or the server language |
| Holiday | only the values the design allows: New Year's Day (1 Jan), Epiphany (6 Jan), Easter (Sunday and Monday), Labor Day (1 May), Constitution Day (3 May), Corpus Christi (Easter + 60 days), Assumption of Mary (15 Aug), All Saints' Day (1 Nov), Halloween (31 Oct), Independence Day (11 Nov), Christmas (25 and 26 Dec), New Year's Eve (31 Dec); otherwise `None`. Easter Sunday is computed with the Gauss/Meeus algorithm for the Gregorian calendar |
| WorkingDay | `weekend` on Saturdays, Sundays and public holidays (all listed holidays except Halloween and New Year's Eve, which are not days off in Poland), otherwise `working day` |
| Vacation | Polish school holidays: `winter holiday` from 23 Dec to 6 Jan and from 15 Jan to the end of February, `summer holiday` in July and August, otherwise `non-holiday` |

The holidays of the years in the range are first collected in a session table (`#Holiday`). The days are then inserted in
calendar order, joined with it.

### JUNK (`create_load_junk_dimension.sql`)

One row per request category: the 12 categories of the specification, in the specification's order (= `bulk/JUNK.csv`). The
script also reads the distinct categories of the source `REQUEST` table and reports any category outside the design's list
already here. Such a request would later stop the GUEST_REQUEST load, because its Id_Junk could not be resolved.

## 4. Other dimensions: HOTEL_BRANCH, ROOM, STAY_PROFILE

The relational design keeps no history for these three dimensions. Like the sample's simple dimensions, they are
**insert-only**: a row whose business key is not in the warehouse yet is inserted. A row that exists is never changed, and
source rows that differ from the warehouse are only counted in the report.

| Dimension | Business key | Columns ← source | Rows taken |
|---|---|---|---|
| HOTEL_BRANCH | BranchID | BranchName ← `BRANCH.Name`; City, Address, PostalCode, YearOpened ← `N.hotel_branches.csv` (joined on BranchID) | every branch |
| ROOM | RoomID | RoomNumber, ApartmentType ← `ROOM` | every room |
| STAY_PROFILE | StayID | MealOffer ← `STAY` | the stays checked in **or** checked out in the period, plus the stays of the requests logged in the period |

The two source systems are integrated through BranchID (requirements specification). HOTEL_BRANCH therefore stops with an
error when a branch exists in only one of them or when its name differs.

The STAY_PROFILE rule makes sure that both facts always find their profile:

- STAY_FACT takes the stays checked out in the period.
- GUEST_REQUEST takes the requests logged in it, and a request in January can belong to a stay checked in in December.

The initial run inserts 100 branches, 14,200 rooms and 80,000 stay profiles. The incremental run finds 20,362 stays of its
period: the 20,000 new stays plus the 362 stays that cross the cutoff and are already loaded. It inserts the 20,000.

## 5. SCD2 dimensions: GUEST, EMPLOYEE and the hierarchy bridge

Both SCD2 dimensions use a **reference date** `@Ref` = `--to`, but not later than the newest date in the source (the
"today" of the source system). It is 2024-12-31 for the initial run and 2025-04-06 (the last request / check-out) for the
incremental run.

### 5.1 GUEST – SCD2 with IsCurrent (`load_guest_dimension.sql`)

The design gives GUEST only the flag `IsCurrent` (no validity dates).

- Tracked attributes: FirstName, LastName, Email, PhoneNumber, DateOfBirth and the derived **AgeCategoryGuest** (`below 15`,
  `between 15 and 18`, `from 18 to 30`, `from 30 to 40`, `from 40 to 50`, `from 50 to 60`, `more than 60`), computed from
  DateOfBirth as of `@Ref`.
- A GuestID that is not in the warehouse → a new row with IsCurrent = 1.
- The current row differs in any tracked attribute → the current row gets IsCurrent = 0, and a new row (new surrogate key)
  with IsCurrent = 1 is inserted.
- Only `IsCurrent` of an existing row is ever updated. History is never deleted.

The guests themselves do not change in the generated data, but they grow older. When a guest enters a new age band between two
runs, a new version is created. The incremental run created **413** such versions.

Example – guest 136 (born 1985-03-15) turned 40 between the runs:

| Id_Guest | GuestID | AgeCategoryGuest | IsCurrent | Stays (STAY_FACT rows) | Check-outs |
|---|---|---|---|---|---|
| 136 | 136 | from 30 to 40 | 0 | 8 | 2023-08-15 … 2024-04-27 (initial run) |
| 20001 | 136 | from 40 to 50 | 1 | 1 | 2025-02-26 (incremental run) |

Fact rows are never updated, so the stays loaded by the initial run keep the version that was current when they were loaded,
and the new stay gets the new version. Over the whole warehouse, 1,693 stays (of 404 guests) point to a version closed by the
incremental run.

### 5.2 EMPLOYEE – SCD2 with ValidFrom / ValidTo / IsCurrent (`load_employee_dimension.sql`)

**Sources.**

- `N.hotel_employees.csv` (`temp_CsvEmployee`): one row per **stint**, i.e. an employee's period on one position, with Role,
  Education, the date of acceptance for the current position, the date of birth and the boss.
- The source table `EMPLOYEE` (through MARBLESRC) holds the same people and names. The script checks that every employee of
  the source system is in the csv (the requests point to them) and reports differing names.

**Versions.** One EMPLOYEE row is one version:

- A **new stint** (a new csv row of the employee) starts a new version with ValidFrom = its DateOfAcceptance.
- A **WorkExperience band change** inside a stint starts a new version at DateOfAcceptance + 1 year (`between one and five
  years`) and + 5 years (`more than five years`). The first band is `up to one year`. This follows the sample, where the
  seller's work experience is part of the version, so that a request gets the experience valid on its day.
- A **change of the reporting line** starts a new version on the day of the change. This happens when the boss, or a manager
  higher up, starts a new stint (a new position). Boss is not a column of EMPLOYEE, but it decides where a version sits in the
  bridge (§5.3). One version must have one path to the top, otherwise the bridge mixes the line before and after the change.
  The sample does the same: there the boss is part of the seller's version. The dates are passed down the hierarchy until no
  new date appears.
- AgeCategory (`between 15 and 18` … `more than 60`) is computed as of the version's ValidFrom; it does not create versions
  by itself.
- NameAndSurname = FirstName + ' ' + LastName.

**Validity chain.**

- ValidTo of a version = the next version's ValidFrom − 1 day.
- The latest version is open, with ValidTo = `9999-12-31` (the DDL default) and IsCurrent = 1. All the others have
  IsCurrent = 0.
- The chain is recomputed on every run, but only ValidTo and IsCurrent of existing rows are updated. A version is never
  deleted and its attributes never change.

**Incremental behaviour.**

- A version is created once its ValidFrom ≤ `@Ref`, and a stint is known once it is in the loaded csv. A later run, with a
  later `@Ref` and the newer csv, therefore adds the new versions and closes the previous ones.
- Every employee gets its **first** version even if it starts after `@Ref`. Many employees are hired after the cutoff but
  already handle requests before it (§10).

| Run | Versions inserted | Versions closed | Total versions | Employees / current versions |
|---|---|---|---|---|
| initial (`--to 2024-12-31 --csv 1`) | 5,463 | 0 | 5,463 | 5,050 / 5,050 |
| incremental (`--from 2025-01-01 --csv 2`) | 685 (EMP0101's promotion + 680 work-experience anniversaries + 4 reporting-line changes) | 684 | 6,148 | 5,050 / 5,050 |

**Example – the promotion of EMP0101.** `1.hotel_employees.csv` contains only the Receptionist row; `2.hotel_employees.csv`
adds the Head Manager row of 2025-01-02 (no boss).

After the initial run (`docs/verification/*_3_verify_initial.txt`):

| Id_Employee | Role | WorkExperience | ValidFrom | ValidTo | IsCurrent |
|---|---|---|---|---|---|
| 164 | Receptionist | up to one year | 2024-09-07 | 9999-12-31 | 1 |

After the incremental run (`docs/verification/*_7_verify_incremental.txt`):

| Id_Employee | Role | WorkExperience | ValidFrom | ValidTo | IsCurrent |
|---|---|---|---|---|---|
| 164 | Receptionist | up to one year | 2024-09-07 | 2025-01-01 | 0 |
| 5475 | Head Manager | up to one year | 2025-01-02 | 9999-12-31 | 1 |

The new version restarts the work experience (a new position), and the old version is closed the day before. EMP0101's 41
requests are all dated before 2025-01-02, so all of them refer to version 164.

**Example – a work-experience version and the facts.** EMP0103 (Technician, accepted 2024-02-24):

| Id_Employee | WorkExperience | ValidFrom | ValidTo | IsCurrent | Requests | Request dates |
|---|---|---|---|---|---|---|
| 166 | up to one year | 2024-02-24 | 2025-02-23 | 0 | 30 | 2023-01-11 … 2025-01-28 |
| 5476 | between one and five years | 2025-02-24 | 9999-12-31 | 1 | 4 | 2025-03-02 … 2025-03-29 |

The requests of March 2025 get the second version (point-in-time lookup, §7). The requests dated before the acceptance date get
the first version by the nearest-version rule (§10).

**Example – a reporting-line version.** EMP2501 (Receptionist, accepted 2024-12-11, `Boss = EMP0101`). On 2025-01-02 its boss
becomes a Head Manager, so EMP2501 reports directly to the top of the hotel from that day:

| Id_Employee | WorkExperience | ValidFrom | ValidTo | Boss version in the bridge | HotelManager in FLAT_TABLE2 |
|---|---|---|---|---|---|
| 2827 | up to one year | 2024-12-11 | 2025-01-01 | EMP0101 Receptionist (under EMP0001 Riley Morgan) | Riley Morgan |
| 5813 | up to one year | 2025-01-02 | 9999-12-31 | EMP0101 Head Manager (top) | Matthew Bradshaw |

The attributes of the two versions are the same; only the reporting line differs. Four receptionists of EMP0101 get such a
version (EMP2401, EMP2501, EMP2601, EMP4401), and all 23 of their requests of 2025 show Matthew Bradshaw as HotelManager. Without
this rule one version was linked to both versions of EMP0101, reached two Head Managers, and the flat table showed Riley Morgan.

**Differences from the relational design (§3 of the design).**

| Design | ETL | Why |
|---|---|---|
| ValidFrom of a new version = the date of the ETL launch | the day the change takes effect: the stint start, the anniversary, the day of the reporting-line change | the csv carries the effective date, and the initial run loads two years of history at once; with the launch date the whole history would start on one day |
| WorkExperience computed from RequestTime − DateOfAcceptance | the band is part of the version (+1 and +5 years) | a dimension row cannot depend on a request; the point-in-time lookup gives a request the band valid on its day, as in the sample |
| ValidTo of the current version, e.g. 2026-12-31 | `9999-12-31` | the default of the column in the Task 4 DDL; the design's date is only an example |
| AgeCategory derived from DateOfBirth | computed as of ValidFrom, no version of its own | see §11 |

### 5.3 BRIDGE_EMPLOYEE_HIERARCHY (`load_employee_hierarchy_bridge.sql`)

The bridge stores the recursive management hierarchy between **versions** of employees, with the semantics of the Task 4 load
(`03_bulk_load.sql`):

- **Direct edges.** An employee version is linked to every version of its boss whose validity overlaps it. The boss of a
  version is read from the csv row of its stint (EmployeeID + DateOfAcceptance).
- **Closure.** A recursive CTE builds every (manager, employee) pair with its DepthDistance, including the depth-0 row
  (manager = employee) of every version.
- **Flags.** `IsTopFlag` = the manager has no boss; `IsBottomFlag` = the employee has no subordinates.

The bridge depends on all versions, and a new version changes the edges of its subordinates. So it is **rebuilt on every run**
(TRUNCATE + INSERT in one transaction).

Two rules were added for the generated data:

1. Because of the hire-date issue (§10), 715 csv stints start before the boss's first stint. A version with no overlapping boss
   version is linked to the boss's **earliest** version (38 edges), the same nearest-version rule as the facts.
2. The same (manager, employee) pair can be reached on two paths, for example through two work-experience versions of the boss.
   Because a change of the reporting line starts a new version (§5.2), these paths always lead through the same people. The closure is
   grouped by the pair and keeps the smallest depth, so the primary key holds.

| Run | Bridge rows | Direct edges | Top (Head Manager) versions | Maximum depth |
|---|---|---|---|---|
| initial | 17,290 | 6,023 + 38 | 163 | 2 |
| incremental | 20,238 | 7,128 + 38 | 175 | 2 |

**EMP0101 in the bridge.**

- After the initial run, its Receptionist version has 7 direct subordinate versions and the boss EMP0001 (Head Manager).
- After the incremental run, the Receptionist version (valid to 2025-01-01) keeps 4 subordinate versions, each valid up to
  2025-01-01. The Head Manager version is a top (no boss) and has 8 direct subordinate versions: the 4 new versions of these
  receptionists from 2025-01-02, a later work-experience version of one of them, and the first versions of the three
  receptionists hired in 2025.

## 6. Keys, constraints and indexes

Like the sample, the ETL switches the constraints and nonclustered indexes off before the loads and builds or rebuilds them
afterwards. Names and definitions are those of the Task 4 scripts
`dw_creation_scripts/*/04_*_constraints_and_indexes.sql`.

| Script | Action |
|---|---|
| `disable_constraints_dimensions.sql`, `disable_constraints_facts.sql` | `NOCHECK CONSTRAINT ALL` on the tables; `ALTER INDEX … DISABLE` for every nonclustered rowstore index (not a primary key) |
| `create_clustered_indexes_dimensions.sql` | the 9 clustered primary keys of the dimensions and the bridge, if missing |
| `create_nonclustered_indexes_dimensions.sql` | unique business-key indexes (STAY_PROFILE, ROOM, HOTEL_BRANCH, DATE, TIME, JUNK, EMPLOYEE (EmployeeID, ValidFrom)), the non-unique GuestID index (SCD2) and the bridge index: created when missing, `REBUILD` when disabled |
| `create_foreign_keys_dimensions.sql` | FK_BRIDGE_MANAGER, FK_BRIDGE_EMPLOYEE |
| `create_clustered_columnstore_index_facts.sql` | CCI_STAY_FACT ordered by the check-out date, CCI_GUEST_REQUEST ordered by the request date: created after the first load (full, ordered row groups), `REORGANIZE WITH (COMPRESS_ALL_ROW_GROUPS = ON)` on later runs; the nonclustered primary keys |
| `create_nonclustered_indexes_facts.sql` | one index per fact foreign key and on SurveyID / RequestID |
| `create_foreign_keys_facts.sql` | the 14 foreign keys of the facts |
| `enable_constraints_dimensions.sql`, `enable_constraints_facts.sql` | `WITH CHECK CHECK CONSTRAINT ALL`: all constraints are validated and trusted again |

On the partitioned layout the columnstore indexes already exist (created by `01_01_fact_CCI_partitioned.sql` before the first
load). The primary keys include the partitioning column, and every index is created `ON PS_MONTHLY_DATE (CheckoutDate /
RequestDate)`.

## 7. Facts: STAY_FACT, GUEST_REQUEST

Both fact loads follow the sample's `load_book_sale_fact.sql`:

1. Read the new rows of the period from the source in one OPENQUERY, so the source server does the joins.
2. Count them (the expected count).
3. Insert them with **one** `INSERT … SELECT WITH (TABLOCK)`, ordered by date (ordered row groups of the columnstore index),
   with an inner join to every dimension.
4. If the number of inserted rows differs from the expected count, some surrogate key could not be found. The script then
   stops with `THROW` and the whole load is rolled back.

Rows already loaded are skipped by business key (SurveyID / RequestID). On the partitioned layout the partitioning column is
filled too.

### STAY_FACT (`load_stay_fact.sql`)

A stay is loaded in the period of its **check-out**. Then it is complete: the guest has filled in the survey and every request
of the stay is logged. So the request counts are final, and a loaded row never has to be updated. The 362 stays that cross the
cutoff are therefore loaded by the incremental run.

| Column | Source / rule |
|---|---|
| Id_StayProfile | STAY_PROFILE by StayID |
| Id_CheckinDate, Id_CheckoutDate | DATE by the date part of `STAY.CheckinDate`, `STAY.CheckOutDate` |
| CheckoutDate (partitioned layout) | the date part of `STAY.CheckOutDate` |
| Id_Guest | the **current** version of the guest at load time |
| Id_Room | ROOM by `STAY.FK_RoomID` |
| Id_Branch | HOTEL_BRANCH by `ROOM.FK_BranchID` of the stay's room |
| SurveyID | `SURVEY.SurveyID` (degenerate dimension) |
| LengthOfStayDays | `DATEDIFF(DAY, CheckinDate, CheckOutDate)` |
| TotalRequestsCount | number of requests of the stay |
| TotalComplaintsCount | requests of the categories equipment issue, loud neighbor complaint, bad service complaint, other complaint |
| OverallRating, StaffRating, ResponseRating | `SURVEY` |
| StayCount | 1 |

### GUEST_REQUEST (`load_guest_request_fact.sql`)

A request is loaded in the period of its RequestTime.

| Column | Source / rule |
|---|---|
| Id_StayProfile | STAY_PROFILE by `REQUEST.FK_StayID` |
| Id_RequestDate, Id_ResolutionDate | DATE by the date part of `RequestTime`, `ResolutionTime` |
| RequestDate (partitioned layout) | the date part of `RequestTime` |
| Id_Time | TIME by the hour of `RequestTime` |
| Id_Room, Id_Branch | the room of the request's stay and its branch |
| Id_Employee | the EMPLOYEE **version valid on the request date** (`ValidFrom ≤ date ≤ ValidTo`); see below |
| Id_Junk | JUNK by `Category` |
| RequestID | degenerate dimension |
| ResponseTimeMinutes | `DATEDIFF(MINUTE, RequestTime, ResolutionTime)` |
| ManagerInterventionCount | 1 when `ManagerIntervention` is set, else 0 |
| RequestCount | 1 |

**Point-in-time lookup of the employee.** For every request the script takes, with `CROSS APPLY … TOP (1)`, the version of the
employee ordered by its distance in days from the request date (0 when the date is inside the version), then by ValidFrom. A
request inside a version gets that version, so it carries the role and work experience valid on its day. A request dated
outside every version gets the nearest one. Because of the data issue in §10 this is always the employee's first version. The
number of such requests is reported: 105,295 in the initial run and 11,778 in the incremental run.

| Run | STAY_FACT inserted | GUEST_REQUEST inserted | Total STAY_FACT / GUEST_REQUEST |
|---|---|---|---|
| initial | 79,638 | 127,232 | 79,638 / 127,232 |
| incremental | 20,362 | 32,285 | 100,000 / 159,517 |
| reruns of either period | 0 | 0 | unchanged |

## 8. Flat tables and their measures

Task 4 created two non-materialized views and their physical copies, in `05_*flat_table_view.sql` and `06_*flat_table.sql`:

- `dbo.FlatTable` → `dbo.FLAT_TABLE`: one row per stay.
- `dbo.FlatTable2` → `dbo.FLAT_TABLE2`: one row per request.

The ETL step `flat_table` (`load_flat_table.sql`) reloads the physical tables from the views:

1. Check that the views and tables exist.
2. `TRUNCATE` both tables.
3. Run one `INSERT … SELECT WITH (TABLOCK)` per table, ordered by CheckoutDate / RequestDate.
4. Compress the new rows: `ALTER INDEX CCI_FLAT_TABLE(2) … REORGANIZE WITH (COMPRESS_ALL_ROW_GROUPS = ON)`.

The tables are **rebuilt** on every run, as in the sample, because rows loaded earlier can change: the bridge (and with it the
HotelManager / DepartmentManager of a request) is rebuilt on every run. The views, the tables, their indexes and descriptions
stay owned by `dw_creation_scripts/`; the ETL only reloads the rows.

**Derived columns** (computed by the views):

| Column | Rule |
|---|---|
| StayRequestVolumeCategory | `No Requests` (0), `1-3 Requests`, `More than 3 Requests` from TotalRequestsCount |
| BranchOpeningCategory | age of the branch in the year of the event: `Legacy (+15 years)` (> 15), `Modern (5-15 years)` (5–15), `New (up to 5 years)` |
| AgeCategoryGuest, AgeCategory | from the GUEST / EMPLOYEE version |
| WorkExperience (FLAT_TABLE2) | recalculated from DateOfAcceptance on the request date |
| HotelManager, DepartmentManager (FLAT_TABLE2) | the 3-level hierarchy flattened from the bridge: the top manager and the direct subordinate of the top on the path to the employee, using only the manager versions valid on the request date |

**Measures.** The business goals of the process specification (overall satisfaction +0.1 per month, response time −2 % per
month) are measured in the Cube semantic layer, on top of the flat views:

- `OverallSatisfactionDeltaMoM` = AVG(OverallRating)[month] − AVG(OverallRating)[previous month], by check-out month;
  `overallSatisfactionTargetMet` = 1 when it is ≥ 0.1.
- `ResponseTimeImprovementMoM` = (AVG(ResponseTimeMinutes)[previous month] − AVG(ResponseTimeMinutes)[month]) /
  AVG(ResponseTimeMinutes)[previous month] × 100, by request month; `responseTimeTargetMet` = 1 when it is ≥ 2.

Their inputs (ratings, response times, the month columns) are loaded by the ETL into the facts and the flat tables. On the
ETL-loaded warehouse, the saved Playground queries `kpi1_overall_satisfaction_delta_mom.json` and
`kpi2_response_time_improvement_mom.json` return the values below. They are identical to an independent SQL computation on
FLAT_TABLE / FLAT_TABLE2 (all six decimal places):

| Month | AVG(OverallRating) | Satisfaction delta MoM | AVG(ResponseTimeMinutes) | Response time improvement MoM |
|---|---|---|---|---|
| 2024-11 | 6.801833 | −0.061422 | 92.287110 | −0.82 % |
| 2024-12 | 6.770931 | −0.030902 | 92.280711 | 0.01 % |
| 2025-01 | 6.799783 | 0.028852 | 93.295210 | −1.10 % |
| 2025-02 | 6.853049 | 0.053266 | 91.549666 | 1.87 % |

## 9. Verification on the generated source data

`03_verify.py` runs seven check scripts. Each check prints `PASS` (the expected value holds), `FAIL` (with the expected value)
or `INFO` (a number for this documentation), and any FAIL ends the script with an error. The source is read through
MARBLESRC.

| Script | What it checks |
|---|---|
| `check_row_counts.sql` | STAY_FACT / GUEST_REQUEST of the period = the source stays checked out / requests logged in it; every stay of the period has a profile; ROOM, HOTEL_BRANCH, GUEST, EMPLOYEE hold every source row |
| `check_reference_dimensions.sql` | TIME (24 hours, Id_Time = hour, TimeOfDay), DATE (whole years, no gaps or duplicates, day-of-week numbers, weekends), JUNK (12 categories, all source categories); all three compared with the Task 4 samples `bulk/TIME.csv`, `bulk/DATE.csv`, `bulk/JUNK.csv` |
| `check_scd2_dimensions.sql` | GUEST: one current version per guest and it is the newest, no version identical to its predecessor, current versions equal the source. EMPLOYEE: one current version per employee and it is the latest, open end 9999-12-31, no overlaps or gaps, WorkExperience and AgeCategory of each version, names equal the source; EMP0101's history |
| `check_bridge.sql` | depth-0 row of every version, no dangling keys, IsTopFlag and IsBottomFlag correct on every row, only Head Managers on top and none with a boss, every version reaches a top; one reporting line per version (its direct bosses are one person in one position, its tops one person); EMP0101's subordinates |
| `check_facts.sql` | every fact row of the period against the source: each surrogate key translated back to its business key, each measure recomputed; no source row missing, no extra row; the employee-version rule; the partitioning columns |
| `check_constraints_and_indexes.sql` | the 38 indexes and 16 foreign keys of the `04_` scripts exist, no disabled index, every foreign key and check constraint enabled and trusted; on the partitioned layout every fact index on PS_MONTHLY_DATE |
| `check_flat_tables.sql` | FLAT_TABLE / FLAT_TABLE2 have one row per fact row and equal the views (EXCEPT in both directions); no uncompressed row groups |

**Scenario.** Both layouts were run from scratch:

1. Create the warehouse from `dw_creation_scripts/`.
2. Clean the source and load `1.MarbleGuestRequest.sql`.
3. Run the initial ETL, `03_verify.py --to 2024-12-31`, then the initial ETL again.
4. Load `2.MarbleGuestRequest.sql`.
5. Run the incremental ETL, `03_verify.py`, then the incremental ETL again.

All outputs are saved in `docs/verification/` (`<layout>_1 … _8_*.txt`).

| Layout | After the initial run | After the incremental run | Reruns |
|---|---|---|---|
| without partitions | 65 PASS, 0 FAIL | 65 PASS, 0 FAIL | 0 rows inserted in any table |
| with partitions | 68 PASS, 0 FAIL | 68 PASS, 0 FAIL | 0 rows inserted in any table |

(The partitioned layout has 3 more checks: the two partitioning columns and the partition-aligned indexes.)

Rows in the warehouse after the incremental run (both layouts):

| Table | Rows |
|---|---|
| STAY_FACT | 100,000 |
| GUEST_REQUEST | 159,517 |
| STAY_PROFILE | 100,000 |
| ROOM | 14,200 |
| HOTEL_BRANCH | 100 |
| GUEST | 20,413 |
| EMPLOYEE | 6,148 |
| BRIDGE_EMPLOYEE_HIERARCHY | 20,238 |
| DATE | 1,096 |
| TIME | 24 |
| JUNK | 12 |

The checks were also tested on a broken warehouse. One rating of STAY_FACT was changed and the current flag of EMP0101 was
removed. `03_verify.py` reported 4 FAIL lines and ended with an error; after the values were restored, every check passed.

## 10. Known data issues and how the ETL handles them

The ETL tolerates and reports these properties of the generated source data; it never changes the source.

- **Requests dated before the hire date.** 117,073 of 159,517 requests are dated before the handling employee's
  DateOfAcceptance. 2,162 employees are accepted after 2024-12-31, and 2,043 of them handle requests logged before that date.
  - Every employee gets its first EMPLOYEE version even when it starts after the reference date.
  - Such a request takes the nearest (= earliest) version of its employee: 105,295 requests in the initial run and 11,778 in
    the incremental run.
  - The verification checks that this fallback is used only when no version is valid on the request date.
- **The same issue in the hierarchy.** 715 stints start before the boss's first stint, so the bridge links such a version to
  the boss's earliest version (38 edges).
- **Managers in FLAT_TABLE2.** The Task 4 view takes only the manager versions valid on the request date. A request dated
  before its managers were hired therefore has no HotelManager (60,732 requests) or DepartmentManager (85,948 requests). The
  view was not changed; the counts are reported by `check_flat_tables.sql`.
- **Guests age between runs.** The age band of a guest moves between the initial and the incremental run, which creates 413 new
  GUEST versions. Stays loaded earlier keep the old version.

## 11. Assumptions and known limits

None of these cases changes the loaded data. The order of runs is guarded; the others are documented instead of handled.

- **Complete records.** The ETL assumes that a request is resolved when it is loaded and that a stay has its survey at
  check-out. The design requires both (Id_ResolutionDate and the three ratings are NOT NULL), and the process specification
  calls the survey a mandatory form filled in after check-out. The source has 0 requests without a resolution time, 0 stays
  without a survey and 0 empty ratings. If the assumption broke:
  - a request without a resolution time would stop the request load (THROW 50071, the transaction is rolled back);
  - a stay whose survey arrives after its period was loaded would never be loaded, because only the stays checked out in the
    period are read.
  A production ETL would load only finished records up to `--to` that are not loaded yet, so a late one is picked up by the next
  run.
- **Order of runs (guarded).** The periods and the csv versions must be loaded in time order. Without a guard, an older period
  after a newer one would give the guests the age band of the older date (a test run created 413 wrong GUEST versions this
  way), and an older csv after a newer one would leave the versions of the later stints without a csv row. The extract step
  therefore stops before anything is loaded:
  - error 50037 when `--to` is earlier than the newest check-out or request date already in the facts;
  - error 50038 when the csv lacks a position stint (EmployeeID + date of acceptance) that EMPLOYEE already holds.
  Both were tested on the fully loaded warehouse (`--to 2024-12-31` and `--csv 1`); the warehouse stayed unchanged and the
  verification still passed.
- **EMPLOYEE attributes that do not create versions.** Only a new stint, a WorkExperience band and a reporting-line change start
  a version. A change of surname or education without a new csv row is reported, not versioned (the csv has none). AgeCategory
  is the band on the version's ValidFrom: 12,152 requests are dated when their employee was already in another age band, but
  10,479 of them are dated before the employee was hired (§10), where no version can help; 1,673 (about 1 %) fall inside a
  version.
- **The 5-year WorkExperience boundary.** The ETL switches to `more than five years` on the fifth anniversary; the Task 4 view
  computes full years and switches one year later. The longest tenure on any request is 2.3 years, so no row is affected.
