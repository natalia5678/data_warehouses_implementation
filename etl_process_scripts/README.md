# ETL: MarbleGuestRequest + hotel_data.csv -> MarbleGuestRequestDW

## Initial conditions
- docker compose is running, with the containers of the source database (`mssql-source-db`, port 1434) and of the data
  warehouse (`mssql-db`, port 1433)
- the data warehouse `MarbleGuestRequestDW` is created with one of the two variants of `dw_creation_scripts/` (tables,
  extended properties, the views of `05_` and the flat tables of `06_`; the sample load `03_` and the `04_` scripts are not
  needed, the ETL creates the keys and indexes itself)

## Procedure for running the ETL process (Extract, Transform, Load) for the data warehouse

0. Check that you are in the `etl_process_scripts` folder.
1. Run `orchestration/00_clean_data_warehouse.py`, which runs `data_warehouse_cleaning/clean_data_warehouse_data.sql`. This script cleans the data warehouse from all data:
   ```powershell
   python orchestration/00_clean_data_warehouse.py
   ```
2. Run `orchestration/01_load_data_into_data_sources.py`, which runs `load_data_into_datasources/load_database_marble_guest_request.sql`. This script loads data into the MarbleGuestRequest database:
   ```powershell
   python orchestration/01_load_data_into_data_sources.py 1.MarbleGuestRequest.sql
   ```
   (to load T1 use 1.MarbleGuestRequest.sql | to load T2 on top of T1 use 2.MarbleGuestRequest.sql | into an empty source use 1.MarbleGuestRequest.sql 2.MarbleGuestRequest.sql)

3. Run `orchestration/02_ETL.py`, which runs the `.sql` scripts from the `etl` folder described in the next section. These scripts run the whole ETL process:
   ```powershell
   python orchestration/02_ETL.py --to 2024-12-31 --csv 1
   ```
   (initial load T1: `--to 2024-12-31 --csv 1` | incremental load T2: `--from 2025-01-01 --csv 2`)
4. Run `orchestration/03_verify.py`, which runs the `.sql` scripts from the `verification` folder described below. These scripts check the loaded warehouse against the source and against its own rules:
   ```powershell
   python orchestration/03_verify.py
   ```

The whole initial + incremental scenario:
```powershell
python orchestration/00_clean_data_warehouse.py
python orchestration/01_load_data_into_data_sources.py 1.MarbleGuestRequest.sql
python orchestration/02_ETL.py --to 2024-12-31 --csv 1
python orchestration/03_verify.py --to 2024-12-31
python orchestration/01_load_data_into_data_sources.py 2.MarbleGuestRequest.sql
python orchestration/02_ETL.py --from 2025-01-01 --csv 2
python orchestration/03_verify.py
```
The reports of this scenario on both layouts of the warehouse are in `docs/verification/`.

## Procedure for cleaning the source database

- Run `data_sources_cleaning/clean_datasources.py`, which runs the script `clean_database_marble_guest_request.sql`, which cleans the source database:
  ```powershell
  python data_sources_cleaning/clean_datasources.py
  ```

## Source data (folder `data_sources/`)

The data files are not in the repository: generate them locally with `data_sources/generate_data.py`, see
[Generate the source data](../README.md#generate-the-source-data). The generated source data is split into two snapshots, cut
off at 2024-12-31 23:59:59 by `data_sources/split_snapshots.py`:

| File | Content |
|---|---|
| `1.MarbleGuestRequest.sql` | T1: all branches, employees, guests and rooms; the stays checked in, the requests logged and the surveys of the stays checked out up to the cutoff |
| `2.MarbleGuestRequest.sql` | T2: the remaining stays, requests and surveys (loaded on top of T1) |
| `1.hotel_branches.csv`, `1.hotel_employees.csv` | `hotel_data.csv` as known at the cutoff (without the promotion of EMP0101 to Head Manager on 2025-01-02) |
| `2.hotel_branches.csv`, `2.hotel_employees.csv` | `hotel_data.csv` complete; the new row of EMP0101 creates new SCD2 versions |
| `MarbleGuestRequest_schema.sql` | the tables of the source database (used by `01_` when the database does not exist) |

## Detailed description of the SQL scripts in the ETL process (folder `etl/`)

| Script | What it does |
|---|---|
| `create_link_to_data_source.sql` | the linked server MARBLESRC to MarbleGuestRequest (the load scripts read the source through it with OPENQUERY, no temporary table is made for it) |
| `create_load_temporary_tables_from_data_sources.sql` | creates and fills the temporary tables for the files only: `N.hotel_branches.csv` → `temp_CsvBranch`, `N.hotel_employees.csv` → `temp_CsvEmployee` (typed and validated) |
| `disable_constraints_dimensions.sql` | foreign keys and checks NOCHECK, nonclustered indexes of the dimensions DISABLE |
| `create_load_time_dimension.sql` | adds the missing hours (0–23) to TIME |
| `create_load_date_dimension.sql` | adds the missing days (whole years of the period, with holidays and vacations) to DATE |
| `create_load_junk_dimension.sql` | adds the missing request categories to JUNK |
| `load_hotel_branch_dimension.sql` | inserts the missing branches (BRANCH + `temp_CsvBranch`; stops when a branch is missing in either source) |
| `load_room_dimension.sql` | inserts the missing rooms |
| `load_stay_profile_dimension.sql` | inserts the missing stay profiles (stays checked in, checked out or with a request in the period) |
| `load_guest_dimension.sql` | inserts GUEST SCD2 versions (new guest or changed attributes / age category), sets IsCurrent |
| `load_employee_dimension.sql` | works out the employee versions (position stints of the CSV × work experience bands), inserts EMPLOYEE SCD2 versions, recomputes ValidTo / IsCurrent |
| `load_employee_hierarchy_bridge.sql` | rebuilds BRIDGE_EMPLOYEE_HIERARCHY (recursive closure of the boss relations between the employee versions) |
| `create_clustered_indexes_dimensions.sql` | primary keys of the dimensions, if missing |
| `create_nonclustered_indexes_dimensions.sql` | business-key indexes of the dimensions and the bridge index: create if missing, rebuild if disabled |
| `create_foreign_keys_dimensions.sql` | FK_BRIDGE_MANAGER, FK_BRIDGE_EMPLOYEE, if missing |
| `enable_constraints_dimensions.sql` | validates and trusts the constraints of the dimensions |
| `disable_constraints_facts.sql` | foreign keys and checks NOCHECK, nonclustered indexes of STAY_FACT / GUEST_REQUEST DISABLE |
| `load_stay_fact.sql` | inserts the new stays checked out in the period (read from MarbleGuestRequest) into STAY_FACT with all surrogate keys looked up (rolls back if any lookup fails) |
| `load_guest_request_fact.sql` | inserts the new requests logged in the period into GUEST_REQUEST; the employee version valid on the request date (nearest version when outside) (rolls back if any lookup fails) |
| `create_clustered_columnstore_index_facts.sql` | CCI_STAY_FACT / CCI_GUEST_REQUEST (partitioned when the warehouse is) or compression of new rows; PK_STAY_FACT / PK_GUEST_REQUEST |
| `create_nonclustered_indexes_facts.sql` | indexes on the fact foreign keys, SurveyID and RequestID: create if missing, rebuild if disabled |
| `create_foreign_keys_facts.sql` | the foreign keys of the facts, if missing |
| `enable_constraints_facts.sql` | validates and trusts the constraints of the facts |
| `load_flat_table.sql` | rebuilds the physical dbo.FLAT_TABLE / dbo.FLAT_TABLE2 from the views dbo.FlatTable / dbo.FlatTable2 (the views are created by `dw_creation_scripts/`, not by the ETL; the script fails when they are missing) |
| `delete_temporary_tables.sql` | drops every table and function whose name starts with `temp_` (the last step, skipped with `--keep_temporary_tables`) |

The same pipeline serves an empty warehouse and a loaded one, and both layouts of `dw_creation_scripts/` (the partitioned
one is detected). Running the same period again inserts no rows. The periods and the csv versions must be loaded in time
order: the extract step stops before anything is loaded when the period ends before data already in the warehouse (error 50037)
or when the csv lacks a position stint that EMPLOYEE already holds, i.e. an older csv (error 50038).

## Verification of the loaded data warehouse (folder `verification/`)

Every check prints one line: `PASS` (the expected value holds), `FAIL` (it does not; the expected value is shown) or `INFO` (a
number or a listing for the documentation). The source is read through the linked server MARBLESRC.

| Script | What it checks |
|---|---|
| `check_row_counts.sql` | facts of the period = source stays checked out / requests logged in it; every stay of the period has a profile; ROOM, HOTEL_BRANCH, GUEST, EMPLOYEE hold every source row |
| `check_reference_dimensions.sql` | TIME (24 hours, TimeOfDay), DATE (whole years, no gaps, day-of-week numbers), JUNK (12 categories, all source categories); all three equal the Task 4 samples `bulk/TIME.csv`, `bulk/DATE.csv`, `bulk/JUNK.csv` |
| `check_scd2_dimensions.sql` | GUEST and EMPLOYEE: one current version per business key, the latest one; EMPLOYEE validity without overlaps or gaps, open end 9999-12-31, WorkExperience and AgeCategory of each version, names equal the source; the history of EMP0101 |
| `check_bridge.sql` | the depth-0 row of every version, IsTopFlag / IsBottomFlag, only Head Managers on top, every version reaches a Head Manager; the subordinates of EMP0101's versions |
| `check_facts.sql` | every fact row of the period against the source (each key translated back to its business key, each measure recomputed); the employee version of each request; the partitioning columns |
| `check_constraints_and_indexes.sql` | the 38 indexes and 16 foreign keys of the `04_` scripts exist, nothing disabled, every constraint trusted; partition-aligned fact indexes on the partitioned layout |
| `check_flat_tables.sql` | FLAT_TABLE / FLAT_TABLE2 have one row per fact row and equal the views; no uncompressed row groups |

## Detailed description of running the Python scripts

### Cleaning the data source

> ```powershell
> python data_sources_cleaning/clean_datasources.py
> ```
>
> Runs `clean_database_marble_guest_request.sql`. It removes all data from the source database `MarbleGuestRequest` (the tables stay), in one transaction. Normally, we would never do this, but for the laboratory simulation purposes, we might need it.
>
> | Flag | Meaning |
> |---|---|
> | `--source-container NAME` | container with MarbleGuestRequest (default `mssql-source-db`) |
> | `--sa-password PASSWORD` | password of the sa login (default: env `MSSQL_SA_PASSWORD`, else the password of `docker-compose.yml`) |

### Loading the data source

> ```powershell
> python orchestration/01_load_data_into_data_sources.py 1.MarbleGuestRequest.sql 2.MarbleGuestRequest.sql
> ```
>
> Runs `load_database_marble_guest_request.sql` once for every file you name. It loads data from `data_sources/` into `MarbleGuestRequest` (each file in one transaction). When the database does not exist it is created from `MarbleGuestRequest_schema.sql` first.
> You choose what is loaded only by typing the **full file names**.
>
> | Flag / argument | Meaning |
> |---|---|
> | `FILE [FILE ...]` | full names of the files in `data_sources/` to load, in this order (e.g. `1.MarbleGuestRequest.sql`); required |
> | `--source-container NAME` | container with MarbleGuestRequest (default `mssql-source-db`) |
> | `--sa-password PASSWORD` | password of the sa login |

### Cleaning the data warehouse

> ```powershell
> python orchestration/00_clean_data_warehouse.py
> ```
>
> Runs `clean_data_warehouse_data.sql`. It cleans the data warehouse from data: the tables, indexes (also the columnstore indexes), the partition scheme, the constraints and the views stay, identity columns restart from their seed. Leftover `temp_` tables are dropped.
> Normally we would not do this, but example data was loaded into the warehouse, so we may want to empty it.
>
> | Flag | Meaning |
> |---|---|
> | `--dw-container NAME` | container with the warehouse (default `mssql-db`) |
> | `--sa-password PASSWORD` | password of the sa login |

### ETL

> ```powershell
> python orchestration/02_ETL.py
> ```
>
> Runs the SQL scripts of the ETL process.
>
> | Flag | Meaning |
> |---|---|
> | `--from YYYY-MM-DD`, `--to YYYY-MM-DD` | extract only this period, both ends inclusive (default: everything): the stays checked out and the requests logged in it; the dimensions get the rows these need |
> | `--csv N` | which version of `hotel_data.csv` to load: `data_sources/N.hotel_branches.csv` and `N.hotel_employees.csv` (default: the highest N). A newer version is what creates new EMPLOYEE SCD2 versions |
> | `--steps A B C` | run only these steps / groups, **in the given order** (default: all, in the default order) |
> | `--skip A B` | leave these steps / groups out |
> | `--keep_temporary_tables` | do not drop the `temp_` tables when the ETL ends (to look at them); the next run recreates them, `00_clean_data_warehouse.py` drops them |
> | `--force-reference` | run TIME / DATE / JUNK even when they are complete |
> | `--list-steps` | print all steps with their files and exit |
> | `--dw-container NAME` | container with the warehouse (default `mssql-db`) |
> | `--sa-password PASSWORD` | password of the sa login |
>
> Groups usable in `--steps` / `--skip`: `extract`, `dimensions`, `facts`, `flat`, `cleanup`. Examples:
>
> ```powershell
> python orchestration/02_ETL.py                                                       # all data, newest csv files, all steps
> python orchestration/02_ETL.py --to 2024-12-31 --csv 1                              # first period, first csv files
> python orchestration/02_ETL.py --from 2025-01-01 --csv 2                            # next period, newer csv files: SCD2 versions
> python orchestration/02_ETL.py --steps extract dimensions                           # only the dimensions
> python orchestration/02_ETL.py --steps link_source extract load_employee load_employee_hierarchy   # custom: EMPLOYEE and the bridge
> python orchestration/02_ETL.py --skip flat
> python orchestration/02_ETL.py --keep_temporary_tables                              # leave the temp_ tables for inspection
> ```

### Verification

> ```powershell
> python orchestration/03_verify.py
> ```
>
> Runs the SQL scripts of the `verification` folder and prints their PASS / FAIL / INFO lines. Ends with an error (exit code 1) when any check fails.
>
> | Flag | Meaning |
> |---|---|
> | `--from YYYY-MM-DD`, `--to YYYY-MM-DD` | compare the facts of this period with the source (default: everything); use the loaded period when the source holds more data than the warehouse |
> | `--checks A B` | run only these checks: `row_counts`, `reference_dimensions`, `scd2_dimensions`, `bridge`, `facts`, `constraints_and_indexes`, `flat_tables` |
> | `--save FILE` | also write the report to this file |
> | `--dw-container NAME` | container with the warehouse (default `mssql-db`) |
> | `--sa-password PASSWORD` | password of the sa login |

## Temporary tables (`temp_`)

All temporary tables are created in **MarbleGuestRequestDW** and their names start with `temp_`. The source database gets
no temporary tables: it is read through the linked server. Work tables that live only inside one script are `#` tables
(dropped automatically when the script ends).

The raw tables of the extract step are dropped by that script itself, always. The typed tables of the two csv files are used
by more than one script, so no single load script can drop them; the separate script `delete_temporary_tables.sql` (the last
step) drops everything named `temp_%`. `--keep_temporary_tables` skips this last step, so `temp_CsvBranch` and
`temp_CsvEmployee` stay for inspection.

| Table | Made by | Used by | Dropped by |
|---|---|---|---|
| `temp_CsvBranch` (`N.hotel_branches.csv`), `temp_CsvEmployee` (`N.hotel_employees.csv`), typed | `create_load_temporary_tables_from_data_sources.sql` | `load_hotel_branch_dimension.sql`, `load_employee_dimension.sql`, `load_employee_hierarchy_bridge.sql` | `delete_temporary_tables.sql` |
| `temp_CsvBranchRaw`, `temp_CsvEmployeeRaw` (the csv rows as text, before the conversion) | `create_load_temporary_tables_from_data_sources.sql` | the same script | the same script, at its end |
