import csv
from pathlib import Path

BULK_DIR = Path("generated_data")   # Change to your folder path, e.g. Path("bulk") or Path(r"D:\project\bulk")
OUTPUT_SQL = Path("MarbleGuestRequest.sql")  # Written to current directory (or e.g. Path("data sources/MarbleGuestRequest.sql"))

DELIMITER = "|"          # Change to "," or ";" if your .bulk files use a different delimiter
MAX_ROWS_PER_TABLE = None # Set to e.g. 20 for a sample, or None to include all rows

# Ordered by foreign-key dependencies for MarbleGuestRequest
TABLES = [
    {
        "bulk_file": "branch.bulk",
        "table": "BRANCH",
        "columns": ["Name"],  # BranchID is IDENTITY(1,1)
        "types": ["str"],
    },
    {
        "bulk_file": "employee.bulk",
        "table": "EMPLOYEE",
        "columns": ["EmployeeID", "Name", "Surname"],
        "types": ["str", "str", "str"],
    },
    {
        "bulk_file": "guest.bulk",
        "table": "GUEST",
        "columns": ["FirstName", "LastName", "DateOfBirth", "Email", "PhoneNumber"],  # GuestID is IDENTITY(1,1)
        "types": ["str", "str", "str", "str", "str"],
    },
    {
        "bulk_file": "room.bulk",
        "table": "ROOM",
        "columns": ["RoomID", "FK_BranchID", "RoomNumber", "ApartmentType"],
        "types": ["str", "num", "str", "str"],
    },
    {
        "bulk_file": "stay.bulk",
        "table": "STAY",
        "columns": ["StayID", "FK_GuestID", "FK_RoomID", "CheckinDate", "CheckOutDate", "MealOffer"],
        "types": ["str", "num", "str", "str", "str", "str"],
    },
    {
        "bulk_file": "request.bulk",
        "table": "REQUEST",
        "columns": [
            "RequestID", "FK_StayID", "FK_EmployeeID",
            "Category", "RequestTime", "ResolutionTime", "ManagerIntervention"
        ],
        "types": ["str", "str", "str", "str", "str", "str", "bit"],
    },
    {
        "bulk_file": "survey.bulk",
        "table": "SURVEY",
        "columns": ["SurveyID", "FK_StayID", "OverallRating", "StaffRating", "ResponseRating"],
        "types": ["str", "str", "num", "num", "num"],
    },
]


def format_sql_value(raw: str, col_type: str) -> str:
    val = raw.strip() if raw is not None else ""
    if val == "" or val.upper() == "NULL":
        return "NULL"
    if col_type == "bit":
        return "1" if val.lower() in ("1", "true", "t", "yes") else "0"
    if col_type == "num":
        return val
    escaped = val.replace("'", "''")
    return f"'{escaped}'"


def load_temp_rows(bulk_path: Path, expected_cols: int, max_rows: int | None) -> list[list[str]]:
    temp_rows: list[list[str]] = []
    with bulk_path.open("r", encoding="utf-8", newline="") as f:
        reader = csv.reader(f, delimiter=DELIMITER)
        for row in reader:
            if not row or all(cell.strip() == "" for cell in row):
                continue
            if len(row) != expected_cols:
                raise ValueError(
                    f"{bulk_path} line {reader.line_num}: "
                    f"expected {expected_cols} columns, got {len(row)}: {row}"
                )
            temp_rows.append(row)
            if max_rows is not None and len(temp_rows) >= max_rows:
                break
    return temp_rows


def generate_marble_guest_request_sql(bulk_dir: Path = BULK_DIR, output_sql: Path = OUTPUT_SQL) -> None:
    if not bulk_dir.exists() or not bulk_dir.is_dir():
        raise FileNotFoundError(f"Bulk directory not found: {bulk_dir.resolve()}")

    output_sql.parent.mkdir(parents=True, exist_ok=True)

    with output_sql.open("w", encoding="utf-8") as out:
        out.write("use MarbleGuestRequest\ngo\n\n")

        for cfg in TABLES:
            bulk_path = bulk_dir / cfg["bulk_file"]
            if not bulk_path.exists():
                raise FileNotFoundError(f"Missing bulk file: {bulk_path.resolve()}")

            temp_rows = load_temp_rows(
                bulk_path,
                len(cfg["columns"]),
                MAX_ROWS_PER_TABLE,
            )
            col_clause = ", ".join(f'"{c}"' for c in cfg["columns"])
            out.write(f"-- Table: {cfg['table']}\n")

            for row in temp_rows:
                values_sql = ", ".join(
                    format_sql_value(cell, col_type)
                    for cell, col_type in zip(row, cfg["types"])
                )
                out.write(f'insert into {cfg["table"]} ({col_clause}) values ({values_sql});\n')

            out.write("\n")

            # Clean up temporary staging list before processing the next table
            temp_rows.clear()
            del temp_rows

    print(f"Generated {output_sql.resolve()}")


if __name__ == "__main__":
    generate_marble_guest_request_sql()