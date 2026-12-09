-- ETL load: dimension HOTEL_BRANCH (relational design §3). One row per branch; only the missing branches are inserted.
--   BranchID, BranchName                   <- MarbleGuestRequest.dbo.BRANCH (BranchID, Name), read through the linked server MARBLESRC
--   City, Address, PostalCode, YearOpened  <- N.hotel_branches.csv (Sheet 1 of hotel_data.csv), joined on BranchID
--                                             (dbo.temp_CsvBranch, loaded by the extract step)
-- Every branch of the source is loaded (branches are not tied to the --from/--to period). The design keeps no history of a branch:
-- a branch already in the warehouse is not changed; source rows that differ from it are only reported.
-- A branch that exists in only one of the two sources, or whose name differs between them, stops the ETL: the two systems are
-- integrated through BranchID (requirements specification) and must agree.
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF NOT EXISTS (SELECT 1 FROM sys.servers WHERE name = N'MARBLESRC')
    THROW 50020, 'The linked server MARBLESRC does not exist - run the step link_source (create_link_to_data_source.sql) first.', 1;
IF OBJECT_ID(N'dbo.temp_CsvBranch', N'U') IS NULL
    THROW 50021, 'dbo.temp_CsvBranch does not exist - run the step extract first.', 1;

DROP TABLE IF EXISTS #Branch;
SELECT b.BranchID, CAST(b.Name AS VARCHAR(30)) COLLATE DATABASE_DEFAULT AS BranchName,
       c.City, c.Address, c.PostalCode, c.YearOpened, c.BranchName AS CsvName
INTO #Branch
FROM MARBLESRC.MarbleGuestRequest.dbo.BRANCH AS b
FULL JOIN dbo.temp_CsvBranch AS c ON c.BranchID = b.BranchID;

IF EXISTS (SELECT 1 FROM #Branch WHERE BranchName IS NULL OR City IS NULL)
    THROW 50040, 'BranchID present only in MarbleGuestRequest.BRANCH or only in hotel_branches.csv.', 1;
IF EXISTS (SELECT 1 FROM #Branch WHERE BranchName <> CsvName COLLATE DATABASE_DEFAULT)
    THROW 50041, 'Branch name in MarbleGuestRequest.BRANCH differs from Branch Name in hotel_branches.csv.', 1;

DECLARE @n INT;

BEGIN TRY
    BEGIN TRANSACTION;

    INSERT dbo.HOTEL_BRANCH (BranchID, BranchName, City, [Address], PostalCode, YearOpened)
    SELECT s.BranchID, s.BranchName, s.City, s.Address, s.PostalCode, s.YearOpened
    FROM #Branch AS s
    WHERE NOT EXISTS (SELECT 1 FROM dbo.HOTEL_BRANCH AS d WHERE d.BranchID = s.BranchID)
    ORDER BY s.BranchID;
    SET @n = @@ROWCOUNT;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

SELECT 'DIM HOTEL_BRANCH: rows inserted' AS Step, @n AS RowsAffected
UNION ALL
SELECT 'DIM HOTEL_BRANCH: source rows differing from the warehouse (not changed)', COUNT(*)
FROM #Branch AS s
JOIN dbo.HOTEL_BRANCH AS d ON d.BranchID = s.BranchID
WHERE d.BranchName <> s.BranchName OR d.City <> s.City OR d.[Address] <> s.Address
   OR d.PostalCode <> s.PostalCode OR d.YearOpened <> s.YearOpened
UNION ALL
SELECT 'DIM HOTEL_BRANCH: rows in total', COUNT(*) FROM dbo.HOTEL_BRANCH;
GO
