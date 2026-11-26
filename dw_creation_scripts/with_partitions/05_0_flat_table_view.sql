-- Partitioned variant projects the fact partitioning columns (STAY_FACT.CheckoutDate, GUEST_REQUEST.RequestDate)
-- directly, so date filters on the views can eliminate fact partitions; the DATE joins still supply calendar attributes.
USE MarbleGuestRequestDW;
GO

-- ============================================================================
-- FlatTable (non-materialized view): one row per STAY_FACT row (Fact 1 of the semantic layer)
-- ============================================================================
CREATE OR ALTER VIEW dbo.FlatTable
AS
SELECT
    -- Fact
    sf.Id_Stay,
    sf.SurveyID,
    sf.LengthOfStayDays,
    sf.TotalRequestsCount,
    sf.TotalComplaintsCount,
    sf.OverallRating,
    sf.StaffRating,
    sf.ResponseRating,
    sf.StayCount,
    CAST(CASE
        WHEN sf.TotalRequestsCount = 0 THEN 'No Requests'
        WHEN sf.TotalRequestsCount <= 3 THEN '1-3 Requests'
        ELSE 'More than 3 Requests'
    END AS VARCHAR(20))                                AS StayRequestVolumeCategory,

    -- Stay profile
    sp.StayID,
    sp.MealOffer,

    -- Room
    r.RoomID,
    r.RoomNumber,
    r.ApartmentType,

    -- Hotel branch (age category on the check-out date)
    hb.BranchID,
    hb.BranchName,
    hb.City,
    hb.[Address],
    hb.PostalCode,
    hb.YearOpened,
    CAST(CASE
        WHEN d_out.[Year] - hb.YearOpened > 15 THEN 'Legacy (+15 years)'
        WHEN d_out.[Year] - hb.YearOpened >= 5 THEN 'Modern (5-15 years)'
        ELSE 'New (up to 5 years)'
    END AS VARCHAR(20))                                AS BranchOpeningCategory,

    -- Guest
    g.GuestID,
    g.FirstName,
    g.LastName,
    g.Email,
    g.PhoneNumber,
    g.DateOfBirth,
    g.AgeCategoryGuest,

    -- Check-in date (role-playing DATE)
    d_in.[Year]                                        AS CheckinYear,
    d_in.[Month]                                       AS CheckinMonth,
    d_in.MonthNo                                       AS CheckinMonthNo,
    d_in.[Date]                                        AS CheckinDate,
    d_in.DayOfWeek                                     AS CheckinDayOfWeek,
    d_in.DayOfWeekNo                                   AS CheckinDayOfWeekNo,
    d_in.WorkingDay                                    AS WorkingCheckinDay,
    d_in.Vacation                                      AS VacationCheckinDay,
    d_in.Holiday                                       AS HolidayCheckinDay,

    -- Check-out date (role-playing DATE)
    d_out.[Year]                                       AS CheckoutYear,
    d_out.[Month]                                      AS CheckoutMonth,
    d_out.MonthNo                                      AS CheckoutMonthNo,
    sf.CheckoutDate                                    AS CheckoutDate,  -- fact partitioning column
    d_out.DayOfWeek                                    AS CheckoutDayOfWeek,
    d_out.DayOfWeekNo                                  AS CheckoutDayOfWeekNo,
    d_out.WorkingDay                                   AS WorkingCheckoutDay,
    d_out.Vacation                                     AS VacationCheckoutDay,
    d_out.Holiday                                      AS HolidayCheckoutDay
FROM dbo.STAY_FACT        AS sf
JOIN dbo.STAY_PROFILE     AS sp    ON sp.Id_StayProfile = sf.Id_StayProfile
JOIN dbo.ROOM             AS r     ON r.Id_Room         = sf.Id_Room
JOIN dbo.HOTEL_BRANCH     AS hb    ON hb.Id_Branch      = sf.Id_Branch
JOIN dbo.GUEST            AS g     ON g.Id_Guest        = sf.Id_Guest
JOIN dbo.[DATE]           AS d_in  ON d_in.Id_Date      = sf.Id_CheckinDate
JOIN dbo.[DATE]           AS d_out ON d_out.Id_Date     = sf.Id_CheckoutDate;
GO

-- ============================================================================
-- FlatTable2 (non-materialized view): one row per GUEST_REQUEST row (Fact 2 of the semantic layer)
-- The 3-level management hierarchy (HotelManager -> DepartmentManager -> EmployeeID) is flattened by
-- traversing the recursive BRIDGE_EMPLOYEE_HIERARCHY; only manager versions valid on the request date are used.
-- ============================================================================
CREATE OR ALTER VIEW dbo.FlatTable2
AS
SELECT
    -- Fact
    gr.Id_Request,
    gr.Id_Employee,
    gr.RequestID,
    gr.ResponseTimeMinutes,
    gr.ManagerInterventionCount,
    gr.RequestCount,

    -- Junk
    j.Category,

    -- Stay profile
    sp.StayID,
    sp.MealOffer,

    -- Employee (version valid on the request date)
    e.EmployeeID,
    e.FirstName,
    e.LastName,
    e.NameAndSurname,
    e.[Role],
    e.Education,
    e.DateOfAcceptance,
    CAST(CASE
        WHEN xp.Years < 1  THEN 'up to one year'
        WHEN xp.Years <= 5 THEN 'between one and five years'
        ELSE 'more than five years'
    END AS VARCHAR(30))                                AS WorkExperience,
    e.DateOfBirth,
    e.AgeCategory,

    -- Management hierarchy from the bridge (NULL when the employee is above that level)
    hm.HotelManager,
    dm.DepartmentManager,

    -- Room
    r.RoomID,
    r.RoomNumber,
    r.ApartmentType,

    -- Hotel branch (age category on the request date)
    hb.BranchID,
    hb.BranchName,
    hb.City,
    hb.[Address],
    hb.PostalCode,
    hb.YearOpened,
    CAST(CASE
        WHEN d_req.[Year] - hb.YearOpened > 15 THEN 'Legacy (+15 years)'
        WHEN d_req.[Year] - hb.YearOpened >= 5 THEN 'Modern (5-15 years)'
        ELSE 'New (up to 5 years)'
    END AS VARCHAR(20))                                AS BranchOpeningCategory,

    -- Request time
    t.TimeOfDay,
    t.[Hour],

    -- Request date (role-playing DATE)
    d_req.[Year]                                       AS RequestYear,
    d_req.[Month]                                      AS RequestMonth,
    d_req.MonthNo                                      AS RequestMonthNo,
    gr.RequestDate                                     AS RequestDate,   -- fact partitioning column
    d_req.DayOfWeek                                    AS RequestDayOfWeek,
    d_req.DayOfWeekNo                                  AS RequestDayOfWeekNo,
    d_req.WorkingDay                                   AS WorkingRequestDay,
    d_req.Vacation                                     AS VacationRequestDay,
    d_req.Holiday                                      AS HolidayRequestDay,

    -- Resolution date (role-playing DATE)
    d_res.[Year]                                       AS ResolutionYear,
    d_res.[Month]                                      AS ResolutionMonth,
    d_res.MonthNo                                      AS ResolutionMonthNo,
    d_res.[Date]                                       AS ResolutionDate,
    d_res.DayOfWeek                                    AS ResolutionDayOfWeek,
    d_res.DayOfWeekNo                                  AS ResolutionDayOfWeekNo,
    d_res.WorkingDay                                   AS WorkingResolutionDay,
    d_res.Vacation                                     AS VacationResolutionDay,
    d_res.Holiday                                      AS HolidayResolutionDay
FROM dbo.GUEST_REQUEST    AS gr
JOIN dbo.JUNK             AS j     ON j.Id_Junk         = gr.Id_Junk
JOIN dbo.STAY_PROFILE     AS sp    ON sp.Id_StayProfile = gr.Id_StayProfile
JOIN dbo.EMPLOYEE         AS e     ON e.Id_Employee     = gr.Id_Employee
JOIN dbo.ROOM             AS r     ON r.Id_Room         = gr.Id_Room
JOIN dbo.HOTEL_BRANCH     AS hb    ON hb.Id_Branch      = gr.Id_Branch
JOIN dbo.[TIME]           AS t     ON t.Id_Time         = gr.Id_Time
JOIN dbo.[DATE]           AS d_req ON d_req.Id_Date     = gr.Id_RequestDate
JOIN dbo.[DATE]           AS d_res ON d_res.Id_Date     = gr.Id_ResolutionDate
CROSS APPLY (
    -- Full years on the current position on the request date
    SELECT DATEDIFF(YEAR, e.DateOfAcceptance, d_req.[Date])
           - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, e.DateOfAcceptance, d_req.[Date]), e.DateOfAcceptance) > d_req.[Date]
                  THEN 1 ELSE 0 END AS Years
) AS xp
OUTER APPLY (
    -- Root of the hierarchy (Head Manager of the hotel): the ancestor whose bridge row has IsTopFlag = 1
    SELECT TOP (1) m.NameAndSurname AS HotelManager
    FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY AS b
    JOIN dbo.EMPLOYEE AS m ON m.Id_Employee = b.Id_Manager
    WHERE b.Id_Employee = gr.Id_Employee
      AND b.IsTopFlag = 1
      AND d_req.[Date] BETWEEN m.ValidFrom AND m.ValidTo
    ORDER BY b.DepthDistance DESC
) AS hm
OUTER APPLY (
    -- Department manager: the ancestor (or the employee itself) that reports directly to the root
    SELECT TOP (1) m.NameAndSurname AS DepartmentManager
    FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY AS b
    JOIN dbo.EMPLOYEE AS m ON m.Id_Employee = b.Id_Manager
    JOIN dbo.BRIDGE_EMPLOYEE_HIERARCHY AS top_ ON top_.Id_Employee = b.Id_Manager
                                              AND top_.DepthDistance = 1
                                              AND top_.IsTopFlag = 1
    WHERE b.Id_Employee = gr.Id_Employee
      AND d_req.[Date] BETWEEN m.ValidFrom AND m.ValidTo
    ORDER BY b.DepthDistance DESC
) AS dm;
GO

-- ===================== Descriptions (dbo.SetDesc from 02_extended_properties.sql) =====================
EXEC dbo.SetDesc N'FlatTable', NULL, N'Semantic layer view (One Big Table, Fact 1). One row describes one stay with denormalized stay profile, room, branch, guest, check-in and check-out date attributes and survey scores.';
EXEC dbo.SetDesc N'FlatTable', N'Id_Stay',                   N'Surrogate key of the stay fact; used as the Stay cube primary key.';
EXEC dbo.SetDesc N'FlatTable', N'StayRequestVolumeCategory', N'Requests logged during the stay: No Requests, 1-3 Requests, More than 3 Requests.';
EXEC dbo.SetDesc N'FlatTable', N'BranchOpeningCategory',     N'Age of the branch on the check-out date: Legacy (+15 years), Modern (5-15 years), New (up to 5 years).';
EXEC dbo.SetDesc N'FlatTable', N'CheckinDate',               N'Check-in calendar date.';
EXEC dbo.SetDesc N'FlatTable', N'CheckoutDate',              N'Check-out calendar date (the survey month).';

EXEC dbo.SetDesc N'FlatTable2', NULL, N'Semantic layer view (One Big Table, Fact 2). One row describes one guest request with denormalized category, stay profile, employee and management hierarchy, room, branch, time and date attributes.';
EXEC dbo.SetDesc N'FlatTable2', N'Id_Request',            N'Surrogate key of the request fact; used as the GuestRequest cube primary key.';
EXEC dbo.SetDesc N'FlatTable2', N'Id_Employee',           N'Employee version key; joins the request to BRIDGE_EMPLOYEE_HIERARCHY.';
EXEC dbo.SetDesc N'FlatTable2', N'WorkExperience',        N'Experience on the position on the request date: up to one year, between one and five years, more than five years.';
EXEC dbo.SetDesc N'FlatTable2', N'HotelManager',          N'Head Manager of the hotel (root of the recursive hierarchy) valid on the request date.';
EXEC dbo.SetDesc N'FlatTable2', N'DepartmentManager',     N'Functional group supervisor (direct subordinate of the root on the path to the employee); the employee for department leads, NULL for the Head Manager.';
EXEC dbo.SetDesc N'FlatTable2', N'BranchOpeningCategory', N'Age of the branch on the request date: Legacy (+15 years), Modern (5-15 years), New (up to 5 years).';
GO

-- ===================== Test queries =====================

SELECT TOP (20) * FROM dbo.FlatTable  ORDER BY CheckoutDate, StayID;
SELECT TOP (30) * FROM dbo.FlatTable2 ORDER BY RequestDate, RequestID;
GO

-- The views must keep the fact grain (no duplicated rows from the hierarchy lookups).
SELECT (SELECT COUNT(*) FROM dbo.FlatTable)  AS FlatTableRows,  (SELECT COUNT(*) FROM dbo.STAY_FACT)     AS StayFactRows,
       (SELECT COUNT(*) FROM dbo.FlatTable2) AS FlatTable2Rows, (SELECT COUNT(*) FROM dbo.GUEST_REQUEST) AS GuestRequestRows;
GO
