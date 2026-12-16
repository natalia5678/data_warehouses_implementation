"""Level 6 execution harness using the existing Docker containers (mssql-source-db & mssql-db).

Per the Task 5 - Part II instruction note, instead of spinning up two extra Docker
containers, this harness reuses the existing source and data-warehouse containers:
  1. Verifies both containers are up and MarbleGuestRequest / MarbleGuestRequestDW exist.
  2. Cleans both databases using the repository cleaning scripts.
  3. Writes temporary CSV snapshots 9001/9002 into data_sources/ (mounted at /dw_data/sources)
     and ALWAYS removes them in the finally block.
  4. Loads source_first.sql / source_next.sql via sqlcmd stdin into MarbleGuestRequest,
     runs the real orchestration/02_ETL.py, and queries MarbleGuestRequestDW for assertions.
"""

import subprocess
import sys
from contextlib import contextmanager
from pathlib import Path

from ..utils.paths import ROOT, SOURCES, VERIFICATION
from .fixtures import write_test_csvs


SQLCMD = "/opt/mssql-tools18/bin/sqlcmd"
SOURCE_DB = "MarbleGuestRequest"
DW_DB = "MarbleGuestRequestDW"
HERE = Path(__file__).resolve().parent


class SandboxError(Exception):
    """Preparing the test environment or running a step failed."""


def _docker(*args, input_text=None, check=True, timeout=300):
    try:
        result = subprocess.run(
            ["docker", *args],
            input=input_text,
            capture_output=True,
            text=True,
            encoding="utf-8",
            errors="replace",
            timeout=timeout,
        )
    except FileNotFoundError as error:
        raise SandboxError("Docker not found. Start Docker Desktop first.") from error
    except subprocess.TimeoutExpired as error:
        raise SandboxError(f"Docker: command {args[0]} timed out.") from error
    if check and result.returncode:
        raise SandboxError(f"Docker: {args[0]} failed.\n{result.stderr}{result.stdout}".strip())
    return result


class ExistingContainersEnv:
    """Operations against the existing source and warehouse SQL Server containers."""

    def __init__(self, dw_container, source_container, sa_password):
        self.warehouse = dw_container
        self.source = source_container
        self.password = sa_password

    def sql(self, container, *args, input_text=None, check=True):
        # docker exec takes -i only when piping stdin.
        exec_flags = ["exec", "-i"] if input_text is not None else ["exec"]
        return _docker(
            *exec_flags, container, SQLCMD,
            "-S", "localhost", "-U", "sa", "-P", self.password,
            "-C", "-b", "-I", *args,
            input_text=input_text, check=check, timeout=180,
        )

    def check_ready(self):
        for container, label in ((self.source, "source"), (self.warehouse, "warehouse")):
            res = self.sql(container, "-l", "5", "-Q", "SELECT 1", check=False)
            if res.returncode != 0:
                raise SandboxError(
                    f"Cannot reach {label} SQL Server container '{container}'. "
                    f"Start containers with 'docker compose up -d'.\n{res.stderr}{res.stdout}".strip()
                )
        # Ensure source DB exists; create it from schema if needed.
        src_exists = self.scalar(self.source, "master", f"SELECT CASE WHEN DB_ID(N'{SOURCE_DB}') IS NULL THEN 0 ELSE 1 END")
        if src_exists != "1":
            schema_sql = (SOURCES / "MarbleGuestRequest_schema.sql").read_text(encoding="utf-8-sig")
            self.sql(self.source, "-d", "master", input_text=schema_sql)
        # Warehouse DB must already exist (created from dw_creation_scripts/).
        dw_exists = self.scalar(self.warehouse, "master", f"SELECT CASE WHEN DB_ID(N'{DW_DB}') IS NULL THEN 0 ELSE 1 END")
        if dw_exists != "1":
            raise SandboxError(
                f"Database {DW_DB} does not exist in '{self.warehouse}'. "
                "Create it first using dw_creation_scripts/."
            )

    def clean_both(self):
        """Resets both MarbleGuestRequestDW and MarbleGuestRequest data (structures stay intact)."""
        clean_dw = VERIFICATION.parent / "data_warehouse_cleaning" / "clean_data_warehouse_data.sql"
        clean_src = VERIFICATION.parent / "data_sources_cleaning" / "clean_database_marble_guest_request.sql"
        self.sql(self.warehouse, "-d", DW_DB, "-i", f"/dw_data/etl_process_scripts/data_warehouse_cleaning/{clean_dw.name}")
        self.sql(self.source, "-d", SOURCE_DB, "-i", f"/dw_data/etl_process_scripts/data_sources_cleaning/{clean_src.name}")

    def load_source(self, filename):
        """Executes a synthetic source SQL fixture (source_first.sql / source_next.sql) into MarbleGuestRequest."""
        sql_text = (HERE / filename).read_text(encoding="utf-8-sig")
        self.sql(self.source, "-d", SOURCE_DB, input_text=sql_text)

    def run_etl(self, *, date_from=None, date_to=None, csv_part=9001):
        """Runs the real orchestration/02_ETL.py against the existing containers."""
        cmd = [
            sys.executable,
            str(VERIFICATION.parent / "orchestration" / "02_ETL.py"),
            "--dw-container", self.warehouse,
            "--sa-password", self.password,
            "--csv", str(csv_part),
        ]
        if date_from:
            cmd += ["--from", date_from]
        if date_to:
            cmd += ["--to", date_to]
        try:
            result = subprocess.run(cmd, cwd=ROOT, timeout=600)
        except subprocess.TimeoutExpired as error:
            raise SandboxError("02_ETL.py did not finish within 10 minutes.") from error
        if result.returncode:
            raise SandboxError(f"02_ETL.py failed (exit code {result.returncode}). See output above.")

    def scalar(self, container, database, query):
        res = self.sql(container, "-d", database, "-h", "-1", "-W", "-Q", "SET NOCOUNT ON; " + query)
        lines = [line.strip() for line in res.stdout.splitlines() if line.strip()]
        return lines[0] if lines else ""

    def rows(self, query):
        """Runs a SELECT in MarbleGuestRequestDW and returns rows as tuples of strings."""
        result = self.sql(
            self.warehouse, "-d", DW_DB, "-h", "-1", "-W", "-s", "|", "-w", "65535",
            "-Q", "SET NOCOUNT ON; " + query,
        )
        return [
            tuple(field.strip() for field in line.split("|"))
            for line in result.stdout.splitlines()
            if line.strip()
        ]


@contextmanager
def test_environment(dw_container="mssql-db", source_container="mssql-source-db", sa_password=None):
    """Prepares clean test state on the existing containers and removes temporary 9001/9002 CSVs on exit."""
    env = ExistingContainersEnv(dw_container, source_container, sa_password)
    env.check_ready()
    created_csvs = write_test_csvs(SOURCES)
    try:
        env.clean_both()
        yield env
    finally:
        for path in created_csvs:
            try:
                path.unlink(missing_ok=True)
            except OSError:
                pass
