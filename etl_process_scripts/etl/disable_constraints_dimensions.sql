-- ETL: DISABLE the constraints and the nonclustered indexes of the dimension tables before they are loaded.
--   * foreign keys and check constraints of the tables -> NOCHECK (the load is not slowed down by them and the order of
--     the inserts does not matter; they are validated again by enable_constraints_dimensions.sql)
--   * every nonclustered rowstore index -> DISABLE (it is then not maintained during the load and is rebuilt afterwards by
--     create_nonclustered_indexes_dimensions.sql; a duplicated business key would then stop the rebuild of its UNIQUE index)
-- The clustered indexes (primary keys) stay. Works on whatever exists: on the first run there is nothing to disable yet.
-- Dimension tables: STAY_PROFILE, ROOM, HOTEL_BRANCH, EMPLOYEE, GUEST, DATE, TIME, JUNK and BRIDGE_EMPLOYEE_HIERARCHY.
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
DECLARE @sql NVARCHAR(MAX) = N'';

SELECT @sql += N'ALTER TABLE ' + QUOTENAME(SCHEMA_NAME(o.schema_id)) + N'.' + QUOTENAME(o.name) + N' NOCHECK CONSTRAINT ALL;' + CHAR(10)
FROM sys.objects AS o
WHERE o.type = 'U' AND SCHEMA_NAME(o.schema_id) = 'dbo' AND o.name IN (N'STAY_PROFILE', N'ROOM', N'HOTEL_BRANCH', N'EMPLOYEE', N'GUEST', N'DATE', N'TIME', N'JUNK', N'BRIDGE_EMPLOYEE_HIERARCHY');

SELECT @sql += N'ALTER INDEX ' + QUOTENAME(i.name) + N' ON ' + QUOTENAME(SCHEMA_NAME(o.schema_id)) + N'.' + QUOTENAME(o.name) + N' DISABLE;' + CHAR(10)
FROM sys.indexes AS i
JOIN sys.objects AS o ON o.object_id = i.object_id
WHERE o.type = 'U' AND SCHEMA_NAME(o.schema_id) = 'dbo' AND o.name IN (N'STAY_PROFILE', N'ROOM', N'HOTEL_BRANCH', N'EMPLOYEE', N'GUEST', N'DATE', N'TIME', N'JUNK', N'BRIDGE_EMPLOYEE_HIERARCHY')
  AND i.type = 2 AND i.is_primary_key = 0 AND i.is_unique_constraint = 0 AND i.is_disabled = 0;

EXEC (@sql);
GO
