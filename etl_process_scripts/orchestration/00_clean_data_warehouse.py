#!/usr/bin/env python3
"""Removes all data from the data warehouse MarbleGuestRequestDW (the tables, indexes, constraints and views stay).

Runs data_warehouse_cleaning/clean_data_warehouse_data.sql. Leftover temporary tables (temp_*) of an ETL run with
--keep_temporary_tables are dropped as well. Docker and the container with the warehouse must already be running.

    python orchestration/00_clean_data_warehouse.py
"""
import argparse

from utils.utils import ETL_DIR, DW_DB, EtlError, Server, add_connection_args, main_wrapper, step

CLEANING = ETL_DIR / "data_warehouse_cleaning"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    add_connection_args(ap)
    a = ap.parse_args()

    def run():
        dw = Server(a.dw_container, a.sa_password)
        step(f"Cleaning the data warehouse ({a.dw_container}: {DW_DB})")
        dw.check()
        if not dw.database_exists(DW_DB):
            raise EtlError(f"The database {DW_DB} does not exist - create it with dw_creation_scripts/ before the ETL.")
        dw.run_file(CLEANING / "clean_data_warehouse_data.sql", DW_DB, show=True, title="remove the data from all tables")

    main_wrapper(run)


if __name__ == "__main__":
    main()
