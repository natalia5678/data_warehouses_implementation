-- Removes ALL DATA from the source database MarbleGuestRequest. The database and its tables stay.
-- Rows are deleted in the order of the foreign keys (children first) inside one transaction: if anything fails nothing is deleted.
USE MarbleGuestRequest;
GO

SET NOCOUNT ON; -- stops sending the client info that (x rows were affected) after T-SQL
SET XACT_ABORT ON; -- forces SQL Server to automatically terminate execution and roll back the entire current transaction whenever a Transact-SQL statement raises a run-time error

BEGIN TRANSACTION;
DELETE FROM dbo.REQUEST;
DELETE FROM dbo.SURVEY;
DELETE FROM dbo.STAY;
DELETE FROM dbo.ROOM;
DELETE FROM dbo.BRANCH;
DELETE FROM dbo.EMPLOYEE;
DELETE FROM dbo.GUEST;
COMMIT TRANSACTION;

-- resets the identity counters so that the next row gets 1 again (the generator files refer to BranchID / GuestID 1..n).
-- Only when the table has ever had rows: on a table that never had any, RESEED 0 would make the first row get 0.
IF (SELECT last_value FROM sys.identity_columns WHERE object_id = OBJECT_ID(N'dbo.BRANCH')) IS NOT NULL
    DBCC CHECKIDENT ('dbo.BRANCH', RESEED, 0);
IF (SELECT last_value FROM sys.identity_columns WHERE object_id = OBJECT_ID(N'dbo.GUEST')) IS NOT NULL
    DBCC CHECKIDENT ('dbo.GUEST', RESEED, 0);

SELECT 'REQUEST' AS [Table], COUNT(*) AS [Rows] FROM dbo.REQUEST
UNION ALL SELECT 'SURVEY', COUNT(*) FROM dbo.SURVEY
UNION ALL SELECT 'STAY', COUNT(*) FROM dbo.STAY
UNION ALL SELECT 'ROOM', COUNT(*) FROM dbo.ROOM
UNION ALL SELECT 'BRANCH', COUNT(*) FROM dbo.BRANCH
UNION ALL SELECT 'EMPLOYEE', COUNT(*) FROM dbo.EMPLOYEE
UNION ALL SELECT 'GUEST', COUNT(*) FROM dbo.GUEST;
GO
