#!/usr/bin/env python3
"""Loads dumps of the hotel's operational system into the source database MarbleGuestRequest (container mssql-source-db).

You choose WHAT is loaded by typing the full names of the files from data_sources/ - nothing else is selectable:

    python etl_process_scripts/orchestration/01_load_data_into_data_sources.py 1.MarbleGuestRequest.sql
    python etl_process_scripts/orchestration/01_load_data_into_data_sources.py 1.MarbleGuestRequest.sql 2.MarbleGuestRequest.sql

The files are loaded in the order given, each one in a single transaction by
load_data_into_datasources/load_database_marble_guest_request.sql (the file is executed as it is, straight from the mounted
folder; nothing is generated). A file that fails (e.g. it is loaded twice) is rolled back completely.
When the database MarbleGuestRequest does not exist yet it is created from data_sources/MarbleGuestRequest_schema.sql.
The dumps are made from the generated data by data_sources/split_snapshots.py.
"""
import argparse

from utils.utils import (CONTAINER_SOURCES, ETL_DIR, SOURCE_DB, SOURCES, EtlError, Server, add_connection_args, main_wrapper,
                         step)

SCHEMA = SOURCES / "MarbleGuestRequest_schema.sql"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("files", nargs="+", metavar="FILE", help="full name of a file in data_sources to load, e.g. 1.MarbleGuestRequest.sql")
    add_connection_args(ap, source=True)
    a = ap.parse_args()

    def run():
        for name in a.files:
            f = SOURCES / name
            if f.name != name or not name.lower().endswith(".marbleguestrequest.sql") or not f.is_file():
                raise EtlError(f"'{name}' is not a MarbleGuestRequest dump in {SOURCES} "
                               "(type the full file name, e.g. 1.MarbleGuestRequest.sql)")
        server = Server(a.source_container, a.sa_password)
        step(f"Data source {SOURCE_DB} ({a.source_container}): {', '.join(a.files)}")
        server.check()
        if not server.database_exists(SOURCE_DB):
            if not SCHEMA.is_file():
                raise EtlError(f"The database {SOURCE_DB} does not exist and {SCHEMA} is missing.")
            server.run_file(SCHEMA, "master", title=f"create the database {SOURCE_DB} ({SCHEMA.name})")
        sql = ETL_DIR / "load_data_into_datasources" / "load_database_marble_guest_request.sql"
        for name in a.files:
            server.run_file(sql, SOURCE_DB, {"SourceFile": f"{CONTAINER_SOURCES}/{name}"}, show=True, title=f"load {name}")

    main_wrapper(run)


if __name__ == "__main__":
    main()
