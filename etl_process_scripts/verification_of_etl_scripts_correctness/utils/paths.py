"""Paths to the project files used by the verification."""

from pathlib import Path


VERIFICATION = Path(__file__).resolve().parents[1]  # verification_of_etl_scripts_correctness/
ROOT = VERIFICATION.parents[1]  # Repository root (data_warehouses_implementation/).
ETL = VERIFICATION.parent / "etl"  # etl_process_scripts/etl/ with the checked SQL scripts.
SOURCES = ROOT / "data_sources"  # MarbleGuestRequest_schema.sql and CSV snapshots.


def schema_paths(partitioned):
    """Returns the DDL files: source database, warehouse tables, flat tables and views.

    The views file must stay last: level 2 reads FlatTable and FlatTable2 column names from it.
    """
    folder = ROOT / "dw_creation_scripts"
    if partitioned:
        folder /= "with_partitions"
        tables, flat, view = "01_0_create_tables.sql", "06_0_flat_table.sql", "05_0_flat_table_view.sql"
    else:
        folder /= "without_partitions"
        tables, flat, view = "01_create_tables.sql", "06_flat_table.sql", "05_flat_table_view.sql"
    return (
        SOURCES / "MarbleGuestRequest_schema.sql",  # Source database MarbleGuestRequest.
        folder / tables,  # Fact, dimension and bridge tables of the warehouse.
        folder / flat,  # Physical tables dbo.FLAT_TABLE and dbo.FLAT_TABLE2.
        folder / view,  # Views dbo.FlatTable and dbo.FlatTable2.
    )
