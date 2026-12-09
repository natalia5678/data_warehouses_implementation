-- ETL load: dimension GUEST - SCD type 2 with IsCurrent (relational design §3; the design gives GUEST no ValidFrom / ValidTo).
--
-- Source: MarbleGuestRequest.dbo.GUEST (through the linked server MARBLESRC): GuestID, FirstName, LastName, Email, PhoneNumber,
-- DateOfBirth. AgeCategoryGuest is derived from DateOfBirth as of the reference date of the run (@Ref = ToDate, but not later than
-- the newest date in the source - the "today" of the source system):
--   below 15 | between 15 and 18 | from 18 to 30 | from 30 to 40 | from 40 to 50 | from 50 to 60 | more than 60
--
-- Tracked attributes: FirstName, LastName, Email, PhoneNumber, DateOfBirth, AgeCategoryGuest.
--   * GuestID not in the warehouse                      -> new row, IsCurrent = 1
--   * current row differs in any tracked attribute      -> current row IsCurrent = 0, new row IsCurrent = 1 (new surrogate key)
--   * no change                                         -> nothing
-- Only IsCurrent of an existing row is ever updated; history is never deleted. So a guest who moves into a new age band between
-- two runs gets a new version; the facts loaded earlier keep the old key, the facts loaded later get the current one.
-- Every guest of the source is processed (guests are not tied to the --from/--to period).
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF NOT EXISTS (SELECT 1 FROM sys.servers WHERE name = N'MARBLESRC')
    THROW 50020, 'The linked server MARBLESRC does not exist - run the step link_source (create_link_to_data_source.sql) first.', 1;

-- reference date of the run
DECLARE @Ref DATE, @MaxSource DATE;
SELECT @MaxSource = MaxSource
FROM OPENQUERY(MARBLESRC, 'SELECT CAST(MAX(d) AS DATE) AS MaxSource
                           FROM (SELECT MAX(CheckOutDate) AS d FROM MarbleGuestRequest.dbo.STAY
                                 UNION ALL SELECT MAX(ResolutionTime) FROM MarbleGuestRequest.dbo.REQUEST) AS x');
SET @Ref = CASE WHEN CAST('$(ToDate)' AS DATE) < @MaxSource THEN CAST('$(ToDate)' AS DATE) ELSE @MaxSource END;

DROP TABLE IF EXISTS #Guest;
SELECT g.GuestID,
       CAST(g.FirstName AS VARCHAR(30)) COLLATE DATABASE_DEFAULT AS FirstName,
       CAST(g.LastName AS VARCHAR(40)) COLLATE DATABASE_DEFAULT AS LastName,
       CAST(g.Email AS VARCHAR(50)) COLLATE DATABASE_DEFAULT AS Email,
       CAST(g.PhoneNumber AS VARCHAR(15)) COLLATE DATABASE_DEFAULT AS PhoneNumber,
       g.DateOfBirth,
       CAST(CASE WHEN a.Age < 15 THEN 'below 15'
                 WHEN a.Age < 18 THEN 'between 15 and 18'
                 WHEN a.Age < 30 THEN 'from 18 to 30'
                 WHEN a.Age < 40 THEN 'from 30 to 40'
                 WHEN a.Age < 50 THEN 'from 40 to 50'
                 WHEN a.Age < 60 THEN 'from 50 to 60'
                 ELSE 'more than 60' END AS VARCHAR(20)) AS AgeCategoryGuest
INTO #Guest
FROM MARBLESRC.MarbleGuestRequest.dbo.GUEST AS g
CROSS APPLY (SELECT DATEDIFF(YEAR, g.DateOfBirth, @Ref)
                    - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, g.DateOfBirth, @Ref), g.DateOfBirth) > @Ref THEN 1 ELSE 0 END AS Age) AS a;

-- current rows that changed (EXCEPT compares NULLs of Email / PhoneNumber as equal)
DROP TABLE IF EXISTS #Changed;
SELECT d.Id_Guest
INTO #Changed
FROM dbo.GUEST AS d
JOIN #Guest AS s ON s.GuestID = d.GuestID
WHERE d.IsCurrent = 1
  AND EXISTS (SELECT d.FirstName, d.LastName, d.Email, d.PhoneNumber, d.DateOfBirth, d.AgeCategoryGuest
              EXCEPT
              SELECT s.FirstName, s.LastName, s.Email, s.PhoneNumber, s.DateOfBirth, s.AgeCategoryGuest);

DECLARE @Inserted INT, @Versioned INT;

BEGIN TRY
    BEGIN TRANSACTION;

    UPDATE d SET d.IsCurrent = 0
    FROM dbo.GUEST AS d
    JOIN #Changed AS c ON c.Id_Guest = d.Id_Guest;
    SET @Versioned = @@ROWCOUNT;

    -- new guests and new versions of changed guests: every GuestID without a current row
    INSERT dbo.GUEST (GuestID, FirstName, LastName, Email, PhoneNumber, DateOfBirth, AgeCategoryGuest, IsCurrent)
    SELECT s.GuestID, s.FirstName, s.LastName, s.Email, s.PhoneNumber, s.DateOfBirth, s.AgeCategoryGuest, 1
    FROM #Guest AS s
    WHERE NOT EXISTS (SELECT 1 FROM dbo.GUEST AS d WHERE d.GuestID = s.GuestID AND d.IsCurrent = 1)
    ORDER BY s.GuestID;
    SET @Inserted = @@ROWCOUNT;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

SELECT 'DIM GUEST: reference date ' + CONVERT(CHAR(10), @Ref, 23) AS Step, NULL AS RowsAffected
UNION ALL SELECT 'DIM GUEST: new guests inserted', @Inserted - @Versioned
UNION ALL SELECT 'DIM GUEST: new versions of changed guests (old version IsCurrent = 0)', @Versioned
UNION ALL SELECT 'DIM GUEST: rows in total', COUNT(*) FROM dbo.GUEST
UNION ALL SELECT 'DIM GUEST: current rows', COUNT(*) FROM dbo.GUEST WHERE IsCurrent = 1;
GO
