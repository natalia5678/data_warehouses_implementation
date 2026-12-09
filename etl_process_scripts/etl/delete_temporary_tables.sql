-- ETL: removes ALL temporary objects of the ETL from MarbleGuestRequestDW: every table and function whose name starts with "temp_".
-- Some temp_ tables are shared between scripts (e.g. the extracted CSV files are read by several dimension loads), so no single
-- load script can drop them. Tables of a step that was interrupted by an error are removed here too.
-- 02_ETL.py runs this script as the last step; with --keep_temporary_tables it does not. Tables without the prefix are never touched.
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;

DECLARE @sql NVARCHAR(MAX) = N'', @n INT;

SELECT @sql += N'DROP TABLE ' + QUOTENAME(SCHEMA_NAME(schema_id)) + N'.' + QUOTENAME(name) + N';' + CHAR(10)
FROM sys.tables
WHERE name LIKE N'temp[_]%';
SET @n = @@ROWCOUNT;
EXEC (@sql);

SET @sql = N'';
SELECT @sql += N'DROP FUNCTION ' + QUOTENAME(SCHEMA_NAME(schema_id)) + N'.' + QUOTENAME(name) + N';' + CHAR(10)
FROM sys.objects
WHERE type IN ('FN', 'IF', 'TF') AND name LIKE N'temp[_]%';
EXEC (@sql);

SELECT 'temporary tables dropped' AS Step, @n AS [Count];
SELECT COUNT(*) AS TemporaryTablesLeft FROM sys.tables WHERE name LIKE N'temp[_]%';
GO
