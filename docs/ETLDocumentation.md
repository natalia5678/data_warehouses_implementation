# ETL Documentation – Marble Guest Request Data Warehouse

Data Warehouses, Task 5 "ETL – Part I": the initial and incremental ETL process that fills `MarbleGuestRequestDW`.

1. Architecture
2. Generating DATE, TIME and JUNK
3. Loading the other dimensions (SCD2: GUEST, EMPLOYEE, hierarchy bridge)
4. Loading the facts
5. Loading the flat tables and their measures

How to run the scripts is described in `etl_process_scripts/README.md`.

---

## 1. Architecture

![ETL architecture](images/etl_architecture.svg)

The structure follows the course sample project (john-book): the same folders, step and script names (with our tables), the
same Python runner and the same T-SQL techniques.

- **Containers** (`docker-compose.yml`): `mssql-source-db` (port 1434) holds the source database `MarbleGuestRequest`,
  `mssql-db` (port 1433) holds the warehouse `MarbleGuestRequestDW`, `cube-core` (port 4000) is the Task 4 semantic layer.
  `data_sources/` and `etl_process_scripts/` are mounted in both SQL Server containers.
- **Sources** (`data_sources/`): the generated data is split at 2024-12-31 into two snapshots, like the sample's numbered
  files. `1.MarbleGuestRequest.sql` + `1.hotel_*.csv` are the state at the cutoff; `2.MarbleGuestRequest.sql` adds the later
  stays, requests and surveys, and `2.hotel_employees.csv` adds the promotion of EMP0101 to Head Manager on 2025-01-02.
- **Python** (`orchestration/`, standard library only): `utils/utils.py` runs `sqlcmd` through `docker exec` and stops on the
  first error; `00_` cleans the warehouse, `01_` loads source dumps, `02_ETL.py` runs the ETL steps, `03_verify.py` runs the
  checks.
- **Reading the source.** The step `link_source` creates the linked server `MARBLESRC` to the source instance. Partial reads
  (with the period filter and joins) use `OPENQUERY`, so they run on the source server; small tables read whole (BRANCH,
  ROOM, GUEST, EMPLOYEE) use four-part names. The source gets no temporary tables. Only the two csv files of `hotel_data.csv`
  are copied by `BULK INSERT` into `temp_CsvBranch` / `temp_CsvEmployee`, typed and validated, and dropped by the last step.

**Steps of `02_ETL.py`** (one T-SQL script each, in `etl/`):

| Group | Steps |
|---|---|
| extract | `link_source`, `extract` (csv files → `temp_` tables) |
| dimensions | `disable_dimensions`; `time`, `date`, `junk`; `load_hotel_branch`, `load_room`, `load_stay_profile`; `load_guest`, `load_employee`; `load_employee_hierarchy`; create the dimension keys, indexes and foreign keys; `enable_dimensions` |
| facts | `disable_facts`; `load_stay`, `load_guest_request`; create the columnstore and nonclustered indexes and foreign keys; `enable_facts` |
| flat | `flat_table` |
| cleanup | `delete_temporary` |

As in the sample, constraints and nonclustered indexes are switched off before the loads and rebuilt and re-validated after
them, with the names of the Task 4 scripts `04_*`. The ETL works on both warehouse layouts and detects the partitioned one by
the column `STAY_FACT.CheckoutDate` / `GUEST_REQUEST.RequestDate`.

**Initial and incremental load: one pipeline.** The two loads differ only in the arguments:

```powershell
python orchestration/02_ETL.py --to 2024-12-31 --csv 1      # initial
python orchestration/02_ETL.py --from 2025-01-01 --csv 2    # incremental
```

`--from` / `--to` select the stays **checked out** and the requests **logged** in the period; `--csv N` selects the version of
`hotel_data.csv`. Every script is idempotent (`INSERT … WHERE NOT EXISTS` on the business key, keys created only when
missing), so a rerun of a period inserts 0 rows. The extract step stops when an older period or csv follows a newer one.

Every load script uses the sample's pattern: a `THROW` guard when a prerequisite step is missing, `BEGIN TRY / BEGIN
TRANSACTION … COMMIT / CATCH: ROLLBACK; THROW` (a failed step leaves the warehouse unchanged), and a final row-count report.

The solution was verified on the generated data with `03_verify.py` (seven check scripts) after the initial and the
incremental load on both layouts: 65 / 68 checks passed, 0 failed. The reports are in `docs/verification/`.

## 2. Generating DATE, TIME and JUNK

These dimensions are generated, not copied. Each script inserts only the missing rows, and `02_ETL.py` skips it when the
dimension is complete. The keys are `IDENTITY` columns; the facts look rows up by `[Date]`, `[Hour]` and `Category`.

**TIME** (`create_load_time_dimension.sql`): the hours 0–23, inserted in order, so `Id_Time` equals the hour. TimeOfDay:
Morning 6–11, Afternoon 12–16, Evening 17–21, Night 22–5.

**DATE** (`create_load_date_dimension.sql`)

- **Range:** whole years, from 1 January of the earliest to 31 December of the latest date the facts of the run will
  reference (check-in, check-out, request and resolution dates, read from the source with one `OPENQUERY`). The initial run
  creates 2023-01-01 … 2025-12-31 (1,096 days), because 8 requests logged on 2024-12-31 were resolved in January 2025.
- **Attributes:**

| Column | Rule |
|---|---|
| Year, Month, MonthNo | from the date |
| DayOfWeek, DayOfWeekNo | 1 = Monday … 7 = Sunday: `DATEDIFF(DAY, '19000101', date) % 7 + 1`, independent of `SET DATEFIRST` |
| Holiday | New Year's Day, Epiphany, Easter (Sunday and Monday, Gauss/Meeus algorithm), Labor Day, Constitution Day, Corpus Christi (Easter + 60), Assumption of Mary, Halloween, All Saints' Day, Independence Day, Christmas, New Year's Eve; otherwise `None` |
| WorkingDay | `weekend` on Saturdays, Sundays and public holidays (not Halloween and New Year's Eve), otherwise `working day` |
| Vacation | `winter holiday` 23 Dec – 6 Jan and 15 Jan – end of February, `summer holiday` July–August, otherwise `non-holiday` |

**JUNK** (`create_load_junk_dimension.sql`): one row per request category, the 12 categories of the specification. The script
also reports source categories outside this list.

All three are identical to the Task 4 samples `bulk/TIME.csv`, `bulk/DATE.csv`, `bulk/JUNK.csv`.

## 3. Loading the other dimensions

### 3.1 HOTEL_BRANCH, ROOM, STAY_PROFILE

The design keeps no history for these dimensions, so, like the sample's simple dimensions, they are **insert-only**: a new
business key is inserted, an existing row is never changed.

| Dimension | Business key | Columns ← source | Rows |
|---|---|---|---|
| HOTEL_BRANCH | BranchID | BranchName ← `BRANCH`; City, Address, PostalCode, YearOpened ← `hotel_branches.csv` | all; stops with an error when a branch is in only one of the two sources |
| ROOM | RoomID | RoomNumber, ApartmentType ← `ROOM` | all |
| STAY_PROFILE | StayID | MealOffer ← `STAY` | stays checked in or checked out in the period and the stays of its requests, so both facts find their profile |

### 3.2 SCD2 – common rule

Both SCD2 dimensions use a **reference date** `@Ref` = `--to`, but not later than the newest date in the source:
2024-12-31 for the initial run and 2025-04-06 for the incremental one. Existing rows are never deleted and their attributes
never change; only the SCD2 columns (`IsCurrent`, `ValidTo`) of old versions are updated.

### 3.3 GUEST – SCD2 with IsCurrent (`load_guest_dimension.sql`)

- Tracked attributes: FirstName, LastName, Email, PhoneNumber, DateOfBirth and **AgeCategoryGuest** (computed from DateOfBirth
  as of `@Ref`).
- A new GuestID → a new row with `IsCurrent = 1`.
- A change of any tracked attribute → the current row gets `IsCurrent = 0` and a new row with `IsCurrent = 1` is inserted.

The guests do not change in the data, but they grow older: the incremental run created **413** versions for guests who
entered a new age band. Example, guest 136 (born 1985-03-15):

| Id_Guest | AgeCategoryGuest | IsCurrent | Stays in STAY_FACT |
|---|---|---|---|
| 136 | from 30 to 40 | 0 | 8, loaded by the initial run |
| 20001 | from 40 to 50 | 1 | 1, loaded by the incremental run |

Fact rows are never updated, so older stays keep the version that was current when they were loaded.

### 3.4 EMPLOYEE – SCD2 with ValidFrom / ValidTo / IsCurrent (`load_employee_dimension.sql`)

Source: `hotel_employees.csv`, one row per **stint** (an employee's period on one position: Role, Education, date of
acceptance, date of birth, Boss); names are checked against the source table `EMPLOYEE`.

A new version (row) starts:

- with every **new stint** (a new csv row), on its date of acceptance;
- when the **WorkExperience** band changes: `up to one year` from the acceptance, `between one and five years` from + 1 year,
  `more than five years` from + 5 years (as in the sample, work experience is part of the version);
- when the **reporting line** changes: a manager above the employee starts a new stint. The Boss is not a column, but it decides
  the version's place in the hierarchy bridge, and each version must have one path to the top (in the sample the boss is
  part of the seller's version as well).

AgeCategory is computed as of ValidFrom. **ValidTo** = the next version's ValidFrom − 1 day; the last version is open
(`9999-12-31`, the DDL default) and has `IsCurrent = 1`. A version is created once its ValidFrom ≤ `@Ref`; every employee
gets at least its first version.

Differences from the relational design: ValidFrom is the day the change takes effect, not the ETL launch date (the initial
load holds two years of history); WorkExperience is part of the version instead of being computed per request (the lookup of
§4 gives each request the band valid on its day); the open end is `9999-12-31` instead of the example 2026-12-31.

| Run | Versions inserted | Versions closed | Total |
|---|---|---|---|
| initial | 5,463 | 0 | 5,463 (5,050 employees) |
| incremental | 685 (EMP0101's promotion, 680 work-experience changes, 4 reporting-line changes) | 684 | 6,148 |

**Example – the promotion of EMP0101** (only in `2.hotel_employees.csv`):

| Id_Employee | Role | ValidFrom | ValidTo after the initial run | ValidTo after the incremental run | IsCurrent now |
|---|---|---|---|---|---|
| 164 | Receptionist | 2024-09-07 | 9999-12-31 | 2025-01-01 | 0 |
| 5475 | Head Manager | 2025-01-02 | – | 9999-12-31 | 1 |

**Example – a reporting-line version.** EMP2501 reports to EMP0101. From 2025-01-02 its boss is a Head Manager, so EMP2501
gets a new version with the same attributes:

| Id_Employee | ValidFrom | ValidTo | Path to the top | HotelManager in FLAT_TABLE2 |
|---|---|---|---|---|
| 2827 | 2024-12-11 | 2025-01-01 | EMP0101 (Receptionist) → EMP0001 Riley Morgan | Riley Morgan |
| 5813 | 2025-01-02 | 9999-12-31 | EMP0101 Matthew Bradshaw (Head Manager) | Matthew Bradshaw |

### 3.5 BRIDGE_EMPLOYEE_HIERARCHY (`load_employee_hierarchy_bridge.sql`)

- **Direct edges:** an employee version is linked to every version of its boss (from the csv row of its stint) whose validity
  overlaps it. Because of the reporting-line rule these are versions of one person in one position.
- **Closure:** a recursive CTE builds every (manager, employee) pair with its `DepthDistance`, including the depth-0 row of
  every version; a pair reached on two paths keeps the smallest depth.
- **Flags:** `IsTopFlag` = the manager has no boss, `IsBottomFlag` = the employee has no subordinates.
- In the generated data many employees are hired before their boss; a version with no overlapping boss version is linked to
  the boss's earliest version (38 edges).

New versions change the edges of older ones, so the bridge is **rebuilt** on every run (TRUNCATE + INSERT in one transaction):
17,290 rows after the initial run, 20,238 after the incremental one.

## 4. Loading the facts

Both loads follow the sample's `load_book_sale_fact.sql`: the new rows of the period are read in one `OPENQUERY` (the source
does the joins), counted, and inserted with **one** `INSERT … SELECT WITH (TABLOCK)` ordered by date, joined to every
dimension. If fewer rows are inserted than expected, a surrogate key was not found: the script stops with `THROW` and the load
is rolled back. Rows already loaded are skipped by SurveyID / RequestID.

**STAY_FACT** (`load_stay_fact.sql`) – a stay is loaded in the period of its **check-out**, when it is complete (survey filled
in, all requests logged), so a loaded row never has to change.

| Column | Rule |
|---|---|
| Id_StayProfile, Id_Room | by StayID, RoomID |
| Id_CheckinDate, Id_CheckoutDate | DATE by the date part of CheckinDate / CheckOutDate |
| Id_Guest | the current GUEST version at load time |
| Id_Branch | via the branch of the stay's room |
| SurveyID | degenerate dimension |
| LengthOfStayDays | `DATEDIFF(DAY, CheckinDate, CheckOutDate)` |
| TotalRequestsCount, TotalComplaintsCount | requests of the stay; complaints = equipment issue, loud neighbor complaint, bad service complaint, other complaint |
| OverallRating, StaffRating, ResponseRating | from SURVEY |
| StayCount | 1 |

**GUEST_REQUEST** (`load_guest_request_fact.sql`) – a request is loaded in the period of its RequestTime.

| Column | Rule |
|---|---|
| Id_StayProfile, Id_Room, Id_Branch | the request's stay, its room and branch |
| Id_RequestDate, Id_ResolutionDate, Id_Time | DATE by the date part of RequestTime / ResolutionTime, TIME by the hour of RequestTime |
| Id_Employee | the EMPLOYEE **version valid on the request date** (see below) |
| Id_Junk | by Category |
| RequestID | degenerate dimension |
| ResponseTimeMinutes | `DATEDIFF(MINUTE, RequestTime, ResolutionTime)` |
| ManagerInterventionCount, RequestCount | 1 / 0 from ManagerIntervention; 1 |

**Employee version.** `CROSS APPLY … TOP (1)` takes the employee's version ordered by its distance in days from the request
date (0 inside the version), so a request gets the role and work experience valid on its day. In the generated data 117,073
requests are dated before their employee's acceptance date; they take the nearest (first) version, the sample's "nearest
stint" rule.

| Run | STAY_FACT | GUEST_REQUEST |
|---|---|---|
| initial | 79,638 | 127,232 |
| incremental | + 20,362 | + 32,285 |
| rerun of a period | 0 | 0 |

## 5. Loading the flat tables and their measures

Task 4 created the views `FlatTable` (one row per stay) and `FlatTable2` (one row per request) and their physical copies
`FLAT_TABLE` / `FLAT_TABLE2`. The step `flat_table` (`load_flat_table.sql`) reloads the copies on every run:
`TRUNCATE`, one `INSERT … SELECT WITH (TABLOCK)` from the view ordered by date, then `REORGANIZE` of the columnstore index.
They are rebuilt, not appended, because rows loaded earlier can change (the bridge, and with it a request's managers, is
rebuilt on every run).

| Derived column | Rule (in the views) |
|---|---|
| StayRequestVolumeCategory | `No Requests`, `1-3 Requests`, `More than 3 Requests` from TotalRequestsCount |
| BranchOpeningCategory | age of the branch: `Legacy (+15 years)`, `Modern (5-15 years)`, `New (up to 5 years)` |
| WorkExperience (FLAT_TABLE2) | from DateOfAcceptance on the request date |
| HotelManager, DepartmentManager (FLAT_TABLE2) | from the bridge: the top manager and the department head on the path to the employee, valid on the request date |

**Measures** of the business goals, computed in Cube on top of the flat views:

- `OverallSatisfactionDeltaMoM` = AVG(OverallRating)[month] − AVG(OverallRating)[previous month], by check-out month; the goal
  is met when it is ≥ 0.1.
- `ResponseTimeImprovementMoM` = (AVG(ResponseTimeMinutes)[previous month] − AVG(ResponseTimeMinutes)[month]) /
  AVG(ResponseTimeMinutes)[previous month] × 100, by request month; the goal is met when it is ≥ 2.

On the loaded warehouse both measures were computed in Cube and with an independent SQL query on the flat tables, with equal
results (for example, February 2025: satisfaction delta +0.053, response time improvement 1.87 %).
