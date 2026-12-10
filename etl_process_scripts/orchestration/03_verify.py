#!/usr/bin/env python3
"""Verification of the ETL: checks the loaded data warehouse MarbleGuestRequestDW against the source and against its own rules.

Runs the scripts of verification/ (check_*.sql). Every check prints one line:
    PASS  the check holds (the expected and the actual value are equal)
    FAIL  the check does not hold (the expected value is shown)
    INFO  a number or a listing for the documentation (no expectation)
The exit code is 1 when any check fails. The source is read through the linked server MARBLESRC (made by the ETL step link_source).

    python orchestration/03_verify.py                                   # all checks, the whole loaded period
    python orchestration/03_verify.py --to 2024-12-31                   # after the initial load (source rows up to the cutoff)
    python orchestration/03_verify.py --checks facts scd2_dimensions    # only these checks
    python orchestration/03_verify.py --save ../docs/verification/initial.txt   # also write the report to a file

--from / --to limit the comparison of the facts with the source (the stays checked out / the requests logged in the period,
like 02_ETL.py); use the period that was loaded when the source holds more data than the warehouse.
"""
import argparse
from datetime import date
from pathlib import Path

from utils.utils import DW_DB, ETL_DIR, EtlError, Server, add_connection_args, main_wrapper, step

V = ETL_DIR / "verification"

# name: (file, title)
CHECKS = {
    "row_counts":              ("check_row_counts.sql", "row counts: source vs warehouse"),
    "reference_dimensions":    ("check_reference_dimensions.sql", "TIME, DATE, JUNK (and the Task 4 samples bulk/*.csv)"),
    "scd2_dimensions":         ("check_scd2_dimensions.sql", "SCD2 dimensions GUEST and EMPLOYEE"),
    "bridge":                  ("check_bridge.sql", "BRIDGE_EMPLOYEE_HIERARCHY"),
    "facts":                   ("check_facts.sql", "facts STAY_FACT and GUEST_REQUEST against the source"),
    "constraints_and_indexes": ("check_constraints_and_indexes.sql", "keys, constraints and indexes"),
    "flat_tables":             ("check_flat_tables.sql", "flat tables FLAT_TABLE and FLAT_TABLE2"),
}


def parse_date(s):
    return date.fromisoformat(s)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--from", dest="date_from", type=parse_date, default=date(1900, 1, 1),
                    help="compare the stays checked out / requests logged from this date (yyyy-mm-dd)")
    ap.add_argument("--to", dest="date_to", type=parse_date, default=date(9999, 12, 31),
                    help="compare the stays checked out / requests logged up to this date (inclusive)")
    ap.add_argument("--checks", nargs="+", metavar="CHECK", choices=list(CHECKS),
                    help="run only these checks: " + ", ".join(CHECKS))
    ap.add_argument("--save", metavar="FILE", help="also write the report (PASS / FAIL / INFO lines) to this file")
    add_connection_args(ap)
    a = ap.parse_args()

    def run():
        dw = Server(a.dw_container, a.sa_password)
        step(f"Verification of {DW_DB} ({a.dw_container}), period {a.date_from} .. {a.date_to}")
        dw.check()
        if not dw.database_exists(DW_DB):
            raise EtlError(f"The database {DW_DB} does not exist.")
        report, failed = [f"Verification of {DW_DB}, period {a.date_from} .. {a.date_to}"], 0
        for name in a.checks or list(CHECKS):
            f, title = CHECKS[name]
            step(title)
            report += ["", f"== {title}  [{f}]"]
            out = dw.run_file(V / f, DW_DB, {"FromDate": a.date_from, "ToDate": a.date_to}, title=f)
            for line in out:
                if line.startswith(("PASS", "FAIL", "INFO")):
                    print("      " + line)
                    report.append(line)
                    failed += line.startswith("FAIL")
        summary = f"{failed} check(s) FAILED" if failed else "all checks PASSED"
        report += ["", summary]
        if a.save:
            Path(a.save).parent.mkdir(parents=True, exist_ok=True)
            Path(a.save).write_text("\n".join(report) + "\n", encoding="utf-8")
            print(f"\n  report written to {a.save}")
        if failed:
            raise EtlError(summary)
        print(f"\n  {summary}")

    main_wrapper(run)


if __name__ == "__main__":
    main()
