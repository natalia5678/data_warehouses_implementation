"""Entry point of the verification: python -m etl_process_scripts.verification_of_etl_scripts_correctness [check].

Selects the checks from the command line, runs them and prints one common summary.
Levels 1-5 only read the SQL code. Level 6 runs the whole ETL against the existing
Docker containers (mssql-source-db and mssql-db) on synthetic test data.
"""

import argparse
import os
import sys
from pathlib import Path

from .utils.report import Report


# Levels 1-5: they analyse the code and need no database.
STATIC = ("syntax", "schema", "security", "data-quality", "business")

# Names accepted on the command line -> the checks they run.
CHECKS = {
    "syntax": ("syntax",),
    "schema": ("schema",),
    "security": ("security",),
    "data-quality": ("data-quality",),
    "business": ("business",),
    "output": ("output",),
    "technical": ("syntax", "schema", "security", "data-quality"),
    "static": STATIC,
    "all": (*STATIC, "output"),
}

DEFAULT_PASSWORD = os.environ.get("MSSQL_SA_PASSWORD", "Kaladin123@kaladin!")


def main():
    """Runs the selected checks and returns the exit code (0 pass, 1 FAIL, 2 only REVIEW)."""
    parser = argparse.ArgumentParser(
        description="ETL verification (Levels 1-6). Levels 1-5 analyse the SQL code; "
                    "level 6 runs the ETL against the existing Docker SQL Server containers on synthetic data."
    )
    parser.add_argument("check", nargs="?", choices=CHECKS,
                        help="all (default) runs levels 1-6, static levels 1-5, output level 6")
    parser.add_argument("--partitioned", action="store_true",
                        help="use the partitioned warehouse schema for static checks")
    parser.add_argument("--etl-dir", type=Path,
                        help="folder with a copy of the ETL scripts, e.g. for an exercise")
    parser.add_argument("--dw-container", default="mssql-db",
                        help="existing warehouse SQL Server container for level 6 (default: mssql-db)")
    parser.add_argument("--source-container", default="mssql-source-db",
                        help="existing source SQL Server container for level 6 (default: mssql-source-db)")
    parser.add_argument("--sa-password", default=DEFAULT_PASSWORD,
                        help="sa password for level 6 (default: env MSSQL_SA_PASSWORD or docker-compose default)")
    args = parser.parse_args()

    # --partitioned and --etl-dir change only the input of the static levels,
    # so without an explicit check name they select "static" instead of "all".
    custom_input = args.partitioned or args.etl_dir is not None
    selected = CHECKS[args.check or ("static" if custom_input else "all")]
    if "output" in selected and custom_input:
        parser.error("Level 6 runs the original ETL against the existing containers. Use 'static' with --partitioned / --etl-dir.")

    report = Report()
    if any(check in STATIC for check in selected):
        run_static(args, selected, report)
    if "output" in selected:
        # Level 6 runs even if a static level failed: it is independent of them.
        from .level_6_output_correctness.check import run
        print("\n--- Level 6: output correctness ---", flush=True)
        run(report, dw_container=args.dw_container, source_container=args.source_container, sa_password=args.sa_password)
    return report.finish()


def run_static(args, selected, report):
    """Runs levels 1-5: reads the SQL files once and passes them to every selected check."""
    try:
        from .utils.dynamic_sql import embedded_sql
        from .utils.source import read_script
    except ModuleNotFoundError as error:
        if error.name != "sqlfluff":
            raise
        report.fail(
            "SQLFluff is missing. Run: .venv/Scripts/pip install -r "
            "etl_process_scripts/verification_of_etl_scripts_correctness/requirements.txt"
        )
        return

    from .utils.paths import ETL, schema_paths
    from .level_1_sql_syntax_correctness import check as syntax
    from .level_2_schema import check as schema
    from .level_3_security import check as security
    from .level_3_security import injection
    from .level_4_data_warehouse_data_quality_rules_compliance import check as data_quality
    from .level_5_compliance_with_business_requirements_and_assumptions import check as business

    etl = args.etl_dir if args.etl_dir is not None else ETL

    print("--- Reading the ETL files ---")
    try:
        script_files = sorted(etl.glob("*.sql"))
        if not script_files:
            report.fail(f"No SQL files found in the folder {etl}.")
            return
        scripts = [read_script(path, report) for path in script_files]
        schema_parts = []
        if "schema" in selected:
            schema_parts = [read_script(path, report) for path in schema_paths(args.partitioned)]
        parts = embedded_sql(
            scripts, args.partitioned, report,
            review_dynamic=any(name in selected for name in ("syntax", "schema", "security")),
        )
    except OSError as error:
        report.fail(f"Cannot read the files: {error}.")
        return

    print(f"ETL files: {len(scripts)}, embedded SQL fragments: {len(parts) - len(scripts)}")

    if "syntax" in selected:
        print("\n--- Level 1: syntax ---")
        syntax.check(parts, report)
    if "schema" in selected:
        print("\n--- Level 2: schema ---")
        schema.check(parts, schema_parts, report, args.partitioned)
    if "security" in selected:
        print("\n--- Level 3: security ---")
        security.check(parts, report)
        # Reads the original files again: read_script() has replaced the $(...) variables.
        injection.check_sqlcmd_inputs(script_files, report)
        injection.check_dynamic_sql(parts, report)
    if "data-quality" in selected:
        print("\n--- Level 4: data quality rules ---")
        data_quality.check(parts, report)
    if "business" in selected:
        print("\n--- Level 5: business requirements and assumptions ---")
        business.check(parts, report)


if __name__ == "__main__":
    sys.stdout.reconfigure(errors="backslashreplace")
    sys.stderr.reconfigure(errors="backslashreplace")
    raise SystemExit(main())
