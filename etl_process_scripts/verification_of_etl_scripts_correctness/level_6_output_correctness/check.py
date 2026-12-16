"""Level 6: does the full ETL produce the expected rows and values on synthetic test data?

Levels 1-5 inspect the SQL code statically. Level 6 executes the real 02_ETL.py
against the existing Docker SQL Server containers (mssql-source-db and mssql-db)
on small synthetic boundary-case fixtures:
  1. Batch 1 (--to 2024-12-31 --csv 9001):
       - STAY0000001 (0 requests, Legacy branch),
       - STAY0000002 (3 requests / 1 complaint, Modern branch exact =5y boundary,
         includes pre-hire nearest-version fallback for EMP0006),
       - STAY0000003 (cross-year stay checked out in 2025, with cross-year request resolution).
  2. Batch 2 (--from 2025-01-01 --csv 9002):
       - EMP0002 promoted to Head Manager on 2025-01-15 -> #LineChange splits EMP0003 so
         2024 requests stay under Alice Boss and 2025 requests roll up to Bob Lead,
       - EMP0004 hits exact 5th work anniversary on 2025-02-10 (tests 5-year boundary!),
       - Guest 1 turns 30 on 2025-02-01 -> GUEST SCD2 moves from 'from 18 to 30' to 'from 30 to 40',
       - STAY0000003 survey completes cross-year checkout, STAY0000004 tests 4 requests ('More than 3 Requests').
  3. Batch 2 replay (same input):
       - Every warehouse table must remain 100% identical (no duplicates, no mutated history, no leftover temp_*).
"""

from collections import Counter

from .fixtures import CSV_BATCH_ONE, CSV_BATCH_TWO, CUTOFF_ONE, FROM_TWO
from .sandbox import SandboxError, test_environment


# Independent hand-computed expected STAY_FACT / FLAT_TABLE rows:
# (StayID, SurveyID, GuestAgeCat, BranchOpeningCat, LengthOfStayDays,
#  TotalRequestsCount, TotalComplaintsCount, StayRequestVolumeCategory, OverallRating)
FIRST_STAYS = [
    ("STAY0000001", "SUR0000001", "from 18 to 30", "Legacy (+15 years)",  "3", "0", "0", "No Requests",  "9"),
    ("STAY0000002", "SUR0000002", "below 15",      "Modern (5-15 years)", "2", "3", "1", "1-3 Requests", "7"),
]

NEXT_STAYS = [
    # Cross-year stay checked out 2025-01-03 (loaded in Batch 2 with Guest 1's new SCD2 age band).
    ("STAY0000003", "SUR0000003", "from 30 to 40", "New (up to 5 years)", "4", "1", "0", "1-3 Requests",         "8"),
    ("STAY0000004", "SUR0000004", "from 30 to 40", "Legacy (+15 years)",  "5", "4", "3", "More than 3 Requests", "5"),
]

# Independent hand-computed expected GUEST_REQUEST / FLAT_TABLE2 rows:
# (RequestID, StayID, Category, RequestDate, ResolutionDate, Hour, TimeOfDay,
#  ResponseTimeMinutes, ManagerInterventionCount, EmployeeID, Role, WorkExperience,
#  HotelManager, DepartmentManager, BranchOpeningCategory)
FIRST_REQUESTS = [
    ("REQ00000001", "STAY0000002", "extra pillows",   "2024-12-21", "2024-12-21", "9",  "Morning",   "15", "0",
     "EMP0003", "Receptionist", "up to one year",             "Alice Boss", "Bob Lead",   "Modern (5-15 years)"),
    ("REQ00000002", "STAY0000002", "equipment issue", "2024-12-21", "2024-12-21", "22", "Night",     "90", "1",
     "EMP0004", "Technician",   "between one and five years", "Alice Boss", "David Tech", "Modern (5-15 years)"),
    # EMP0006 hired 2025-01-20 -> nearest-version fallback; manager valid-on-date columns are NULL in FlatTable2.
    ("REQ00000003", "STAY0000002", "towel exchange",  "2024-12-21", "2024-12-21", "13", "Afternoon", "20", "0",
     "EMP0006", "Head Manager", "up to one year",             "NULL",       "NULL",       "Modern (5-15 years)"),
    # Cross-year resolution (2024-12-31 23:45 -> 2025-01-01 00:15).
    ("REQ00000004", "STAY0000003", "wake-up call",    "2024-12-31", "2025-01-01", "23", "Night",     "30", "0",
     "EMP0003", "Receptionist", "up to one year",             "Alice Boss", "Bob Lead",   "New (up to 5 years)"),
]

NEXT_REQUESTS = [
    # EMP0003 after EMP0002's 2025-01-15 promotion: HotelManager flips to Bob Lead!
    ("REQ00000005", "STAY0000004", "ordering room service",   "2025-02-10", "2025-02-10", "18", "Evening", "25", "0",
     "EMP0003", "Receptionist", "up to one year",       "Bob Lead",   "Clara Desk", "Legacy (+15 years)"),
    # EMP0002 as Head Manager (top -> DepartmentManager is NULL).
    ("REQ00000006", "STAY0000004", "bad service complaint",   "2025-02-10", "2025-02-10", "19", "Evening", "45", "1",
     "EMP0002", "Head Manager", "up to one year",       "Bob Lead",   "NULL",       "Legacy (+15 years)"),
    # EMP0004 on exact 5th anniversary (hired 2020-02-10, request 2025-02-10):
    # EMPLOYEE.WorkExperience switches to 'more than five years' on DATEADD(YEAR, 5, DateOfAcceptance).
    ("REQ00000007", "STAY0000004", "loud neighbor complaint", "2025-02-10", "2025-02-10", "20", "Evening", "40", "0",
     "EMP0004", "Technician",   "more than five years", "Alice Boss", "David Tech", "Legacy (+15 years)"),
    # EMP0005 Head Manager of Branch 2 handling request in Branch 1 stay.
    ("REQ00000008", "STAY0000004", "other complaint",         "2025-02-11", "2025-02-11", "10", "Morning", "15", "0",
     "EMP0005", "Head Manager", "up to one year",       "Eva North",  "NULL",       "Legacy (+15 years)"),
]

VERSION_COLUMNS = {
    "GUEST": "Id_Guest, GuestID, FirstName, LastName, ISNULL(Email, 'NULL'), ISNULL(PhoneNumber, 'NULL'), CONVERT(char(10), DateOfBirth, 23), AgeCategoryGuest",
    "EMPLOYEE": "Id_Employee, EmployeeID, FirstName, LastName, [Role], Education, CONVERT(char(10), DateOfAcceptance, 23), WorkExperience, AgeCategory, CONVERT(char(10), ValidFrom, 23)",
}


def compare(report, label, actual, expected):
    """Reports PASS if both multisets match exactly (order-independent, duplicate-sensitive)."""
    actual_c, expected_c = Counter(actual), Counter(expected)
    if actual_c == expected_c:
        report.ok(label)
    else:
        report.fail(
            f"{label}. Missing: {list((expected_c - actual_c).elements())[:3]}; "
            f"extra or different: {list((actual_c - expected_c).elements())[:3]}."
        )


def check_facts_and_flats(db, report, second_batch):
    """Verifies STAY_FACT, FLAT_TABLE, GUEST_REQUEST, and FLAT_TABLE2 independently."""
    expected_stays = FIRST_STAYS + NEXT_STAYS if second_batch else FIRST_STAYS
    expected_reqs = FIRST_REQUESTS + NEXT_REQUESTS if second_batch else FIRST_REQUESTS

    # 1. FLAT_TABLE (stays + semantic buckets).
    compare(
        report,
        "FLAT_TABLE: stays, guest age bands, branch opening categories, request counts & ratings",
        db.rows(
            "SELECT StayID, SurveyID, AgeCategoryGuest, BranchOpeningCategory, LengthOfStayDays, "
            "TotalRequestsCount, TotalComplaintsCount, StayRequestVolumeCategory, OverallRating "
            "FROM dbo.FLAT_TABLE"
        ),
        expected_stays,
    )

    # 2. STAY_FACT directly joined to dimensions (so a view cannot hide a fact error).
    expected_stay_facts = [
        (sid, sur, age, los, reqs, comps, rating)
        for sid, sur, age, _, los, reqs, comps, _, rating in expected_stays
    ]
    compare(
        report,
        "STAY_FACT: every completed stay once, with correct guest version, length & counts",
        db.rows(
            "SELECT sp.StayID, f.SurveyID, g.AgeCategoryGuest, f.LengthOfStayDays, "
            "f.TotalRequestsCount, f.TotalComplaintsCount, f.OverallRating "
            "FROM dbo.STAY_FACT f "
            "JOIN dbo.STAY_PROFILE sp ON sp.Id_StayProfile = f.Id_StayProfile "
            "JOIN dbo.GUEST g ON g.Id_Guest = f.Id_Guest"
        ),
        expected_stay_facts,
    )
    compare(
        report,
        "STAY_FACT: total row count before joining dimensions",
        db.rows("SELECT COUNT(*) FROM dbo.STAY_FACT"),
        [(str(len(expected_stays)),)],
    )

    # 3. FLAT_TABLE2 (requests + flattened management hierarchy + WorkExperience + BranchOpeningCategory).
    compare(
        report,
        "FLAT_TABLE2: requests, dates, time of day, response minutes, experience & flattened managers",
        db.rows(
            "SELECT RequestID, StayID, Category, CONVERT(char(10), RequestDate, 23), "
            "CONVERT(char(10), ResolutionDate, 23), [Hour], TimeOfDay, ResponseTimeMinutes, "
            "ManagerInterventionCount, EmployeeID, [Role], WorkExperience, "
            "ISNULL(HotelManager, 'NULL'), ISNULL(DepartmentManager, 'NULL'), BranchOpeningCategory "
            "FROM dbo.FLAT_TABLE2"
        ),
        expected_reqs,
    )

    # 4. GUEST_REQUEST directly joined to dimensions (verifies EMPLOYEE.WorkExperience directly!).
    expected_req_facts = [
        (rid, sid, cat, rdate, resdate, hr, tod, mins, mi, eid, role, wxp)
        for rid, sid, cat, rdate, resdate, hr, tod, mins, mi, eid, role, wxp, _, _, _ in expected_reqs
    ]
    compare(
        report,
        "GUEST_REQUEST: every request once, with correct point-in-time employee version & measures",
        db.rows(
            "SELECT f.RequestID, sp.StayID, j.Category, CONVERT(char(10), dreq.[Date], 23), "
            "CONVERT(char(10), dres.[Date], 23), t.[Hour], t.TimeOfDay, f.ResponseTimeMinutes, "
            "f.ManagerInterventionCount, e.EmployeeID, e.[Role], e.WorkExperience "
            "FROM dbo.GUEST_REQUEST f "
            "JOIN dbo.STAY_PROFILE sp ON sp.Id_StayProfile = f.Id_StayProfile "
            "JOIN dbo.JUNK j ON j.Id_Junk = f.Id_Junk "
            "JOIN dbo.[DATE] dreq ON dreq.Id_Date = f.Id_RequestDate "
            "JOIN dbo.[DATE] dres ON dres.Id_Date = f.Id_ResolutionDate "
            "JOIN dbo.[TIME] t ON t.Id_Time = f.Id_Time "
            "JOIN dbo.EMPLOYEE e ON e.Id_Employee = f.Id_Employee"
        ),
        expected_req_facts,
    )
    compare(
        report,
        "GUEST_REQUEST: total row count before joining dimensions",
        db.rows("SELECT COUNT(*) FROM dbo.GUEST_REQUEST"),
        [(str(len(expected_reqs)),)],
    )


def check_versions_and_bridge(db, report, second_batch):
    """Checks SCD2 histories of GUEST & EMPLOYEE and reporting-line integrity of the bridge."""
    # Guest 1 turns 30 on 2025-02-01.
    expected_guest1 = [("from 18 to 30", "0"), ("from 30 to 40", "1")] if second_batch else [("from 18 to 30", "1")]
    compare(
        report,
        "GUEST (SCD2): Guest 1 aging from 29 to 30 preserves old version and opens new current row",
        db.rows("SELECT AgeCategoryGuest, IsCurrent FROM dbo.GUEST WHERE GuestID = 1"),
        expected_guest1,
    )
    # Guest 2 (NULL email/phone) must stay at 1 row across batches.
    compare(
        report,
        "GUEST (SCD2): unchanged guest with NULL contact fields keeps a single current row",
        db.rows("SELECT AgeCategoryGuest, IsCurrent FROM dbo.GUEST WHERE GuestID = 2"),
        [("below 15", "1")],
    )

    # EMP0002 promoted on 2025-01-15.
    expected_emp2 = (
        [("Receptionist", "2024-06-01", "2025-01-14", "0"), ("Head Manager", "2025-01-15", "9999-12-31", "1")]
        if second_batch else
        [("Receptionist", "2024-06-01", "9999-12-31", "1")]
    )
    compare(
        report,
        "EMPLOYEE (SCD2): EMP0002 promotion closes Receptionist on 2025-01-14 and opens Head Manager on 2025-01-15",
        db.rows(
            "SELECT [Role], CONVERT(char(10), ValidFrom, 23), CONVERT(char(10), ValidTo, 23), IsCurrent "
            "FROM dbo.EMPLOYEE WHERE EmployeeID = 'EMP0002'"
        ),
        expected_emp2,
    )

    # EMP0003 reporting-line split via #LineChange on 2025-01-15.
    expected_emp3 = (
        [("Receptionist", "2024-06-10", "2025-01-14", "0"), ("Receptionist", "2025-01-15", "9999-12-31", "1")]
        if second_batch else
        [("Receptionist", "2024-06-10", "9999-12-31", "1")]
    )
    compare(
        report,
        "EMPLOYEE (SCD2): EMP0003 gets reporting-line version on boss promotion date (2025-01-15)",
        db.rows(
            "SELECT [Role], CONVERT(char(10), ValidFrom, 23), CONVERT(char(10), ValidTo, 23), IsCurrent "
            "FROM dbo.EMPLOYEE WHERE EmployeeID = 'EMP0003'"
        ),
        expected_emp3,
    )

    # EMP0004 exact 5th work anniversary on 2025-02-10.
    expected_emp4 = (
        [
            ("up to one year",             "2020-02-10", "2021-02-09", "0"),
            ("between one and five years", "2021-02-10", "2025-02-09", "0"),
            ("more than five years",       "2025-02-10", "9999-12-31", "1"),
        ]
        if second_batch else
        [
            ("up to one year",             "2020-02-10", "2021-02-09", "0"),
            ("between one and five years", "2021-02-10", "9999-12-31", "1"),
        ]
    )
    compare(
        report,
        "EMPLOYEE (SCD2): EMP0004 work-experience anniversaries at +1y and +5y",
        db.rows(
            "SELECT WorkExperience, CONVERT(char(10), ValidFrom, 23), CONVERT(char(10), ValidTo, 23), IsCurrent "
            "FROM dbo.EMPLOYEE WHERE EmployeeID = 'EMP0004'"
        ),
        expected_emp4,
    )

    # Bridge: every version has exactly one top-manager person (no mixed reporting lines).
    compare(
        report,
        "BRIDGE_EMPLOYEE_HIERARCHY: every employee version reaches exactly one top manager person",
        db.rows(
            "SELECT b.Id_Employee FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY b "
            "JOIN dbo.EMPLOYEE m ON m.Id_Employee = b.Id_Manager "
            "WHERE b.IsTopFlag = 1 GROUP BY b.Id_Employee HAVING COUNT(DISTINCT m.EmployeeID) <> 1"
        ),
        [],
    )


def check_batch(db, report, second_batch):
    """Runs all assertions after an ETL execution."""
    check_facts_and_flats(db, report, second_batch)
    check_versions_and_bridge(db, report, second_batch)
    compare(
        report,
        "The ETL removed all temp_* working objects at the end",
        db.rows("SELECT name FROM sys.objects WHERE schema_id = SCHEMA_ID('dbo') AND name LIKE 'temp[_]%'"),
        [],
    )


def snapshot(db):
    """Captures full table states to verify immutability between Batch 1 -> 2 and replay idempotency."""
    state = {
        "GUEST": db.rows(f"SELECT {VERSION_COLUMNS['GUEST']}, IsCurrent FROM dbo.GUEST"),
        "EMPLOYEE": db.rows(f"SELECT {VERSION_COLUMNS['EMPLOYEE']}, CONVERT(char(10), ValidTo, 23), IsCurrent FROM dbo.EMPLOYEE"),
    }
    for table in ("BRIDGE_EMPLOYEE_HIERARCHY", "STAY_FACT", "GUEST_REQUEST", "FLAT_TABLE", "FLAT_TABLE2"):
        state[table] = db.rows(f"SELECT * FROM dbo.{table}")
    return state


def check_history(report, first, second):
    """Verifies Batch 2 only added versions/facts: earlier keys and immutable attributes stay intact."""
    for table in ("GUEST", "EMPLOYEE", "STAY_FACT", "GUEST_REQUEST"):
        old, new = first[table], second[table]
        if table == "GUEST":
            # Strip trailing IsCurrent.
            old, new = [row[:-1] for row in old], [row[:-1] for row in new]
        elif table == "EMPLOYEE":
            # Strip trailing (ValidTo, IsCurrent) — ValidTo and IsCurrent may be closed on Batch 2.
            old, new = [row[:-2] for row in old], [row[:-2] for row in new]
        missing = Counter(old) - Counter(new)
        if missing:
            report.fail(f"{table}: an earlier row disappeared or changed immutable columns: {next(iter(missing))}.")
        else:
            report.ok(f"{table}: earlier rows kept their surrogate keys and immutable attributes.")


def run_scenario(db, report):
    """Runs Batch 1, Batch 2, and Batch 2 replay on the existing containers."""
    print("\n--- Batch 1 (T1): initial load up to 2024-12-31 ---", flush=True)
    db.load_source("source_first.sql")
    db.run_etl(date_to=CUTOFF_ONE, csv_part=CSV_BATCH_ONE)
    check_batch(db, report, second_batch=False)
    first = snapshot(db)

    print("\n--- Batch 2 (T2): promotion, #LineChange, 5y anniversary, guest aging, cross-year checkout ---", flush=True)
    db.load_source("source_next.sql")
    db.run_etl(date_from=FROM_TWO, csv_part=CSV_BATCH_TWO)
    check_batch(db, report, second_batch=True)
    second = snapshot(db)
    check_history(report, first, second)

    print("\n--- Batch 2 replay: idempotency check (same input again) ---", flush=True)
    db.run_etl(date_from=FROM_TWO, csv_part=CSV_BATCH_TWO)
    check_batch(db, report, second_batch=True)
    repeated = snapshot(db)
    for table in second:
        compare(report, f"{table}: replaying Batch 2 kept all rows identical", repeated[table], second[table])


def run(report, dw_container="mssql-db", source_container="mssql-source-db", sa_password=None):
    """Entry point of Level 6, called by __main__.py."""
    try:
        with test_environment(dw_container, source_container, sa_password) as db:
            run_scenario(db, report)
    except (SandboxError, OSError) as error:
        report.fail(str(error))
