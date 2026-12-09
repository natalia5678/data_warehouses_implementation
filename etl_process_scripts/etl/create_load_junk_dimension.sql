-- ETL: dimension JUNK (generated prior to the facts, relational design §3 "JUNK: generated for all request Categories").
-- One row per allowed request category of MarbleGuestRequest.REQUEST.Category (requirements specification, data dictionary).
-- Id_Junk is an IDENTITY; rows are added in the order of the specification (= the Task 4 sample bulk/JUNK.csv).
-- Idempotent: only missing categories are added.
-- A category that appears in the source but is not allowed would stop the load of GUEST_REQUEST (unresolved Id_Junk); it is
-- reported here already.
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;

DECLARE @JunkRows INT;
INSERT dbo.JUNK (Category)
SELECT c.Category
FROM (VALUES (1, 'extra pillows'), (2, 'amenities restock'), (3, 'additional toilet paper'), (4, 'ordering room service'),
             (5, 'towel exchange'), (6, 'wake-up call'), (7, 'transportation request'), (8, 'equipment issue'),
             (9, 'ordering a meal to a specific room'), (10, 'loud neighbor complaint'), (11, 'bad service complaint'),
             (12, 'other complaint')) AS c (Ord, Category)
WHERE NOT EXISTS (SELECT 1 FROM dbo.JUNK AS j WHERE j.Category = c.Category)
ORDER BY c.Ord;
SET @JunkRows = @@ROWCOUNT;

SELECT @JunkRows AS JunkRowsAdded, (SELECT COUNT(*) FROM dbo.JUNK) AS JunkRowsTotal;

IF EXISTS (SELECT 1 FROM sys.servers WHERE name = N'MARBLESRC')
    SELECT r.Category COLLATE DATABASE_DEFAULT AS CategoryInSourceNotInJunk
    FROM OPENQUERY(MARBLESRC, 'SELECT DISTINCT Category FROM MarbleGuestRequest.dbo.REQUEST') AS r
    WHERE NOT EXISTS (SELECT 1 FROM dbo.JUNK AS j WHERE j.Category = r.Category COLLATE DATABASE_DEFAULT);
GO
