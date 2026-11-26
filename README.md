# Marble Guest Request – Data Warehouse and Semantic Layer

| Folder | Content |
|---|---|
| `dw_creation_scripts/without_partitions/` | Relational model (01), descriptions (02), sample data load (03), PK/FK/CHECK + indexes (04), flat views (05), flat tables (06). |
| `dw_creation_scripts/with_partitions/` | The same, with monthly partitions on the date keys and clustered columnstore indexes on facts and flat tables. |
| `bulk/` | Sample data, for validation only. The recursive bridge `BRIDGE_EMPLOYEE_HIERARCHY` is computed by the recursive CTE in 03. |
| `cube/schema/` | Semantic layer (Cube): StayFact, GuestRequest, StayProfile, EmployeeHierarchyBridge. |
| `cube/queries/` | The requirement queries as Cube queries, plus a runner and the results (see its README). |
| `queries/00_queries.sql` | The same analytical queries in plain SQL, for cross-checking. |

## Run
```powershell
docker compose up -d                                              # SQL Server (1433) + Cube (4000)
python dw_creation_scripts/create_data_warehouse.py               # non-partitioned DW + sample data
python dw_creation_scripts/create_data_warehouse.py --partitions  # or: partitioned DW + sample data
python cube/queries/run_queries.py                                # run all saved Cube queries
```
Open Cube Playground at http://localhost:4000.
