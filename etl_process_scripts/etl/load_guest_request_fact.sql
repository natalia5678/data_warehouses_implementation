-- ETL load: fact GUEST_REQUEST. One row per guest request that is not yet in the warehouse.
-- Source: MarbleGuestRequest.dbo.REQUEST / STAY / ROOM, read through the linked server MARBLESRC (OPENQUERY: the source server does
-- the joins): the requests LOGGED in FromDate..ToDate (RequestTime) whose RequestID is not in GUEST_REQUEST yet.
--
-- Columns (relational design §3):
--   Id_StayProfile                      STAY_PROFILE by the request's StayID
--   Id_RequestDate / Id_ResolutionDate  DATE by the date part of RequestTime / ResolutionTime
--   Id_Time                             TIME by the hour of RequestTime
--   Id_Room / Id_Branch                 ROOM of the stay; HOTEL_BRANCH by the room's FK_BranchID
--   Id_Employee                         the EMPLOYEE version (SCD2) valid on the request date: ValidFrom <= date <= ValidTo, so the
--                                       request gets the role and work experience of that day (point-in-time lookup).
--                                       Data issue of the generated source: many requests are dated before the employee's
--                                       DateOfAcceptance, i.e. before the first version - then the NEAREST version (the earliest one)
--                                       is used, the same rule as the sample project; the number of such requests is reported.
--   Id_Junk                             JUNK by Category
--   RequestID                           degenerate dimension
--   ResponseTimeMinutes                 DATEDIFF(MINUTE, RequestTime, ResolutionTime)
--   ManagerInterventionCount            1 when ManagerIntervention is set, else 0;  RequestCount = 1
-- Works for both warehouse layouts: when GUEST_REQUEST has the partitioning column RequestDate it is filled too (detected
-- automatically). Every surrogate key must be found; otherwise the whole load is rolled back. One INSERT ... SELECT with TABLOCK,
-- ordered by the request time (ordered row groups of the columnstore index).
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF NOT EXISTS (SELECT 1 FROM sys.servers WHERE name = N'MARBLESRC')
    THROW 50020, 'The linked server MARBLESRC does not exist - run the step link_source (create_link_to_data_source.sql) first.', 1;

DECLARE @HasRequestDate BIT = CASE WHEN COL_LENGTH('dbo.GUEST_REQUEST', 'RequestDate') IS NULL THEN 0 ELSE 1 END;
DECLARE @n INT, @expected INT, @nearest INT, @sql NVARCHAR(MAX);

-- ---------------------------------------------------------------- the new requests of the period
DROP TABLE IF EXISTS #NewRequest;
SELECT CAST(r.RequestID AS VARCHAR(15)) COLLATE DATABASE_DEFAULT AS RequestID,
       CAST(r.FK_StayID AS VARCHAR(15)) COLLATE DATABASE_DEFAULT AS StayID,
       CAST(r.FK_EmployeeID AS VARCHAR(11)) COLLATE DATABASE_DEFAULT AS EmployeeID,
       CAST(r.Category AS VARCHAR(50)) COLLATE DATABASE_DEFAULT AS Category,
       r.RequestTime, r.ResolutionTime, r.ManagerIntervention,
       CAST(r.FK_RoomID AS VARCHAR(10)) COLLATE DATABASE_DEFAULT AS RoomID,
       r.FK_BranchID AS BranchID,
       CAST(NULL AS INT) AS Id_Employee, CAST(0 AS BIT) AS Nearest
INTO #NewRequest
-- the filter runs on the source server (sqlcmd substitutes the dates into the query text before it is sent)
FROM OPENQUERY(MARBLESRC, '
    SELECT r.RequestID, r.FK_StayID, r.FK_EmployeeID, r.Category, r.RequestTime, r.ResolutionTime, r.ManagerIntervention,
           s.FK_RoomID, m.FK_BranchID
    FROM MarbleGuestRequest.dbo.REQUEST AS r
    JOIN MarbleGuestRequest.dbo.STAY AS s ON s.StayID = r.FK_StayID
    JOIN MarbleGuestRequest.dbo.ROOM AS m ON m.RoomID = s.FK_RoomID
    WHERE CAST(r.RequestTime AS DATE) BETWEEN ''$(FromDate)'' AND ''$(ToDate)''') AS r
WHERE NOT EXISTS (SELECT 1 FROM dbo.GUEST_REQUEST AS f WHERE f.RequestID = r.RequestID COLLATE DATABASE_DEFAULT);

SET @expected = (SELECT COUNT(*) FROM #NewRequest);

-- ---------------------------------------------------------------- the employee version of every request (SCD2, point in time)
-- the version valid on the request date; outside every version the nearest one (the distance in days, then the earlier version)
UPDATE q SET q.Id_Employee = e.Id_Employee, q.Nearest = e.Outside
FROM #NewRequest AS q
CROSS APPLY (SELECT TOP (1) d.Id_Employee,
                    CASE WHEN CAST(q.RequestTime AS DATE) BETWEEN d.ValidFrom AND d.ValidTo THEN 0 ELSE 1 END AS Outside
             FROM dbo.EMPLOYEE AS d
             WHERE d.EmployeeID = q.EmployeeID
             ORDER BY CASE WHEN CAST(q.RequestTime AS DATE) < d.ValidFrom THEN DATEDIFF(DAY, CAST(q.RequestTime AS DATE), d.ValidFrom)
                           WHEN CAST(q.RequestTime AS DATE) > d.ValidTo   THEN DATEDIFF(DAY, d.ValidTo, CAST(q.RequestTime AS DATE))
                           ELSE 0 END,
                      d.ValidFrom) AS e;
SET @nearest = (SELECT COUNT(*) FROM #NewRequest WHERE Nearest = 1);

BEGIN TRY
    BEGIN TRANSACTION;

    SET @sql = N'
        INSERT dbo.GUEST_REQUEST WITH (TABLOCK) (Id_StayProfile, Id_RequestDate, ' +
               CASE WHEN @HasRequestDate = 1 THEN N'RequestDate, ' ELSE N'' END + N'
               Id_ResolutionDate, Id_Time, Id_Room, Id_Employee, Id_Branch, Id_Junk, RequestID, ResponseTimeMinutes,
               ManagerInterventionCount, RequestCount)
        SELECT sp.Id_StayProfile, drq.Id_Date, ' +
               CASE WHEN @HasRequestDate = 1 THEN N'CAST(q.RequestTime AS DATE), ' ELSE N'' END + N'
               drs.Id_Date, t.Id_Time, r.Id_Room, q.Id_Employee, b.Id_Branch, j.Id_Junk, q.RequestID,
               DATEDIFF(MINUTE, q.RequestTime, q.ResolutionTime),
               CASE WHEN q.ManagerIntervention = 1 THEN 1 ELSE 0 END, 1
        FROM #NewRequest AS q
        JOIN dbo.STAY_PROFILE AS sp ON sp.StayID = q.StayID
        JOIN dbo.[DATE] AS drq ON drq.[Date] = CAST(q.RequestTime AS DATE)
        JOIN dbo.[DATE] AS drs ON drs.[Date] = CAST(q.ResolutionTime AS DATE)
        JOIN dbo.[TIME] AS t ON t.[Hour] = DATEPART(HOUR, q.RequestTime)
        JOIN dbo.ROOM AS r ON r.RoomID = q.RoomID
        JOIN dbo.HOTEL_BRANCH AS b ON b.BranchID = q.BranchID
        JOIN dbo.JUNK AS j ON j.Category = q.Category
        WHERE q.Id_Employee IS NOT NULL
        ORDER BY q.RequestTime, q.RequestID';
    EXEC sys.sp_executesql @sql;
    SET @n = @@ROWCOUNT;
    IF @n <> @expected
        THROW 50071, 'Some requests could not be resolved to dimension keys (STAY_PROFILE, DATE, TIME, ROOM, HOTEL_BRANCH, JUNK or EMPLOYEE lookups failed).', 1;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

SELECT 'FACT GUEST_REQUEST: rows inserted' AS Step, @n AS RowsAffected
UNION ALL SELECT 'FACT GUEST_REQUEST: requests dated outside every version of their employee (nearest version used)', @nearest
UNION ALL SELECT 'FACT GUEST_REQUEST: rows in total', COUNT(*) FROM dbo.GUEST_REQUEST;
GO
