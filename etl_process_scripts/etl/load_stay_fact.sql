-- ETL load: fact STAY_FACT. One row per completed stay (with its survey) that is not yet in the warehouse.
-- Source: MarbleGuestRequest.dbo.STAY / SURVEY / ROOM / REQUEST, read through the linked server MARBLESRC; OPENQUERY makes the source
-- server do the joins and count the requests of every stay in one query. A stay is taken in the period of its CHECK-OUT
-- (CheckOutDate in FromDate..ToDate): it is complete then - the guest has filled in the survey and every request of the stay is
-- already logged - so the counts are final and a loaded row never has to be updated. New stays: SurveyID not in STAY_FACT yet.
--
-- Columns (relational design §3):
--   Id_StayProfile         STAY_PROFILE by StayID
--   Id_CheckinDate / Id_CheckoutDate   DATE by the date part of CheckinDate / CheckOutDate
--   Id_Guest               the CURRENT version of the guest (GUEST is SCD2 with IsCurrent only)
--   Id_Room / Id_Branch    ROOM by RoomID; HOTEL_BRANCH by the room's FK_BranchID
--   SurveyID               degenerate dimension
--   LengthOfStayDays       DATEDIFF(DAY, CheckinDate, CheckOutDate)
--   TotalRequestsCount     number of requests of the stay
--   TotalComplaintsCount   requests of the categories equipment issue, loud neighbor complaint, bad service complaint,
--                          other complaint (the same set as the Task 4 load)
--   OverallRating, StaffRating, ResponseRating   from SURVEY;  StayCount = 1
-- Works for both warehouse layouts: when STAY_FACT has the partitioning column CheckoutDate it is filled too (detected automatically).
-- Every surrogate key must be found; otherwise the whole load is rolled back. One INSERT ... SELECT with TABLOCK, ordered by the
-- check-out date (ordered row groups of the columnstore index).
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF NOT EXISTS (SELECT 1 FROM sys.servers WHERE name = N'MARBLESRC')
    THROW 50020, 'The linked server MARBLESRC does not exist - run the step link_source (create_link_to_data_source.sql) first.', 1;

DECLARE @HasCheckoutDate BIT = CASE WHEN COL_LENGTH('dbo.STAY_FACT', 'CheckoutDate') IS NULL THEN 0 ELSE 1 END;
DECLARE @n INT, @expected INT, @sql NVARCHAR(MAX);

-- ---------------------------------------------------------------- the new stays of the period
DROP TABLE IF EXISTS #NewStay;
SELECT CAST(s.StayID AS VARCHAR(15)) COLLATE DATABASE_DEFAULT AS StayID,
       s.FK_GuestID AS GuestID,
       CAST(s.FK_RoomID AS VARCHAR(10)) COLLATE DATABASE_DEFAULT AS RoomID,
       s.FK_BranchID AS BranchID,
       s.CheckinDate, s.CheckOutDate,
       CAST(s.SurveyID AS VARCHAR(15)) COLLATE DATABASE_DEFAULT AS SurveyID,
       s.OverallRating, s.StaffRating, s.ResponseRating,
       s.TotalRequestsCount, s.TotalComplaintsCount
INTO #NewStay
-- the filter runs on the source server (sqlcmd substitutes the dates into the query text before it is sent)
FROM OPENQUERY(MARBLESRC, '
    SELECT s.StayID, s.FK_GuestID, s.FK_RoomID, r.FK_BranchID, s.CheckinDate, s.CheckOutDate,
           v.SurveyID, v.OverallRating, v.StaffRating, v.ResponseRating,
           ISNULL(q.TotalRequestsCount, 0) AS TotalRequestsCount, ISNULL(q.TotalComplaintsCount, 0) AS TotalComplaintsCount
    FROM MarbleGuestRequest.dbo.STAY AS s
    JOIN MarbleGuestRequest.dbo.SURVEY AS v ON v.FK_StayID = s.StayID
    JOIN MarbleGuestRequest.dbo.ROOM AS r ON r.RoomID = s.FK_RoomID
    LEFT JOIN (SELECT FK_StayID, COUNT(*) AS TotalRequestsCount,
                      SUM(CASE WHEN Category IN (''equipment issue'', ''loud neighbor complaint'', ''bad service complaint'', ''other complaint'')
                               THEN 1 ELSE 0 END) AS TotalComplaintsCount
               FROM MarbleGuestRequest.dbo.REQUEST GROUP BY FK_StayID) AS q ON q.FK_StayID = s.StayID
    WHERE CAST(s.CheckOutDate AS DATE) BETWEEN ''$(FromDate)'' AND ''$(ToDate)''') AS s
WHERE NOT EXISTS (SELECT 1 FROM dbo.STAY_FACT AS f WHERE f.SurveyID = s.SurveyID COLLATE DATABASE_DEFAULT);

SET @expected = (SELECT COUNT(*) FROM #NewStay);

BEGIN TRY
    BEGIN TRANSACTION;

    SET @sql = N'
        INSERT dbo.STAY_FACT WITH (TABLOCK) (Id_StayProfile, Id_CheckinDate, Id_CheckoutDate, ' +
               CASE WHEN @HasCheckoutDate = 1 THEN N'CheckoutDate, ' ELSE N'' END + N'
               Id_Guest, Id_Room, Id_Branch, SurveyID, LengthOfStayDays, TotalRequestsCount, TotalComplaintsCount,
               OverallRating, StaffRating, ResponseRating, StayCount)
        SELECT sp.Id_StayProfile, dci.Id_Date, dco.Id_Date, ' +
               CASE WHEN @HasCheckoutDate = 1 THEN N'CAST(s.CheckOutDate AS DATE), ' ELSE N'' END + N'
               g.Id_Guest, r.Id_Room, b.Id_Branch, s.SurveyID,
               DATEDIFF(DAY, s.CheckinDate, s.CheckOutDate), s.TotalRequestsCount, s.TotalComplaintsCount,
               s.OverallRating, s.StaffRating, s.ResponseRating, 1
        FROM #NewStay AS s
        JOIN dbo.STAY_PROFILE AS sp ON sp.StayID = s.StayID
        JOIN dbo.[DATE] AS dci ON dci.[Date] = CAST(s.CheckinDate AS DATE)
        JOIN dbo.[DATE] AS dco ON dco.[Date] = CAST(s.CheckOutDate AS DATE)
        JOIN dbo.GUEST AS g ON g.GuestID = s.GuestID AND g.IsCurrent = 1
        JOIN dbo.ROOM AS r ON r.RoomID = s.RoomID
        JOIN dbo.HOTEL_BRANCH AS b ON b.BranchID = s.BranchID
        ORDER BY s.CheckOutDate, s.StayID';
    EXEC sys.sp_executesql @sql;
    SET @n = @@ROWCOUNT;
    IF @n <> @expected
        THROW 50070, 'Some stays could not be resolved to dimension keys (STAY_PROFILE, DATE, GUEST, ROOM or HOTEL_BRANCH lookups failed).', 1;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

SELECT 'FACT STAY_FACT: rows inserted' AS Step, @n AS RowsAffected
UNION ALL SELECT 'FACT STAY_FACT: rows in total', COUNT(*) FROM dbo.STAY_FACT;
GO
