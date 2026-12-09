-- ETL load: dimension STAY_PROFILE (relational design §3). One row per stay; only the missing stays are inserted.
--   StayID, MealOffer <- MarbleGuestRequest.dbo.STAY, read through the linked server MARBLESRC.
-- Only the stays of the period are taken: checked in OR checked out in FromDate..ToDate, plus the stays of the requests logged in
-- the period. So both facts always find their profile: STAY_FACT takes the stays checked out in the period, GUEST_REQUEST the
-- requests logged in it (a request in January can belong to a stay checked in in December).
-- A stay is a closed transaction; a profile already in the warehouse is not changed (differing source rows are only reported).
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF NOT EXISTS (SELECT 1 FROM sys.servers WHERE name = N'MARBLESRC')
    THROW 50020, 'The linked server MARBLESRC does not exist - run the step link_source (create_link_to_data_source.sql) first.', 1;

DROP TABLE IF EXISTS #Stay;
SELECT CAST(s.StayID AS VARCHAR(15)) COLLATE DATABASE_DEFAULT AS StayID,
       CAST(s.MealOffer AS VARCHAR(20)) COLLATE DATABASE_DEFAULT AS MealOffer
INTO #Stay
-- the filter runs on the source server (OPENQUERY; sqlcmd substitutes the dates into the query text before it is sent)
FROM OPENQUERY(MARBLESRC, '
    SELECT s.StayID, s.MealOffer
    FROM MarbleGuestRequest.dbo.STAY AS s
    WHERE CAST(s.CheckinDate AS DATE) BETWEEN ''$(FromDate)'' AND ''$(ToDate)''
       OR CAST(s.CheckOutDate AS DATE) BETWEEN ''$(FromDate)'' AND ''$(ToDate)''
       OR EXISTS (SELECT 1 FROM MarbleGuestRequest.dbo.REQUEST AS r
                  WHERE r.FK_StayID = s.StayID AND CAST(r.RequestTime AS DATE) BETWEEN ''$(FromDate)'' AND ''$(ToDate)'')') AS s;

DECLARE @n INT;

BEGIN TRY
    BEGIN TRANSACTION;

    INSERT dbo.STAY_PROFILE (StayID, MealOffer)
    SELECT s.StayID, s.MealOffer
    FROM #Stay AS s
    WHERE NOT EXISTS (SELECT 1 FROM dbo.STAY_PROFILE AS d WHERE d.StayID = s.StayID)
    ORDER BY s.StayID;
    SET @n = @@ROWCOUNT;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

SELECT 'DIM STAY_PROFILE: stays of the period' AS Step, COUNT(*) AS RowsAffected FROM #Stay
UNION ALL
SELECT 'DIM STAY_PROFILE: rows inserted', @n
UNION ALL
SELECT 'DIM STAY_PROFILE: source rows differing from the warehouse (not changed)', COUNT(*)
FROM #Stay AS s
JOIN dbo.STAY_PROFILE AS d ON d.StayID = s.StayID
WHERE d.MealOffer <> s.MealOffer
UNION ALL
SELECT 'DIM STAY_PROFILE: rows in total', COUNT(*) FROM dbo.STAY_PROFILE;
GO
