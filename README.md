# Marble Guest Request – data warehouse and semantic layer

Implementation of the **Marble Guest Request** data warehouse (SQL Server) and its **Cube Core** semantic layer, following
the requirements specification, the relational design and the semantic layer design of the project. The warehouse
covers the hotel guest stay, request handling and post-stay survey process (source system `MarbleGuestRequest` plus
`hotel_data.csv`).

The project structure, the load approach and the index pipeline follow the course template (`john-book`).

## What is implemented (assignment checklist)

| Subtask | Where |
|---|---|
| 1. Relational model of the DW (facts `STAY_FACT`, `GUEST_REQUEST`; dimensions `STAY_PROFILE`, `ROOM`, `HOTEL_BRANCH`, `EMPLOYEE` (SCD2), `GUEST` (SCD2), `DATE`, `TIME`, `JUNK`; bridge `BRIDGE_EMPLOYEE_HIERARCHY`). Every surrogate key is an `IDENTITY` column. | `dw_creation_scripts/*/01_*create_tables.sql`, `02_*extended_properties.sql` |
| 2. Sample data and its load (validation only) | `bulk/*.csv`, `dw_creation_scripts/*/03_*bulk_load.sql` |
| 3. Flat tables as non-materialized views and as "normal" tables | `05_*flat_table_view.sql` (`dbo.FlatTable`, `dbo.FlatTable2`), `06_*flat_table.sql` (`dbo.FLAT_TABLE`, `dbo.FLAT_TABLE2`) |
| 4. Partitioned and non-partitioned versions with indexes | `dw_creation_scripts/without_partitions/`, `dw_creation_scripts/with_partitions/` |
| 5. Semantic layer | `cube/schema/hotel_guest_request.cube.yml` |
| 6. Queries for Cube Playground (saved for the presentation) | `queries/cube_playground/*.json`, SQL cross-check in `queries/analytical_queries.sql` |
| Bonus: recursive hierarchy | `BRIDGE_EMPLOYEE_HIERARCHY` built recursively in `03_*bulk_load.sql`, flattened in `FlatTable2`, exposed by the `EmployeeHierarchy`/`Manager` cubes ([check](#check-the-recursive-hierarchy-in-playground)) |
| Bonus: fanout problem | `Stay` → `GuestRequest` one-to-many join with primary keys ([check](#check-fanout-in-playground)) |

## Project layout

- `docker-compose.yml` – SQL Server 2025 (warehouse `mssql-db`, source database `mssql-source-db`) and Cube services.
- `bulk/` – sample CSV files loaded by the `03_` scripts (mounted at `/dw_data/bulk` in the SQL Server container).
- `dw_creation_scripts/without_partitions/` – warehouse without partitioning.
- `dw_creation_scripts/with_partitions/` – warehouse with monthly partitions of both fact tables and both flat tables.
- `cube/schema/` – Cube semantic model.
- `queries/` – Cube Playground queries (JSON) and their SQL cross-check.
- `data_sources/` – the source data for the ETL: the `MarbleGuestRequest` database (schema and INSERT snapshots) and
  `hotel_data.csv` (two csv files per snapshot). Only the schema and the Python scripts are in the repository; the data
  files are generated locally, see [Generate the source data](#generate-the-source-data).
- `etl_process_scripts/` – the ETL process (Python orchestration and T-SQL scripts), see [ETL](#etl).

## Sample data (`bulk/`)

The CSV files are staging extracts with business keys only; no surrogate key appears in them. The values are formatted
exactly like the output of the MarbleGuestRequest data generator (`generate_data.py`):

| CSV | Source (generator output) | Format |
|---|---|---|
| `HOTEL_BRANCH.csv` | `hotel_branches.csv` + `branch.bulk` | `BranchID` 1..n, `Marble <city>` names, 5-digit postal codes, `YearOpened` |
| `ROOM.csv` | `room.bulk` | `R00001`, `FK_BranchID`, door numbers `101, 102, …` (30 per floor), `Standard/Deluxe/Superior` |
| `GUEST.csv` | `guest.bulk` | `GuestID` (source identity), 11-digit phone numbers, `YYYY-MM-DD` dates |
| `EMPLOYEE.csv` | `hotel_employees.csv` + `employee.bulk` | `EMP0001`, roles, education, `Boss` (`BossEmployeeID`, empty for Head Managers), one row per SCD2 version |
| `STAY_PROFILE.csv`, `STAY_FACT.csv` | `stay.bulk` + `survey.bulk` | `STAY0000001`, `SUR0000001`, `YYYY-MM-DD HH:MM:SS` check-in/out, ratings 1–10 |
| `GUEST_REQUEST.csv` | `request.bulk` | `REQ00000001`, category, `YYYY-MM-DD HH:MM:SS` request/resolution time, `ManagerIntervention` 0/1 |
| `DATE.csv`, `TIME.csv`, `JUNK.csv` | generated before the ETL | calendar 2023-01-01 – 2025-12-31 (the generator's range), hours 0–23, the 12 request categories |

The load script derives everything else as described in the relational design: `Id_*` keys come from `IDENTITY` and are
resolved by business-key lookups (the employee version valid on the request date for SCD2), `ResponseTimeMinutes =
DATEDIFF(minute, RequestTime, ResolutionTime)`, `LengthOfStayDays`, `TotalRequestsCount` and `TotalComplaintsCount` are
aggregated from the requests, the hour comes from `RequestTime`, and the bridge is built recursively from the `Boss` column.

Scenarios included in the sample (November 2024 – February 2025; the "current month" in the saved queries is
**February 2025**):

- SCD2 employee change like the generator's T2 changes: `EMP0012` moves from Housekeeper to Receptionist on
  2025-01-02 (new role, date of acceptance and supervisor). Requests before that date use the old version.
- SCD2 guest change: guest 3 changed the e-mail address (historical version kept with `IsCurrent = 0`).
- A T2 new hire (`EMP0017`, 2025-01-15), a group stay (two guests in one room), stays with no requests, a stay with
  more than 3 requests, complaints with and without Head Manager intervention, room service during Christmas and the
  winter holidays, weekend requests in the current month, and branches of every opening category.

## Getting started

### Requirements

- Docker and Docker Compose.
- A SQL Server client that supports `GO` batches (SQL Server Management Studio, Azure Data Studio or `sqlcmd`).
- Free local ports 1433, 1434 (source database for the ETL) and 4000.
- Python 3 (standard library only) for the ETL; the data generator also needs Faker (`requirements.txt`).

### Start the services

```sh
docker compose up -d
```

Connect to `localhost,1433` with SQL Server authentication: user `sa`, password `Kaladin123@kaladin!` (local demonstration
credentials only).

### Create and load the warehouse

Choose **one** of the two script directories and run the scripts against a fresh server (the load requires empty tables).

`dw_creation_scripts/without_partitions/`:

1. `01_create_tables.sql`, `02_extended_properties.sql`, `03_bulk_load.sql`.
2. The creation sections of `04_dimensions_constraints_and_indexes.sql`, then of `04_facts_constraints_and_indexes.sql`
   (see below).
3. `05_flat_table_view.sql`, then optionally `06_flat_table.sql` (physical flat tables).

`dw_creation_scripts/with_partitions/`:

1. `00_prepare_partitions.sql`, `01_0_create_tables.sql`, `01_01_fact_CCI_partitioned.sql` (the partitioned columnstore
   indexes must exist before the load).
2. `02_0_extended_properties.sql`, `03_0_bulk_load.sql`.
3. The creation sections of the two `04_0_` scripts (dimensions first), then `05_0_flat_table_view.sql` and optionally
   `06_0_flat_table.sql`.

### Indexes and the `04_` scripts

The `04_` files are collections of SQL sections used at different points of an ETL process, not steps to run in full.
They follow the initial loading pipeline from the lab:

1. Load the dimensions.
2. Create the clustered PK indexes on the `IDENTITY` keys and the nonclustered business-key indexes. These are unique,
   except for the SCD2 keys.
3. Add the FKs of the bridge.
4. Load the facts.
5. Create the fact clustered columnstore index (CCI), ordered by date.
6. Create the nonclustered PKs, the FK constraints and the nonclustered indexes on the fact FKs and degenerate dimensions.

For an incremental load, run the *Disable* sections before loading and the *Rebuild* sections afterwards. The rebuild
also `REORGANIZE`s the CCI to compress the new delta rowgroups.

Differences of the partitioned version:

- Partition function `PF_MONTHLY_DATE` and scheme `PS_MONTHLY_DATE` split the data into monthly partitions for
  2023–2025. They are monthly because both business objectives and most questions compare the current month with the
  previous one.
- `STAY_FACT` is partitioned on `CheckoutDate`, the survey month. `GUEST_REQUEST` is partitioned on `RequestDate`.
  Both columns are added to the facts for this purpose.
- The CCIs are created on the partition scheme before the load.
- PKs include the partitioning column, and every nonclustered index is partition-aligned.
- The views project the fact partitioning columns so that date filters eliminate partitions.

### Flat tables

`dbo.FlatTable` (stays) and `dbo.FlatTable2` (requests) are non-materialized views. They contain the dimensions of the
semantic layer design, plus:

- `StayRequestVolumeCategory`.
- `BranchOpeningCategory`, computed for the age of the branch on the event date.
- `WorkExperience`, recalculated on the request date.
- The 3-level management hierarchy `HotelManager → DepartmentManager → EmployeeID`, flattened from the recursive bridge
  using the manager versions valid on the request date.

`06_` materializes them as `dbo.FLAT_TABLE` / `dbo.FLAT_TABLE2`. It loads the history, builds the ordered CCI, appends
the 2025 increment and runs `REORGANIZE`.

## ETL

The ETL process (initial and incremental load) reads the source database `MarbleGuestRequest` (container
`mssql-source-db`, port 1434) through a linked server and the two csv files of `hotel_data.csv`, and loads the warehouse
created by either variant of `dw_creation_scripts/` (without the `03_` sample load; the ETL creates the keys and indexes of
the `04_` scripts itself). The run procedure, every step and every flag are described in
[`etl_process_scripts/README.md`](etl_process_scripts/README.md). In short, from the `etl_process_scripts` folder:

```powershell
python orchestration/00_clean_data_warehouse.py
python orchestration/01_load_data_into_data_sources.py 1.MarbleGuestRequest.sql
python orchestration/02_ETL.py --to 2024-12-31 --csv 1        # initial load
python orchestration/01_load_data_into_data_sources.py 2.MarbleGuestRequest.sql
python orchestration/02_ETL.py --from 2025-01-01 --csv 2      # incremental load
python orchestration/03_verify.py                             # verification (PASS / FAIL per check)
```

The verification reports of this scenario on both warehouse layouts are in `docs/verification/`.

### Generate the source data

The generated files are too big for GitHub (more than 100 MB per file), so they are listed in `.gitignore` and everyone
generates them locally. Do this once before loading the source database, from the root folder of the repository:

```powershell
pip install -r requirements.txt
New-Item -ItemType Directory -Force data_sources/generated_data
cd data_sources/generated_data
python ../generate_data.py
Move-Item -Force hotel_*.csv ..
cd ../..
python data_sources/split_snapshots.py
```

1. `generate_data.py` writes its files to the current folder: the `.bulk` files stay in `data_sources/generated_data/`, the
   two csv files are moved to `data_sources/`. It generates 1,000,000 stays and surveys and 1,599,556 requests.
2. `split_snapshots.py` splits them at 2024-12-31 into the files used by the ETL: `1.` / `2.MarbleGuestRequest.sql`,
   `1.` / `2.hotel_branches.csv` and `1.` / `2.hotel_employees.csv`.

About 1.2 GB of free disk space is needed. The random seed and the Faker version are fixed, so everyone gets the same data.
The reports in `docs/verification/` and the examples in the documentation (e.g. EMP0101) come from the earlier, smaller data
set (100,000 stays, 159,517 requests).

## Semantic layer (Cube)

Open the Playground at <http://localhost:4000> after creating the views. The model `cube/schema/hotel_guest_request.cube.yml`
contains:

- **`Stay`** (Fact 1, `dbo.FlatTable`) – stays, length of stay, requests and complaints per stay, average overall, staff
  and response ratings, complaint percentage, and the KPI measures `previousMonthAverageOverallRating`,
  `overallSatisfactionDeltaMoM` and `overallSatisfactionTargetMet` (≥ +0.1).
- **`GuestRequest`** (Fact 2, `dbo.FlatTable2`) – requests, response time, manager interventions and their ratio,
  complaints, and the KPI measures `previousMonthAverageResponseTimeMinutes`, `responseTimeImprovementMoM` and
  `responseTimeTargetMet` (≥ 2 %).
- **`EmployeeHierarchy`** (bridge) and **`Manager`** – the recursive hierarchy.
- All dimensions and hierarchies of the semantic layer design.

To use the physical tables, change `sql_table` to `dbo.FLAT_TABLE` / `dbo.FLAT_TABLE2`.

KPI queries need a time dimension (`Stay.checkoutDate` or `GuestRequest.requestDate`) with **month** granularity and full
calendar-month date ranges. Don't filter on the year/month string dimensions, because that also cuts the previous month
out of the time shift. Multi-stage time shifts need Cube's Tesseract planner (`CUBEJS_TESSERACT_SQL_PLANNER=true` in
`docker-compose.yml`).

### Saved Playground queries

`queries/cube_playground/` holds one JSON query per question. Build each one in the Playground by selecting the listed
measures, dimensions, time dimension and filters. Alternatively, paste the JSON into the Playground's JSON query editor.
`queries/analytical_queries.sql` contains the same questions in SQL for cross-checking.

| File | Question | Expected result on the sample data |
|---|---|---|
| `ap1_q1_…` | Avg response time by category, month vs previous months | per category and month |
| `ap1_q2_…` | Request volume weekend vs weekday (current month) | weekend 3, working day 4 |
| `ap1_q3_…` | Head Manager intervention ratio by apartment type | Standard 27.27 %, Deluxe 16.67 %, Superior 12.50 % |
| `ap1_q4_…` | Response time by branch / opening year, current and previous month | per branch and month |
| `ap1_q5_…` | Avg resolution time by category and work experience | per category and experience band |
| `ap2_q1_…` | Avg overall rating by apartment type (current month) | Deluxe 8.50, Superior 8.50, Standard 7.00 |
| `ap2_q2_…` | Satisfaction with vs without requests | No Requests 8.00, 1-3 Requests 7.27, More than 3 Requests 6.00 |
| `ap2_q3_…` | Overall rating by meal offer | Breakfast and Supper 8.33 … None 6.75 |
| `ap2_q4_…` | Avg staff rating by role handling the requests (fanout-safe) | Housekeeper 7.75, Kitchen staff 7.67, Receptionist 7.30, Technician 7.00 |
| `ap2_q5_…` | Avg overall rating by city | West Jonathan 7.75, North David 7.67, Lake Melissatown 6.60 |
| `ap2_q6_…` | Complaint percentage by branch / opening year | 2005: 17.65 %, 2018: 66.67 %, 2022: 0 % |
| `kpi1_…` | OverallSatisfactionDeltaMoM | Dec +2.00 (met), Jan −2.50 (missed), Feb +1.70 (met) |
| `kpi2_…` | ResponseTimeImprovementMoM | Dec −57.89 % (missed), Jan −24.50 % (missed), Feb +49.05 % (met) |
| `tq01_…` – `tq10_…` | Typical questions of the requirements specification | e.g. 5 room-service deliveries in holiday periods, 5 of 7 complaints needed the Head Manager, top staff this quarter `EMP0012` (3) |
| `hier1_…`, `hier2_…` | Recursive hierarchy | see below |
| `fanout1_…`, `fanout2_…` | Fanout check | see below |

### Check the recursive hierarchy in Playground

`BRIDGE_EMPLOYEE_HIERARCHY` is the transitive closure of the `Boss` relationship. It is built by a recursive CTE over the
SCD2 employee versions: an employee version is linked to every boss version whose validity overlaps its own. The sample
produces 41 paths: 18 self rows, 15 direct and 8 indirect.

Run `hier1_requests_in_each_manager_subtree.json`. It returns `GuestRequest.requests` by `Manager.managerName` with the
filter `EmployeeHierarchy.depthDistance > 0`, so each manager gets the requests handled anywhere below them:

- Head Managers: Jennifer Taylor **17**, Brian Martinez **6**, Sarah Lewis **2**.
- Department managers: Christopher Anderson **5**, Amanda Harris **4**, Matthew Thomas **3**, Laura Robinson **3**,
  Daniel Walker **2**, Kevin Clark **1**.

Because of the SCD2 change, `EMP0012`'s request from December counts under Matthew Thomas (Housekeeper manager), and
the 2025 ones count under Christopher Anderson (Receptionist manager). `hier2_…` drills down the flattened
`HotelManager → DepartmentManager → EmployeeID` hierarchy.

### Check fanout in Playground

A stay has many requests, so combining `Stay` measures with `GuestRequest` members repeats every stay once per request
in a plain SQL join. Both cubes declare a primary key (`stayKey`, `requestKey`), and `Stay` joins `GuestRequest` as
`one_to_many`. With that, Cube aggregates `Stay` measures over distinct stays.

`STAY0000005` has three requests: two handled by receptionists and one by a technician. It has `StaffRating` 9.

1. Run `fanout1_baseline_one_stay.json` (measures `Stay.stays`, `Stay.totalRequests`, `Stay.averageStaffRating`, filter
   `Stay.stayId = STAY0000005`): **1 stay, 3 requests, 9.00**.
2. Run `fanout2_same_stay_filtered_by_request_roles.json`. It adds the filter `GuestRequest.role` equals
   `Receptionist`, `Technician` and no `GuestRequest` dimension. The result must still be **1 stay, 3 requests,
   9.00**. A naive join gives **3 stays and 9 requests**; the last block of `queries/analytical_queries.sql` shows both
   SQL versions.

The same protection keeps `ap2_q4_…` correct. Grouped by role, each stay is counted once per role:

- Correct: Receptionist **10 stays, 7.30**; Kitchen staff **3 stays, 7.67**.
- Naive join: Receptionist 14 "stays", 7.29; Kitchen staff 4 "stays", 8.00.

### Stop the services

```sh
docker compose down
```

The SQL Server data remains in the `mssql_data` volume.
