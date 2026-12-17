#!/usr/bin/env python3
"""ETL: MarbleGuestRequest (mssql-source-db) + hotel_data.csv (N.hotel_branches.csv, N.hotel_employees.csv)
    ->  data warehouse MarbleGuestRequestDW (mssql-db).

Assumptions: docker is running with both containers, the databases MarbleGuestRequest and MarbleGuestRequestDW (tables) already
exist and MarbleGuestRequest holds data (01_load_data_into_data_sources.py). There is no intermediate database:
MarbleGuestRequest is read directly through a linked server, the csv files are loaded into temporary tables (names start with
"temp_") in MarbleGuestRequestDW, which are dropped at the end.

The default pipeline (run `--list-steps` to see it with the files):
    extract       the linked server to MarbleGuestRequest + the temporary tables with the two csv files of hotel_data.csv
    dimensions    disable constraints/indexes -> TIME, DATE, JUNK (only when missing) -> HOTEL_BRANCH, ROOM, STAY_PROFILE
                  -> GUEST (SCD2), EMPLOYEE (SCD2) -> BRIDGE_EMPLOYEE_HIERARCHY
                  -> clustered indexes -> nonclustered indexes -> foreign keys -> enable constraints
    facts         disable constraints/indexes -> STAY_FACT, GUEST_REQUEST -> clustered columnstore indexes -> nonclustered indexes
                  -> foreign keys -> enable constraints (the partitioned layout of dw_creation_scripts/with_partitions is detected)
    flat          FLAT_TABLE, FLAT_TABLE2 rebuilt from the views FlatTable, FlatTable2
    cleanup       drops the temporary tables (skipped with --keep_temporary_tables)

Initial and incremental load: the period (--from / --to) selects the source rows, --csv the version of the csv files:
    python etl_process_scripts/orchestration/02_ETL.py --to 2024-12-31 --csv 1          # initial load
    python etl_process_scripts/orchestration/02_ETL.py --from 2025-01-01 --csv 2        # incremental load (SCD2 changes)

Other examples:
    python etl_process_scripts/orchestration/02_ETL.py                                  # everything, all data, newest csv files
    python etl_process_scripts/orchestration/02_ETL.py --steps extract dimensions       # only up to the dimensions
    python etl_process_scripts/orchestration/02_ETL.py --steps link_source extract date # custom steps, run in this order
    python etl_process_scripts/orchestration/02_ETL.py --skip cleanup
    python etl_process_scripts/orchestration/02_ETL.py --keep_temporary_tables          # leave the temp_ tables for inspection
"""
import argparse
import re
from datetime import date

from utils.utils import (CONTAINER_SOURCES, DW_DB, ETL_DIR, SOURCE_HOST, SOURCES, EtlError, Server, add_connection_args,
                         main_wrapper, step)

E = ETL_DIR / "etl"

# name: (file, database, group, title, shows the output)
STEPS = {
    "link_source":      ("create_link_to_data_source.sql", "master", "extract", "linked server MARBLESRC to the source database MarbleGuestRequest", True),
    "extract":          ("create_load_temporary_tables_from_data_sources.sql", DW_DB, "extract", "hotel_data.csv (branches, employees) -> temporary tables temp_*", True),
    "disable_dimensions": ("disable_constraints_dimensions.sql", DW_DB, "dimensions", "disable constraints / nonclustered indexes of the dimensions", False),
    "time":             ("create_load_time_dimension.sql", DW_DB, "dimensions", "dimension TIME", True),
    "date":             ("create_load_date_dimension.sql", DW_DB, "dimensions", "dimension DATE", True),
    "junk":             ("create_load_junk_dimension.sql", DW_DB, "dimensions", "dimension JUNK", True),
    "load_hotel_branch": ("load_hotel_branch_dimension.sql", DW_DB, "dimensions", "dimension HOTEL_BRANCH", True),
    "load_room":        ("load_room_dimension.sql", DW_DB, "dimensions", "dimension ROOM", True),
    "load_stay_profile": ("load_stay_profile_dimension.sql", DW_DB, "dimensions", "dimension STAY_PROFILE", True),
    "load_guest":       ("load_guest_dimension.sql", DW_DB, "dimensions", "dimension GUEST (SCD2, IsCurrent)", True),
    "load_employee":    ("load_employee_dimension.sql", DW_DB, "dimensions", "dimension EMPLOYEE (SCD2, ValidFrom / ValidTo / IsCurrent)", True),
    "load_employee_hierarchy": ("load_employee_hierarchy_bridge.sql", DW_DB, "dimensions", "BRIDGE_EMPLOYEE_HIERARCHY (rebuilt)", True),
    "create_clustered_dimensions":    ("create_clustered_indexes_dimensions.sql", DW_DB, "dimensions", "clustered indexes (primary keys) of the dimensions", False),
    "create_nonclustered_dimensions": ("create_nonclustered_indexes_dimensions.sql", DW_DB, "dimensions", "nonclustered indexes of the dimensions", False),
    "create_foreign_keys_dimensions": ("create_foreign_keys_dimensions.sql", DW_DB, "dimensions", "foreign keys of the dimensions (bridge -> EMPLOYEE)", False),
    "enable_dimensions":              ("enable_constraints_dimensions.sql", DW_DB, "dimensions", "enable and validate the constraints of the dimensions", False),
    "disable_facts":                  ("disable_constraints_facts.sql", DW_DB, "facts", "disable constraints / nonclustered indexes of the facts", False),
    "load_stay":                      ("load_stay_fact.sql", DW_DB, "facts", "fact STAY_FACT", True),
    "load_guest_request":             ("load_guest_request_fact.sql", DW_DB, "facts", "fact GUEST_REQUEST", True),
    "create_columnstore_facts":       ("create_clustered_columnstore_index_facts.sql", DW_DB, "facts", "clustered columnstore indexes + primary keys of the facts", True),
    "create_nonclustered_facts":      ("create_nonclustered_indexes_facts.sql", DW_DB, "facts", "nonclustered indexes of the facts", False),
    "create_foreign_keys_facts":      ("create_foreign_keys_facts.sql", DW_DB, "facts", "foreign keys of the facts", False),
    "enable_facts":                   ("enable_constraints_facts.sql", DW_DB, "facts", "enable and validate the constraints of the facts", False),
    "flat_table":                     ("load_flat_table.sql", DW_DB, "flat", "flat tables FLAT_TABLE, FLAT_TABLE2 (rebuilt from the views)", True),
    "delete_temporary": ("delete_temporary_tables.sql", DW_DB, "cleanup", "drop the temporary tables temp_*", True),
}
GROUPS = ["extract", "dimensions", "facts", "flat", "cleanup"]

# The source rows of a period (the same filters as the dimension / fact scripts): stays CHECKED OUT in the period (STAY_FACT),
# requests LOGGED in the period (GUEST_REQUEST). The dates these facts reference must be in DATE.
PERIOD_DATES = """SELECT MIN(D) AS DMin, MAX(D) AS DMax FROM OPENQUERY(MARBLESRC, '
    SELECT CAST(CheckinDate AS DATE) AS D FROM MarbleGuestRequest.dbo.STAY WHERE CAST(CheckOutDate AS DATE) BETWEEN ''{f}'' AND ''{t}''
    UNION ALL SELECT CAST(CheckOutDate AS DATE) FROM MarbleGuestRequest.dbo.STAY WHERE CAST(CheckOutDate AS DATE) BETWEEN ''{f}'' AND ''{t}''
    UNION ALL SELECT CAST(RequestTime AS DATE) FROM MarbleGuestRequest.dbo.REQUEST WHERE CAST(RequestTime AS DATE) BETWEEN ''{f}'' AND ''{t}''
    UNION ALL SELECT CAST(ResolutionTime AS DATE) FROM MarbleGuestRequest.dbo.REQUEST
              WHERE CAST(RequestTime AS DATE) BETWEEN ''{f}'' AND ''{t}'' AND ResolutionTime IS NOT NULL') AS d"""


def expand(tokens):
    """Group names expand to their steps (in the default order); step names stay where they are."""
    out = []
    for t in tokens:
        if t in GROUPS:
            out += [n for n, s in STEPS.items() if s[2] == t]
        elif t in STEPS:
            out.append(t)
        else:
            raise EtlError(f"Unknown step or group '{t}'. Use --list-steps.")
    return out


def parse_date(text):
    try:
        return date.fromisoformat(text)
    except ValueError:
        raise argparse.ArgumentTypeError(f"'{text}' is not a date (use yyyy-mm-dd)")


def available_csv():
    """Numbers N with both data_sources/N.hotel_branches.csv and N.hotel_employees.csv (the two sheets of hotel_data.csv)."""
    found = {int(m.group(1)) for p in SOURCES.glob("*.hotel_employees.csv") if (m := re.match(r"(\d+)\.hotel_employees\.csv$", p.name))}
    return sorted(n for n in found if (SOURCES / f"{n}.hotel_branches.csv").is_file())


def list_steps():
    print(f"{'step':32} {'group':11} {'file (etl)':58} description")
    for n, (f, db, g, title, _) in STEPS.items():
        print(f"{n:32} {g:11} {f:58} {title}")
    print("\nGroups: " + ", ".join(GROUPS))


class Etl:
    def __init__(self, a):
        self.a = a
        self.dw = Server(a.dw_container, a.sa_password)

    # ---- reference dimensions: only when they are not complete yet (read from MarbleGuestRequest through the linked server)
    def reference_present(self, name):
        q = self.dw.query
        if name == "time":
            return q("SELECT COUNT(DISTINCT [Hour]) FROM dbo.[TIME]", DW_DB) == "24"
        if name == "junk":
            return q("SELECT COUNT(DISTINCT Category) FROM dbo.JUNK", DW_DB) == "12"
        if name == "date":
            if q("SELECT COUNT(*) FROM sys.servers WHERE name = N'MARBLESRC'") != "1":
                return False                  # the script itself stops with a message telling to run link_source
            period = PERIOD_DATES.format(f=self.a.date_from, t=self.a.date_to)
            r = q(f"SELECT ISNULL(CAST(DATEDIFF(DAY, DATEFROMPARTS(YEAR(p.DMin),1,1), DATEFROMPARTS(YEAR(p.DMax),12,31)) + 1 AS VARCHAR(10)), '0') "
                  "+ ',' + CAST((SELECT COUNT(*) FROM dbo.[DATE] d "
                  "WHERE d.[Date] BETWEEN DATEFROMPARTS(YEAR(p.DMin),1,1) AND DATEFROMPARTS(YEAR(p.DMax),12,31)) AS VARCHAR(10)) "
                  f"FROM ({period}) AS p", DW_DB)
            need, have = (int(x) for x in r.split(","))
            return need == have
        return False

    def run_step(self, name):
        f, db, group, title, show = STEPS[name]
        a = self.a
        if name in ("time", "date", "junk") and not a.force_reference:
            if self.reference_present(name):
                print(f"  --  {title}: already complete, skipped (use --force-reference to run it anyway)")
                return
        # every script gets the same variables (a script uses only the ones it needs)
        variables = {"FromDate": a.date_from, "ToDate": a.date_to, "CsvPart": a.csv, "SourceDir": CONTAINER_SOURCES,
                     "KeepTemporary": 1 if a.keep_temporary_tables else 0,
                     "SourceHost": SOURCE_HOST, "SourceUser": "sa",
                     "SourcePassword": a.sa_password}
                     # "SourcePasswordHex": a.sa_password.encode("utf-16-le").hex() # FIX AFTER ETL VERIFICATION
        self.dw.run_file(E / f, db, variables, show=show, title=f"{title}  [{f}]")

    def run(self):
        a = self.a
        steps = expand(a.steps) if a.steps else list(STEPS)
        if a.keep_temporary_tables and not a.steps:
            steps = [s for s in steps if s != "delete_temporary"]      # the temporary tables stay (an explicit --steps list is obeyed)
        skip = set(expand(a.skip or []))
        steps = [s for s in steps if s not in skip]
        if not steps:
            raise EtlError("No steps to run.")
        if a.date_from > a.date_to:
            raise EtlError("--from is later than --to")
        csv = available_csv()
        if a.csv is None:
            if not csv:
                raise EtlError(f"No N.hotel_branches.csv + N.hotel_employees.csv in {SOURCES}")
            a.csv = csv[-1]
        elif a.csv not in csv:
            raise EtlError(f"csv files {a.csv}.hotel_*.csv not found in {SOURCES} (available: {csv})")

        step(f"ETL -> {DW_DB} ({a.dw_container})   steps: {', '.join(steps)}")
        print(f"  period {a.date_from} .. {a.date_to},  csv files {a.csv}.hotel_branches.csv / {a.csv}.hotel_employees.csv")
        self.dw.check()
        if not self.dw.database_exists(DW_DB):
            raise EtlError(f"The database {DW_DB} does not exist - the warehouse must be created before the ETL (dw_creation_scripts).")

        current_group = None
        for s in steps:
            g = STEPS[s][2]
            if g != current_group:
                step(g)
                current_group = g
            self.run_step(s)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--from", dest="date_from", type=parse_date, default=date(1900, 1, 1),
                    help="take stays checked out / requests logged from this date (yyyy-mm-dd)")
    ap.add_argument("--to", dest="date_to", type=parse_date, default=date(9999, 12, 31),
                    help="take stays checked out / requests logged up to this date (inclusive)")
    ap.add_argument("--csv", type=int, help="which version of hotel_data.csv to load: data_sources/N.hotel_branches.csv and "
                                            "N.hotel_employees.csv (default: the highest N)")
    ap.add_argument("--steps", nargs="+", metavar="STEP", help="run only these steps / groups, in the given order (default: all, in the default order)")
    ap.add_argument("--skip", nargs="+", metavar="STEP", help="steps / groups left out")
    ap.add_argument("--keep_temporary_tables", "--keep-temporary-tables", dest="keep_temporary_tables", action="store_true",
                    help=f"do not drop the temporary tables temp_* of {DW_DB} after the ETL (for inspection)")
    ap.add_argument("--force-reference", action="store_true", help="run TIME / DATE / JUNK even if they are complete")
    ap.add_argument("--list-steps", action="store_true", help="print the steps and exit")
    add_connection_args(ap)
    a = ap.parse_args()
    if a.list_steps:
        list_steps()
        return
    main_wrapper(Etl(a).run)


if __name__ == "__main__":
    main()
