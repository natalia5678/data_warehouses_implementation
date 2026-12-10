-- Verification: the physical flat tables FLAT_TABLE / FLAT_TABLE2 (rebuilt by load_flat_table.sql).
--   * one row per fact row (STAY_FACT / GUEST_REQUEST)
--   * the same rows as the views FlatTable / FlatTable2 (EXCEPT in both directions, all columns)
--   * the columnstore indexes hold no uncompressed (delta) row groups
--   the requests without a hotel / department manager on their date are counted (the view uses the manager versions valid on
--   the request date; requests dated before a manager's first version have none - the hire-date data issue)
-- Output: PASS / FAIL / INFO lines.
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
DECLARE @R TABLE (Ord INT IDENTITY(1,1), [Check] NVARCHAR(300) NOT NULL, Expected NVARCHAR(100) NULL, Actual NVARCHAR(300) NULL);

INSERT @R ([Check], Expected, Actual)
SELECT N'FLAT_TABLE rows = STAY_FACT rows', CAST((SELECT COUNT(*) FROM dbo.STAY_FACT) AS NVARCHAR(100)), CAST(COUNT(*) AS NVARCHAR(100)) FROM dbo.FLAT_TABLE
UNION ALL SELECT N'FLAT_TABLE2 rows = GUEST_REQUEST rows', CAST((SELECT COUNT(*) FROM dbo.GUEST_REQUEST) AS NVARCHAR(100)), CAST(COUNT(*) AS NVARCHAR(100)) FROM dbo.FLAT_TABLE2
UNION ALL SELECT N'FLAT_TABLE rows not in the view FlatTable', N'0', CAST(COUNT(*) AS NVARCHAR(100)) FROM (SELECT * FROM dbo.FLAT_TABLE EXCEPT SELECT * FROM dbo.FlatTable) AS x
UNION ALL SELECT N'FlatTable rows not in FLAT_TABLE', N'0', CAST(COUNT(*) AS NVARCHAR(100)) FROM (SELECT * FROM dbo.FlatTable EXCEPT SELECT * FROM dbo.FLAT_TABLE) AS x
UNION ALL SELECT N'FLAT_TABLE2 rows not in the view FlatTable2', N'0', CAST(COUNT(*) AS NVARCHAR(100)) FROM (SELECT * FROM dbo.FLAT_TABLE2 EXCEPT SELECT * FROM dbo.FlatTable2) AS x
UNION ALL SELECT N'FlatTable2 rows not in FLAT_TABLE2', N'0', CAST(COUNT(*) AS NVARCHAR(100)) FROM (SELECT * FROM dbo.FlatTable2 EXCEPT SELECT * FROM dbo.FLAT_TABLE2) AS x
UNION ALL SELECT N'uncompressed row groups in CCI_FLAT_TABLE / CCI_FLAT_TABLE2', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM sys.dm_db_column_store_row_group_physical_stats
WHERE object_id IN (OBJECT_ID(N'dbo.FLAT_TABLE'), OBJECT_ID(N'dbo.FLAT_TABLE2')) AND state_desc NOT IN ('COMPRESSED', 'TOMBSTONE')
UNION ALL SELECT N'FLAT_TABLE2 requests without HotelManager / without DepartmentManager on their date', NULL,
       CONCAT(SUM(CASE WHEN HotelManager IS NULL THEN 1 ELSE 0 END), ' / ', SUM(CASE WHEN DepartmentManager IS NULL THEN 1 ELSE 0 END))
FROM dbo.FLAT_TABLE2;

SELECT CASE WHEN Expected IS NULL THEN 'INFO' WHEN Expected = Actual THEN 'PASS' ELSE 'FAIL' END + '  ' + [Check] + ': ' + ISNULL(Actual, '')
       + CASE WHEN Expected IS NULL OR Expected = Actual THEN '' ELSE ' (expected ' + Expected + ')' END AS Result
FROM @R ORDER BY Ord;
GO
