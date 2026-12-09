"""Splits the generated hotel data into two snapshots of the source systems, like the sample project's
1.BillMaster.sql / 2.BillMaster.sql and 1.CEOs.xlsx / 2.CEOs.xlsx.

    python data_sources/split_snapshots.py

Snapshot 1 = the state of the systems at the end of the cutoff day (2024-12-31), snapshot 2 = what was added later:

    1.MarbleGuestRequest.sql   all BRANCH, EMPLOYEE, GUEST and ROOM rows; the stays checked in up to the cutoff, the requests
                               logged up to the cutoff and the surveys of the stays checked out up to the cutoff
    2.MarbleGuestRequest.sql   the remaining stays, requests and surveys (loaded AFTER 1.MarbleGuestRequest.sql)
    1.hotel_branches.csv       hotel_data.csv Sheet 1 as known at the cutoff (all branches)
    1.hotel_employees.csv      hotel_data.csv Sheet 2 as known at the cutoff: a later position stint of an employee (a row
                               accepted after the cutoff when the employee already has an earlier row, e.g. the promotion of
                               EMP0101 on 2025-01-02) is not known yet. The first row of every employee is always kept: many
                               generated hire dates are later than the employee's first requests.
    2.hotel_branches.csv       Sheet 1, complete
    2.hotel_employees.csv      Sheet 2, complete (brings the SCD2 change)

The INSERT statements are written by generate_inserts.py's helpers, so both dumps have the format of MarbleGuestRequest.sql.
Standard library only. The input files are not modified.
"""
import csv
from datetime import datetime
from pathlib import Path

from generate_inserts import TABLES, format_sql_value, load_temp_rows

HERE = Path(__file__).resolve().parent
BULK_DIR = HERE / "generated_data"
CUTOFF = datetime(2024, 12, 31, 23, 59, 59)
ACCEPTANCE = "Date of acceptance for work on the current position"
BATCH_ROWS = 10_000


def ts(text):
    return datetime.strptime(text.strip(), "%Y-%m-%d %H:%M:%S")


def write_dump(path, parts):
    """parts: list of (table config, rows) in foreign-key order.

    A "go" ends every table and every BATCH_ROWS rows (like the sample's dumps, which have one batch per table): one batch of
    the whole file (300k statements) is too big for sqlcmd / SQL Server to compile at once."""
    with path.open("w", encoding="utf-8", newline="\n") as out:
        out.write("use MarbleGuestRequest\ngo\n\n")
        for cfg, rows in parts:
            col_clause = ", ".join(f'"{c}"' for c in cfg["columns"])
            out.write(f"-- Table: {cfg['table']}\n")
            for i, row in enumerate(rows, 1):
                values_sql = ", ".join(format_sql_value(cell, t) for cell, t in zip(row, cfg["types"]))
                out.write(f'insert into {cfg["table"]} ({col_clause}) values ({values_sql});\n')
                if i % BATCH_ROWS == 0 and i < len(rows):
                    out.write("go\n")
            out.write("go\n\n")
    print(f"  {path.name}: " + ", ".join(f"{cfg['table']} {len(rows)}" for cfg, rows in parts))


def split_database():
    data = {cfg["table"]: (cfg, load_temp_rows(BULK_DIR / cfg["bulk_file"], len(cfg["columns"]), None)) for cfg in TABLES}
    stay_cfg, stays = data["STAY"]
    req_cfg, requests = data["REQUEST"]
    sur_cfg, surveys = data["SURVEY"]

    stays_1 = [s for s in stays if ts(s[3]) <= CUTOFF]                    # CheckinDate
    stays_2 = [s for s in stays if ts(s[3]) > CUTOFF]
    checkout = {s[0]: ts(s[4]) for s in stays}                            # StayID -> CheckOutDate
    requests_1 = [r for r in requests if ts(r[4]) <= CUTOFF]              # RequestTime
    requests_2 = [r for r in requests if ts(r[4]) > CUTOFF]
    surveys_1 = [v for v in surveys if checkout[v[1]] <= CUTOFF]         # survey filled in after the check-out
    surveys_2 = [v for v in surveys if checkout[v[1]] > CUTOFF]

    # every row of snapshot 1 must reference only rows of snapshot 1
    known = {s[0] for s in stays_1}
    bad = [r[0] for r in requests_1 if r[1] not in known] + [v[0] for v in surveys_1 if v[1] not in known]
    if bad:
        raise SystemExit(f"Snapshot 1 references stays of snapshot 2: {bad[:5]} ...")

    static = [data[t] for t in ("BRANCH", "EMPLOYEE", "GUEST", "ROOM")]
    write_dump(HERE / "1.MarbleGuestRequest.sql", static + [(stay_cfg, stays_1), (req_cfg, requests_1), (sur_cfg, surveys_1)])
    write_dump(HERE / "2.MarbleGuestRequest.sql", [(stay_cfg, stays_2), (req_cfg, requests_2), (sur_cfg, surveys_2)])


def copy_csv(src, dst, keep=lambda row, seen: True):
    with src.open(encoding="utf-8", newline="") as f:
        reader = csv.DictReader(f)
        rows = list(reader)
        header = reader.fieldnames
    seen, kept = set(), []
    for row in rows:
        if keep(row, seen):
            kept.append(row)
        seen.add(row.get("EmployeeID"))
    with dst.open("w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=header, lineterminator="\n")
        w.writeheader()
        w.writerows(kept)
    print(f"  {dst.name}: {len(kept)} of {len(rows)} rows")


def split_csv():
    cutoff = CUTOFF.date().isoformat()
    copy_csv(HERE / "hotel_branches.csv", HERE / "1.hotel_branches.csv")
    copy_csv(HERE / "hotel_branches.csv", HERE / "2.hotel_branches.csv")
    copy_csv(HERE / "hotel_employees.csv", HERE / "1.hotel_employees.csv",
             keep=lambda row, seen: row["EmployeeID"] not in seen or row[ACCEPTANCE] <= cutoff)
    copy_csv(HERE / "hotel_employees.csv", HERE / "2.hotel_employees.csv")


if __name__ == "__main__":
    print(f"Splitting at {CUTOFF}")
    split_database()
    split_csv()
