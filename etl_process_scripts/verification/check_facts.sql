-- Verification: every fact row of the period (FromDate / ToDate, as in check_row_counts.sql) against the source, read through the
-- linked server MARBLESRC: each surrogate key is translated back to its business key and each measure is recomputed.
--   STAY_FACT:     StayID (STAY_PROFILE), check-in / check-out dates, GuestID, RoomID, BranchID (the room's branch),
--                  LengthOfStayDays, TotalRequestsCount, TotalComplaintsCount (4 complaint categories), the three ratings, StayCount = 1
--   GUEST_REQUEST: StayID, request / resolution dates, hour, RoomID, BranchID, Category, EmployeeID, ResponseTimeMinutes,
--                  ManagerInterventionCount, RequestCount = 1
--   employee version: the version valid on the request date whenever one exists; otherwise (the request is dated before the
--                  employee's first version - a known issue of the generated data) the earliest version; the count is listed
--   partitioned layout: the partitioning columns CheckoutDate / RequestDate equal the date of Id_CheckoutDate / Id_RequestDate
-- Output: PASS / FAIL / INFO lines.
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
IF NOT EXISTS (SELECT 1 FROM sys.servers WHERE name = N'MARBLESRC')
    THROW 50020, 'The linked server MARBLESRC does not exist - run the ETL step link_source first.', 1;

DECLARE @From DATE = '$(FromDate)', @To DATE = '$(ToDate)';
DECLARE @R TABLE (Ord INT IDENTITY(1,1), [Check] NVARCHAR(300) NOT NULL, Expected NVARCHAR(100) NULL, Actual NVARCHAR(300) NULL);

DROP TABLE IF EXISTS #S, #Q;
SELECT CAST(StayID AS VARCHAR(15)) COLLATE DATABASE_DEFAULT AS StayID, GuestID, CAST(RoomID AS VARCHAR(10)) COLLATE DATABASE_DEFAULT AS RoomID,
       BranchID, CheckinDate, CheckoutDate, LengthOfStayDays, CAST(SurveyID AS VARCHAR(15)) COLLATE DATABASE_DEFAULT AS SurveyID,
       OverallRating, StaffRating, ResponseRating, Requests, Complaints
INTO #S FROM OPENQUERY(MARBLESRC, '
    SELECT s.StayID, s.FK_GuestID AS GuestID, s.FK_RoomID AS RoomID, r.FK_BranchID AS BranchID, CAST(s.CheckinDate AS DATE) AS CheckinDate,
           CAST(s.CheckOutDate AS DATE) AS CheckoutDate, DATEDIFF(DAY, s.CheckinDate, s.CheckOutDate) AS LengthOfStayDays,
           v.SurveyID, v.OverallRating, v.StaffRating, v.ResponseRating,
           (SELECT COUNT(*) FROM MarbleGuestRequest.dbo.REQUEST AS q WHERE q.FK_StayID = s.StayID) AS Requests,
           (SELECT COUNT(*) FROM MarbleGuestRequest.dbo.REQUEST AS q WHERE q.FK_StayID = s.StayID
               AND q.Category IN (''equipment issue'', ''loud neighbor complaint'', ''bad service complaint'', ''other complaint'')) AS Complaints
    FROM MarbleGuestRequest.dbo.STAY AS s
    JOIN MarbleGuestRequest.dbo.SURVEY AS v ON v.FK_StayID = s.StayID
    JOIN MarbleGuestRequest.dbo.ROOM AS r ON r.RoomID = s.FK_RoomID
    WHERE CAST(s.CheckOutDate AS DATE) BETWEEN ''$(FromDate)'' AND ''$(ToDate)''') AS s;
SELECT CAST(RequestID AS VARCHAR(15)) COLLATE DATABASE_DEFAULT AS RequestID, CAST(StayID AS VARCHAR(15)) COLLATE DATABASE_DEFAULT AS StayID,
       CAST(EmployeeID AS VARCHAR(11)) COLLATE DATABASE_DEFAULT AS EmployeeID, CAST(Category AS VARCHAR(50)) COLLATE DATABASE_DEFAULT AS Category,
       RequestTime, ResolutionTime, ManagerIntervention, CAST(RoomID AS VARCHAR(10)) COLLATE DATABASE_DEFAULT AS RoomID, BranchID
INTO #Q FROM OPENQUERY(MARBLESRC, '
    SELECT q.RequestID, q.FK_StayID AS StayID, q.FK_EmployeeID AS EmployeeID, q.Category, q.RequestTime, q.ResolutionTime, q.ManagerIntervention,
           s.FK_RoomID AS RoomID, r.FK_BranchID AS BranchID
    FROM MarbleGuestRequest.dbo.REQUEST AS q
    JOIN MarbleGuestRequest.dbo.STAY AS s ON s.StayID = q.FK_StayID
    JOIN MarbleGuestRequest.dbo.ROOM AS r ON r.RoomID = s.FK_RoomID
    WHERE CAST(q.RequestTime AS DATE) BETWEEN ''$(FromDate)'' AND ''$(ToDate)''') AS q;

-- ---------------------------------------------------------------- STAY_FACT
INSERT @R ([Check], Expected, Actual)
SELECT N'STAY_FACT rows of the period differing from the source in any key or measure', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.STAY_FACT AS f
JOIN #S AS s ON s.SurveyID = f.SurveyID
JOIN dbo.STAY_PROFILE AS sp ON sp.Id_StayProfile = f.Id_StayProfile
JOIN dbo.[DATE] AS dci ON dci.Id_Date = f.Id_CheckinDate
JOIN dbo.[DATE] AS dco ON dco.Id_Date = f.Id_CheckoutDate
JOIN dbo.GUEST AS g ON g.Id_Guest = f.Id_Guest
JOIN dbo.ROOM AS r ON r.Id_Room = f.Id_Room
JOIN dbo.HOTEL_BRANCH AS b ON b.Id_Branch = f.Id_Branch
WHERE sp.StayID <> s.StayID OR dci.[Date] <> s.CheckinDate OR dco.[Date] <> s.CheckoutDate OR g.GuestID <> s.GuestID OR r.RoomID <> s.RoomID
   OR b.BranchID <> s.BranchID OR f.LengthOfStayDays <> s.LengthOfStayDays OR f.TotalRequestsCount <> s.Requests
   OR f.TotalComplaintsCount <> s.Complaints OR f.OverallRating <> s.OverallRating OR f.StaffRating <> s.StaffRating
   OR f.ResponseRating <> s.ResponseRating OR f.StayCount <> 1
UNION ALL SELECT N'STAY_FACT: source stays of the period missing in the fact', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM #S AS s WHERE NOT EXISTS (SELECT 1 FROM dbo.STAY_FACT AS f WHERE f.SurveyID = s.SurveyID)
UNION ALL SELECT N'STAY_FACT: rows of the period not in the source', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.STAY_FACT AS f JOIN dbo.[DATE] AS d ON d.Id_Date = f.Id_CheckoutDate
WHERE d.[Date] BETWEEN @From AND @To AND NOT EXISTS (SELECT 1 FROM #S AS s WHERE s.SurveyID = f.SurveyID)
UNION ALL SELECT N'STAY_FACT: rows pointing to a guest version closed by a later run (SCD2 history, facts are not updated)', NULL, CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.STAY_FACT AS f JOIN dbo.GUEST AS g ON g.Id_Guest = f.Id_Guest WHERE g.IsCurrent = 0;

-- ---------------------------------------------------------------- GUEST_REQUEST
INSERT @R ([Check], Expected, Actual)
SELECT N'GUEST_REQUEST rows of the period differing from the source in any key or measure', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.GUEST_REQUEST AS f
JOIN #Q AS q ON q.RequestID = f.RequestID
JOIN dbo.STAY_PROFILE AS sp ON sp.Id_StayProfile = f.Id_StayProfile
JOIN dbo.[DATE] AS drq ON drq.Id_Date = f.Id_RequestDate
JOIN dbo.[DATE] AS drs ON drs.Id_Date = f.Id_ResolutionDate
JOIN dbo.[TIME] AS t ON t.Id_Time = f.Id_Time
JOIN dbo.ROOM AS r ON r.Id_Room = f.Id_Room
JOIN dbo.HOTEL_BRANCH AS b ON b.Id_Branch = f.Id_Branch
JOIN dbo.JUNK AS j ON j.Id_Junk = f.Id_Junk
JOIN dbo.EMPLOYEE AS e ON e.Id_Employee = f.Id_Employee
WHERE sp.StayID <> q.StayID OR drq.[Date] <> CAST(q.RequestTime AS DATE) OR drs.[Date] <> CAST(q.ResolutionTime AS DATE)
   OR t.[Hour] <> DATEPART(HOUR, q.RequestTime) OR r.RoomID <> q.RoomID OR b.BranchID <> q.BranchID OR j.Category <> q.Category
   OR e.EmployeeID <> q.EmployeeID OR f.ResponseTimeMinutes <> DATEDIFF(MINUTE, q.RequestTime, q.ResolutionTime)
   OR f.ManagerInterventionCount <> CASE WHEN q.ManagerIntervention = 1 THEN 1 ELSE 0 END OR f.RequestCount <> 1
UNION ALL SELECT N'GUEST_REQUEST: source requests of the period missing in the fact', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM #Q AS q WHERE NOT EXISTS (SELECT 1 FROM dbo.GUEST_REQUEST AS f WHERE f.RequestID = q.RequestID)
UNION ALL SELECT N'GUEST_REQUEST: rows of the period not in the source', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.GUEST_REQUEST AS f JOIN dbo.[DATE] AS d ON d.Id_Date = f.Id_RequestDate
WHERE d.[Date] BETWEEN @From AND @To AND NOT EXISTS (SELECT 1 FROM #Q AS q WHERE q.RequestID = f.RequestID)
UNION ALL SELECT N'GUEST_REQUEST: requests with a valid employee version on their date but another version used', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.GUEST_REQUEST AS f JOIN dbo.[DATE] AS d ON d.Id_Date = f.Id_RequestDate JOIN dbo.EMPLOYEE AS e ON e.Id_Employee = f.Id_Employee
WHERE d.[Date] NOT BETWEEN e.ValidFrom AND e.ValidTo
  AND EXISTS (SELECT 1 FROM dbo.EMPLOYEE AS x WHERE x.EmployeeID = e.EmployeeID AND d.[Date] BETWEEN x.ValidFrom AND x.ValidTo)
UNION ALL SELECT N'GUEST_REQUEST: requests outside every version not given the earliest version', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.GUEST_REQUEST AS f JOIN dbo.[DATE] AS d ON d.Id_Date = f.Id_RequestDate JOIN dbo.EMPLOYEE AS e ON e.Id_Employee = f.Id_Employee
WHERE d.[Date] NOT BETWEEN e.ValidFrom AND e.ValidTo AND EXISTS (SELECT 1 FROM dbo.EMPLOYEE AS x WHERE x.EmployeeID = e.EmployeeID AND x.ValidFrom < e.ValidFrom)
UNION ALL SELECT N'GUEST_REQUEST: requests dated before the first version of their employee (nearest version used; data issue)', NULL, CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.GUEST_REQUEST AS f JOIN dbo.[DATE] AS d ON d.Id_Date = f.Id_RequestDate JOIN dbo.EMPLOYEE AS e ON e.Id_Employee = f.Id_Employee
WHERE d.[Date] < e.ValidFrom;

-- ---------------------------------------------------------------- partitioning columns (partitioned layout only)
DECLARE @n INT;
IF COL_LENGTH('dbo.STAY_FACT', 'CheckoutDate') IS NOT NULL
BEGIN
    EXEC sys.sp_executesql N'SELECT @c = COUNT(*) FROM dbo.STAY_FACT AS f JOIN dbo.[DATE] AS d ON d.Id_Date = f.Id_CheckoutDate WHERE f.CheckoutDate <> d.[Date]',
                           N'@c INT OUTPUT', @c = @n OUTPUT;
    INSERT @R ([Check], Expected, Actual) VALUES (N'STAY_FACT.CheckoutDate <> date of Id_CheckoutDate', N'0', CAST(@n AS NVARCHAR(100)));
END
ELSE INSERT @R ([Check], Actual) VALUES (N'STAY_FACT.CheckoutDate', N'not present (warehouse without partitions)');
IF COL_LENGTH('dbo.GUEST_REQUEST', 'RequestDate') IS NOT NULL
BEGIN
    EXEC sys.sp_executesql N'SELECT @c = COUNT(*) FROM dbo.GUEST_REQUEST AS f JOIN dbo.[DATE] AS d ON d.Id_Date = f.Id_RequestDate WHERE f.RequestDate <> d.[Date]',
                           N'@c INT OUTPUT', @c = @n OUTPUT;
    INSERT @R ([Check], Expected, Actual) VALUES (N'GUEST_REQUEST.RequestDate <> date of Id_RequestDate', N'0', CAST(@n AS NVARCHAR(100)));
END
ELSE INSERT @R ([Check], Actual) VALUES (N'GUEST_REQUEST.RequestDate', N'not present (warehouse without partitions)');

SELECT CASE WHEN Expected IS NULL THEN 'INFO' WHEN Expected = Actual THEN 'PASS' ELSE 'FAIL' END + '  ' + [Check] + ': ' + ISNULL(Actual, '')
       + CASE WHEN Expected IS NULL OR Expected = Actual THEN '' ELSE ' (expected ' + Expected + ')' END AS Result
FROM @R ORDER BY Ord;
GO
