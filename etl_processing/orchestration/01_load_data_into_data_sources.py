#!/usr/bin/env python3
"""Loads snapshots of the operational hotel system into the source database MarbleGuestRequest (container mssql-source-db).

You choose WHAT is loaded by typing the names of snapshot folders from data_sources/ - nothing else is selectable:

    python orchestration/01_load_data_into_data_sources.py T1          # initial state
    python orchestration/01_load_data_into_data_sources.py T2          # increment (only the new rows + updates.sql)
    python orchestration/01_load_data_into_data_sources.py T1 T2       # both, in this order

For every snapshot, load_data_into_datasources/load_database_marble.sql bulk-inserts the seven .bulk files in ONE transaction
(a snapshot that fails - e.g. it is loaded twice - is rolled back completely); afterwards the optional <snapshot>/updates.sql
(UPDATEs of existing rows, e.g. a changed guest e-mail -> a new SCD2 version in the warehouse) is executed.

When the database MarbleGuestRequest does not exist yet it is created from data_sources/MarbleGuestRequest-schema.sql.
"""
import argparse

from utils.utils import (CONTAINER_SOURCES, ETL_DIR, SOURCE_DB, SOURCES, EtlError, Server, add_connection_args, main_wrapper,
                         snapshots, step)

BULK_FILES = ["branch.bulk", "employee.bulk", "guest.bulk", "room.bulk", "stay.bulk", "request.bulk", "survey.bulk"]
SCHEMA = SOURCES / "MarbleGuestRequest-schema.sql"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("snapshots", nargs="+", metavar="SNAPSHOT", help="name of a folder in data_sources/ to load, e.g. T1")
    add_connection_args(ap, source=True)
    a = ap.parse_args()

    def run():
        for name in a.snapshots:
            if name not in snapshots():
                raise EtlError(f"'{name}' is not a snapshot folder in {SOURCES} (available: {snapshots()})")
            missing = [f for f in BULK_FILES if not (SOURCES / name / f).is_file()]
            if missing:
                raise EtlError(f"Snapshot {name} is missing the files: {', '.join(missing)} (an empty file is allowed)")
        server = Server(a.source_container, a.sa_password)
        step(f"Data source {SOURCE_DB} ({a.source_container}): {', '.join(a.snapshots)}")
        server.check()
        if not server.database_exists(SOURCE_DB):
            if not SCHEMA.is_file() or SCHEMA.stat().st_size == 0:
                raise EtlError(f"The database {SOURCE_DB} does not exist and {SCHEMA} is missing or empty.")
            server.run_file(SCHEMA, "master", title=f"create the database {SOURCE_DB} ({SCHEMA.name})")
        sql = ETL_DIR / "load_data_into_datasources" / "load_database_marble.sql"
        for name in a.snapshots:
            server.run_file(sql, SOURCE_DB, {"SnapshotDir": f"{CONTAINER_SOURCES}/{name}"}, show=True, title=f"load snapshot {name}")
            updates = SOURCES / name / "updates.sql"
            if updates.is_file() and updates.read_text(encoding="utf-8", errors="replace").strip():
                server.run_file(updates, SOURCE_DB, show=True, title=f"apply {name}/updates.sql")

    main_wrapper(run)


if __name__ == "__main__":
    main()
