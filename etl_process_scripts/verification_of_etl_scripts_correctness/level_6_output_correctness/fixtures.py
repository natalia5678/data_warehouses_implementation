"""Synthetic CSV test inputs ("fixtures") for Level 6.

Writes temporary CSV snapshots 9001.hotel_*.csv (Batch 1) and 9002.hotel_*.csv
(Batch 2) into data_sources/ (mounted at /dw_data/sources in mssql-db), so the
real 1.hotel_*.csv and 2.hotel_*.csv files are never overwritten. Both pairs are
always removed by the context manager in sandbox.py when the test ends.
"""

import csv
from pathlib import Path


CSV_BATCH_ONE = 9001
CSV_BATCH_TWO = 9002

CUTOFF_ONE = "2024-12-31"
FROM_TWO = "2025-01-01"

BRANCH_HEADER = ["BranchID", "Branch Name", "City", "Address", "Postal code", "Year opened"]
BRANCH_ROWS = [
    [1, "Marble Legacy", "Warsaw", "Legacy St 1", "00-001", 2000],
    [2, "Marble Modern", "Gdansk", "Modern St 2", "80-001", 2019],
    [3, "Marble New",    "Krakow", "New St 3",    "30-001", 2021],
]

EMPLOYEE_HEADER = [
    "EmployeeID", "FK_BranchID", "FirstName", "LastName", "Role", "Education",
    "Date of acceptance for work on the current position", "Date of birth", "Boss",
]

EMPLOYEE_ROWS_BATCH_ONE = [
    ["EMP0001", 1, "Alice", "Boss",  "Head Manager", "Second degree", "2018-01-10", "1980-03-10", ""],
    ["EMP0002", 1, "Bob",   "Lead",  "Receptionist", "First degree",  "2024-06-01", "1990-06-15", "EMP0001"],
    ["EMP0003", 1, "Clara", "Desk",  "Receptionist", "Graduate",      "2024-06-10", "1998-04-20", "EMP0002"],
    ["EMP0004", 1, "David", "Tech",  "Technician",   "First degree",  "2020-02-10", "1992-08-05", "EMP0001"],
    ["EMP0005", 2, "Eva",   "North", "Head Manager", "Second degree", "2024-09-01", "1985-11-20", ""],
    ["EMP0006", 3, "Frank", "New",   "Head Manager", "Graduate",      "2025-01-20", "1991-01-12", ""],
]

EMPLOYEE_ROWS_BATCH_TWO = [
    *EMPLOYEE_ROWS_BATCH_ONE,
    # Promotion of EMP0002 from Receptionist (under EMP0001) to Head Manager (top) on 2025-01-15.
    ["EMP0002", 1, "Bob",   "Lead",  "Head Manager", "First degree",  "2025-01-15", "1990-06-15", ""],
]


def _write_csv(path: Path, header, rows):
    # LF line endings (\n) match ROWTERMINATOR = '0x0a' used by BULK INSERT.
    with path.open("w", encoding="utf-8", newline="") as handle:
        writer = csv.writer(handle, lineterminator="\n")
        writer.writerow(header)
        writer.writerows(rows)


def write_test_csvs(sources_dir: Path):
    """Creates 9001/9002 CSV fixture files and returns the list of created paths."""
    created = []
    for num, emp_rows in ((CSV_BATCH_ONE, EMPLOYEE_ROWS_BATCH_ONE), (CSV_BATCH_TWO, EMPLOYEE_ROWS_BATCH_TWO)):
        b_path = sources_dir / f"{num}.hotel_branches.csv"
        e_path = sources_dir / f"{num}.hotel_employees.csv"
        _write_csv(b_path, BRANCH_HEADER, BRANCH_ROWS)
        _write_csv(e_path, EMPLOYEE_HEADER, emp_rows)
        created.extend([b_path, e_path])
    return created
