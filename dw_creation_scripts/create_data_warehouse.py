#!/usr/bin/env python3
"""Creates MarbleGuestRequestDW in the container mssql-db and loads the sample data (bulk/*.csv).

Runs the scripts of dw_creation_scripts/ in order with sqlcmd INSIDE the container (docker exec), so nothing but Docker and
Python (standard library) is needed on the host. DESTRUCTIVE: the create scripts drop and recreate the warehouse tables.

    python dw_creation_scripts/create_data_warehouse.py                # non-partitioned version
    python dw_creation_scripts/create_data_warehouse.py --partitions   # partitioned version (monthly partitions, columnstore)
    python dw_creation_scripts/create_data_warehouse.py --no-data      # structure only, without the sample data

Password: env MSSQL_SA_PASSWORD or --sa-password (default = docker-compose.yml).
"""
import argparse
import os
import subprocess
import sys
import time

SQLCMD = "/opt/mssql-tools18/bin/sqlcmd"
DW = "MarbleGuestRequestDW"
ROOT = "/dw_data/dw_creation_scripts"

# (script, database, is the sample data load)
WITHOUT = [("without_partitions/01_create_tables.sql", "master", False),
           ("without_partitions/02_extended_properties.sql", DW, False),
           ("without_partitions/03_bulk_load.sql", DW, True),
           ("without_partitions/04_dimensions_constraints_and_indexes.sql", DW, False),
           ("without_partitions/04_facts_constraints_and_indexes.sql", DW, False),
           ("without_partitions/05_flat_table_view.sql", DW, False),
           ("without_partitions/06_flat_table.sql", DW, False)]
WITH = [("with_partitions/00_prepare_partitions.sql", "master", False),
        ("with_partitions/01_0_create_tables.sql", DW, False),
        ("with_partitions/01_01_fact_CCI_partitioned.sql", DW, False),
        ("with_partitions/02_0_extended_properties.sql", DW, False),
        ("with_partitions/03_0_bulk_load.sql", DW, True),
        ("with_partitions/04_0_dimensions_constraints_and_indexes.sql", DW, False),
        ("with_partitions/04_0_facts_constraints_and_indexes.sql", DW, False),
        ("with_partitions/05_0_flat_table_view.sql", DW, False),
        ("with_partitions/06_0_flat_table.sql", DW, False)]


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--partitions", action="store_true", help="create the partitioned version")
    ap.add_argument("--no-data", action="store_true", help="skip the sample data load (03)")
    ap.add_argument("--container", default="mssql-db")
    ap.add_argument("--sa-password", default=os.environ.get("MSSQL_SA_PASSWORD", "Marble123@marble!"))
    a = ap.parse_args()

    t0 = time.time()
    print(f"=== {DW} ({a.container}) {'with' if a.partitions else 'without'} partitions")
    for script, db, is_data in (WITH if a.partitions else WITHOUT):
        if is_data and a.no_data:
            continue
        t = time.time()
        r = subprocess.run(["docker", "exec", a.container, SQLCMD, "-S", "localhost", "-U", "sa", "-P", a.sa_password,
                            "-C", "-b", "-I", "-d", db, "-i", f"{ROOT}/{script}"],
                           capture_output=True, text=True, encoding="utf-8", errors="replace")
        if r.returncode != 0:
            print((r.stdout + r.stderr).strip())
            sys.exit(f"ERROR in {script}")
        print(f"  ok  {script}  ({time.time() - t:.1f}s)")
    print(f"Done ({time.time() - t0:.0f}s)")


if __name__ == "__main__":
    main()
