-- ETL: dimension TIME (generated prior to the facts, relational design §3 "TIME: generated tuple by tuple based on clock").
-- The 24 hours of a day, inserted in the order 0..23, so on an empty table the IDENTITY(0,1) key equals the hour
-- (the facts still look the row up by [Hour]). Same values as the Task 4 sample bulk/TIME.csv.
-- TimeOfDay (relational design): Morning 6-11, Afternoon 12-16, Evening 17-21, Night 22-5.
-- Idempotent: only the missing hours are added.
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;

DECLARE @TimeRows INT;
INSERT dbo.[TIME] ([Hour], TimeOfDay)
SELECT h.Hr,
       CASE WHEN h.Hr BETWEEN 6  AND 11 THEN 'Morning'
            WHEN h.Hr BETWEEN 12 AND 16 THEN 'Afternoon'
            WHEN h.Hr BETWEEN 17 AND 21 THEN 'Evening'
            ELSE 'Night' END
FROM (SELECT TOP (24) CAST(ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1 AS TINYINT) AS Hr FROM sys.all_objects) AS h
WHERE NOT EXISTS (SELECT 1 FROM dbo.[TIME] AS t WHERE t.[Hour] = h.Hr)
ORDER BY h.Hr;
SET @TimeRows = @@ROWCOUNT;

SELECT @TimeRows AS TimeRowsAdded, (SELECT COUNT(*) FROM dbo.[TIME]) AS TimeRowsTotal,
       (SELECT COUNT(*) FROM dbo.[TIME] WHERE Id_Time <> [Hour]) AS RowsWithIdNotEqualHour;
GO
