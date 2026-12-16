"""The data quality rules checked by level 4."""


# Table -> (script that loads it, expected WHERE filter preventing duplicate inserts).
# Each filter skips rows already present in the warehouse, so running the same batch
# again inserts 0 duplicates. For STAY_FACT and GUEST_REQUEST the filter sits on the
# staging SELECT INTO (#NewStay / #NewRequest) that feeds the dynamic INSERT.
INSERT_GUARDS = {
    "stay_fact": (
        "load_stay_fact.sql",
        "WHERE NOT EXISTS (SELECT 1 FROM dbo.STAY_FACT AS f WHERE f.SurveyID = s.SurveyID COLLATE DATABASE_DEFAULT)",
    ),
    "guest_request": (
        "load_guest_request_fact.sql",
        "WHERE NOT EXISTS (SELECT 1 FROM dbo.GUEST_REQUEST AS f WHERE f.RequestID = r.RequestID COLLATE DATABASE_DEFAULT)",
    ),
    "guest": (
        "load_guest_dimension.sql",
        "WHERE NOT EXISTS (SELECT 1 FROM dbo.GUEST AS d WHERE d.GuestID = s.GuestID AND d.IsCurrent = 1)",
    ),
    "employee": (
        "load_employee_dimension.sql",
        "WHERE NOT EXISTS (SELECT 1 FROM dbo.EMPLOYEE AS d WHERE d.EmployeeID = v.EmployeeID AND d.ValidFrom = v.ValidFrom)",
    ),
    "hotel_branch": (
        "load_hotel_branch_dimension.sql",
        "WHERE NOT EXISTS (SELECT 1 FROM dbo.HOTEL_BRANCH AS d WHERE d.BranchID = s.BranchID)",
    ),
    "room": (
        "load_room_dimension.sql",
        "WHERE NOT EXISTS (SELECT 1 FROM dbo.ROOM AS d WHERE d.RoomID = s.RoomID)",
    ),
    "stay_profile": (
        "load_stay_profile_dimension.sql",
        "WHERE NOT EXISTS (SELECT 1 FROM dbo.STAY_PROFILE AS d WHERE d.StayID = s.StayID)",
    ),
    "date": (
        "create_load_date_dimension.sql",
        "WHERE NOT EXISTS (SELECT 1 FROM dbo.[DATE] AS x WHERE x.[Date] = d.D)",
    ),
    "time": (
        "create_load_time_dimension.sql",
        "WHERE NOT EXISTS (SELECT 1 FROM dbo.[TIME] AS t WHERE t.[Hour] = h.Hr)",
    ),
    "junk": (
        "create_load_junk_dimension.sql",
        "WHERE NOT EXISTS (SELECT 1 FROM dbo.JUNK AS j WHERE j.Category = c.Category)",
    ),
}

# Staging #temp tables whose WHERE clause acts as the anti-duplicate guard for fact INSERTs.
STAGING_GUARD_TABLES = {
    "stay_fact": "#newstay",
    "guest_request": "#newrequest",
}

# Dimensions with SCD2 history and the ONLY columns UPDATE is allowed to touch on existing rows:
#   * GUEST    (IsCurrent-only SCD2): only IsCurrent may be updated.
#   * EMPLOYEE (ValidFrom/ValidTo/IsCurrent SCD2): only ValidTo and IsCurrent may be updated
#              (ValidFrom and all business attributes are immutable).
SCD2_ALLOWED_UPDATE_COLUMNS = {
    "guest": {"iscurrent"},
    "employee": {"validto", "iscurrent"},
}
