-- Partitioned variant projects Id_CheckoutDate and Id_RequestDate directly so filters can target fact partitions
USE MarbleGuestRequestDW;
GO

-- ============================================================================
-- FlatTable 1: Non-Materialized View for STAY_FACT (dbo.FlatTableStay)
-- ============================================================================
CREATE OR ALTER VIEW dbo.FlatTableStay
AS
SELECT
    -- Fact Keys & Measures
    sf.Id_Stay,
    sf.Id_StayProfile,
    sf.Id_CheckinDate,
    sf.Id_CheckoutDate,
    sf.Id_Guest,
    sf.Id_Room,
    sf.Id_Branch,
    sf.SurveyID,
    sf.LengthOfStayDays,
    sf.TotalRequestsCount,
    sf.TotalComplaintsCount,
    sf.OverallRating,
    sf.StaffRating,
    sf.ResponseRating,
    sf.StayCount,

    -- Derived Stay Request Volume Category
    CASE
        WHEN sf.TotalRequestsCount = 0 THEN 'No Requests'
        WHEN sf.TotalRequestsCount BETWEEN 1 AND 3 THEN '1-3 Requests'
        ELSE 'More than 3 Requests'
    END AS StayRequestVolumeCategory,

    -- Stay Profile
    sp.StayID,
    sp.MealOffer,

    -- Room
    r.RoomID,
    r.RoomNumber,
    r.ApartmentType,

    -- Hotel Branch + Derived Branch Opening Category
    hb.BranchID,
    hb.BranchName,
    hb.City,
    hb.Address,
    hb.PostalCode,
    hb.YearOpened,
    CASE
        WHEN (YEAR(GETDATE()) - hb.YearOpened) > 15 THEN 'Legacy (+15 years)'
        WHEN (YEAR(GETDATE()) - hb.YearOpened) BETWEEN 5 AND 15 THEN 'Modern (5-15 years)'
        ELSE 'New (up to 5 years)'
    END AS BranchOpeningCategory,

    -- Guest
    g.GuestID,
    g.FirstName,
    g.LastName,
    g.Email,
    g.PhoneNumber,
    g.DateOfBirth,
    g.AgeCategoryGuest,

    -- Role-Playing Check-In Date
    d_in.Date        AS CheckinDate,
    d_in.Year        AS CheckinYear,
    d_in.Month       AS CheckinMonth,
    d_in.MonthNo     AS CheckinMonthNo,
    d_in.DayOfWeek   AS CheckinDayOfWeek,
    d_in.DayOfWeekNo AS CheckinDayOfWeekNo,
    d_in.WorkingDay  AS WorkingCheckinDay,
    d_in.Vacation    AS VacationCheckinDay,
    d_in.Holiday     AS HolidayCheckinDay,

    -- Role-Playing Check-Out Date
    d_out.Date        AS CheckoutDate,
    d_out.Year        AS CheckoutYear,
    d_out.Month       AS CheckoutMonth,
    d_out.MonthNo     AS CheckoutMonthNo,
    d_out.DayOfWeek   AS CheckoutDayOfWeek,
    d_out.DayOfWeekNo AS CheckoutDayOfWeekNo,
    d_out.WorkingDay  AS WorkingCheckoutDay,
    d_out.Vacation    AS VacationCheckoutDay,
    d_out.Holiday     AS HolidayCheckoutDay
FROM dbo.STAY_FACT sf
JOIN dbo.STAY_PROFILE sp  ON sf.Id_StayProfile  = sp.Id_StayProfile
JOIN dbo.ROOM r           ON sf.Id_Room         = r.Id_Room
JOIN dbo.HOTEL_BRANCH hb  ON sf.Id_Branch       = hb.Id_Branch
JOIN dbo.GUEST g          ON sf.Id_Guest        = g.Id_Guest
JOIN dbo.DATE d_in        ON sf.Id_CheckinDate  = d_in.Id_Date
JOIN dbo.DATE d_out       ON sf.Id_CheckoutDate = d_out.Id_Date;
GO

-- ============================================================================
-- FlatTable 2: Non-Materialized View for GUEST_REQUEST (dbo.FlatTableRequest)
-- Flattens 3-level recursive management hierarchy from BRIDGE_EMPLOYEE_HIERARCHY
-- ============================================================================
CREATE OR ALTER VIEW dbo.FlatTableRequest
AS
SELECT
    -- Fact Keys & Measures
    gr.Id_Request,
    gr.Id_StayProfile,
    gr.Id_RequestDate,
    gr.Id_ResolutionDate,
    gr.Id_Time,
    gr.Id_Room,
    gr.Id_Employee,
    gr.Id_Branch,
    gr.Id_Junk,
    gr.RequestID,
    gr.ResponseTimeMinutes,
    gr.ManagerInterventionCount,
    gr.RequestCount,

    -- Junk (Category)
    j.Category,

    -- Stay Profile
    sp.StayID,
    sp.MealOffer,

    -- Employee
    e.EmployeeID,
    e.FirstName,
    e.LastName,
    e.NameAndSurname,
    e.Role,
    e.Education,
    e.DateOfAcceptance,
    e.WorkExperience,
    e.DateOfBirth,
    e.AgeCategory,

    -- 3-Level Flattened Management Hierarchy resolved via recursive BRIDGE_EMPLOYEE_HIERARCHY
    COALESCE(hm.NameAndSurname, e.NameAndSurname) AS HotelManager,
    COALESCE(dm.NameAndSurname, hm.NameAndSurname, e.NameAndSurname) AS DepartmentManager,

    -- Room
    r.RoomID,
    r.RoomNumber,
    r.ApartmentType,

    -- Hotel Branch + Derived Opening Category
    hb.BranchID,
    hb.BranchName,
    hb.City,
    hb.Address,
    hb.PostalCode,
    hb.YearOpened,
    CASE
        WHEN (YEAR(GETDATE()) - hb.YearOpened) > 15 THEN 'Legacy (+15 years)'
        WHEN (YEAR(GETDATE()) - hb.YearOpened) BETWEEN 5 AND 15 THEN 'Modern (5-15 years)'
        ELSE 'New (up to 5 years)'
    END AS BranchOpeningCategory,

    -- Time
    t.Hour,
    t.TimeOfDay,

    -- Role-Playing Request Date
    d_req.Date        AS RequestDate,
    d_req.Year        AS RequestYear,
    d_req.Month       AS RequestMonth,
    d_req.MonthNo     AS RequestMonthNo,
    d_req.DayOfWeek   AS RequestDayOfWeek,
    d_req.DayOfWeekNo AS RequestDayOfWeekNo,
    d_req.WorkingDay  AS WorkingRequestDay,
    d_req.Vacation    AS VacationRequestDay,
    d_req.Holiday     AS HolidayRequestDay,

    -- Role-Playing Resolution Date
    d_res.Date        AS ResolutionDate,
    d_res.Year        AS ResolutionYear,
    d_res.Month       AS ResolutionMonth,
    d_res.MonthNo     AS ResolutionMonthNo,
    d_res.DayOfWeek   AS ResolutionDayOfWeek,
    d_res.DayOfWeekNo AS ResolutionDayOfWeekNo,
    d_res.WorkingDay  AS WorkingResolutionDay,
    d_res.Vacation    AS VacationResolutionDay,
    d_res.Holiday     AS HolidayResolutionDay
FROM dbo.GUEST_REQUEST gr
JOIN dbo.JUNK j           ON gr.Id_Junk           = j.Id_Junk
JOIN dbo.STAY_PROFILE sp  ON gr.Id_StayProfile    = sp.Id_StayProfile
JOIN dbo.EMPLOYEE e       ON gr.Id_Employee       = e.Id_Employee
JOIN dbo.ROOM r           ON gr.Id_Room           = r.Id_Room
JOIN dbo.HOTEL_BRANCH hb  ON gr.Id_Branch         = hb.Id_Branch
JOIN dbo.TIME t           ON gr.Id_Time           = t.Id_Time
JOIN dbo.DATE d_req       ON gr.Id_RequestDate    = d_req.Id_Date
JOIN dbo.DATE d_res       ON gr.Id_ResolutionDate = d_res.Id_Date
-- Top-level Hotel Manager (IsTopFlag = 1 in recursive closure)
OUTER APPLY (
    SELECT TOP 1 mgr.NameAndSurname
    FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY b
    JOIN dbo.EMPLOYEE mgr ON b.Id_Manager = mgr.Id_Employee
    WHERE b.Id_Employee = gr.Id_Employee AND b.IsTopFlag = 1
    ORDER BY b.DepthDistance DESC
) hm
-- Direct Department Manager (DepthDistance = 1 in recursive closure)
OUTER APPLY (
    SELECT TOP 1 mgr.NameAndSurname
    FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY b
    JOIN dbo.EMPLOYEE mgr ON b.Id_Manager = mgr.Id_Employee
    WHERE b.Id_Employee = gr.Id_Employee AND b.DepthDistance = 1
) dm;
GO
