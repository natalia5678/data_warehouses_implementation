-- ETL: DISABLE the constraints and the nonclustered indexes of the fact tables before they are loaded.
--   * foreign keys and check constraints of the tables -> NOCHECK (the load is not slowed down by them and the order of
--     the inserts does not matter; they are validated again by enable_constraints_facts.sql)
--   * every nonclustered rowstore index -> DISABLE (it is then not maintained during the load and is rebuilt afterwards by
--     create_nonclustered_indexes_facts.sql)
-- The clustered columnstore indexes and the (nonclustered) primary keys stay. Works on whatever exists: on the first run there is nothing to disable yet.
-- Fact tables: STAY_FACT and GUEST_REQUEST.
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
DECLARE @sql NVARCHAR(MAX) = N'';

SELECT @sql += N'ALTER TABLE ' + QUOTENAME(SCHEMA_NAME(o.schema_id)) + N'.' + QUOTENAME(o.name) + N' NOCHECK CONSTRAINT ALL;' + CHAR(10)
FROM sys.objects AS o
WHERE o.type = 'U' AND SCHEMA_NAME(o.schema_id) = 'dbo' AND o.name IN (N'STAY_FACT', N'GUEST_REQUEST');

SELECT @sql += N'ALTER INDEX ' + QUOTENAME(i.name) + N' ON ' + QUOTENAME(SCHEMA_NAME(o.schema_id)) + N'.' + QUOTENAME(o.name) + N' DISABLE;' + CHAR(10)
FROM sys.indexes AS i
JOIN sys.objects AS o ON o.object_id = i.object_id
WHERE o.type = 'U' AND SCHEMA_NAME(o.schema_id) = 'dbo' AND o.name IN (N'STAY_FACT', N'GUEST_REQUEST')
  AND i.type = 2 AND i.is_primary_key = 0 AND i.is_unique_constraint = 0 AND i.is_disabled = 0;

EXEC (@sql);
GO
