-- ETL: ENABLE the constraints of the dimension tables again and validate the loaded rows.
-- WITH CHECK makes the constraints trusted (the optimizer can rely on them). Counterpart: disable_constraints_dimensions.sql.
-- Run it after the keys / foreign keys are created (create_foreign_keys_dimensions.sql) and the indexes are rebuilt.
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
DECLARE @sql NVARCHAR(MAX) = N'';

SELECT @sql += N'ALTER TABLE ' + QUOTENAME(SCHEMA_NAME(o.schema_id)) + N'.' + QUOTENAME(o.name) + N' WITH CHECK CHECK CONSTRAINT ALL;' + CHAR(10)
FROM sys.objects AS o
WHERE o.type = 'U' AND SCHEMA_NAME(o.schema_id) = 'dbo' AND o.name IN (N'STAY_PROFILE', N'ROOM', N'HOTEL_BRANCH', N'EMPLOYEE', N'GUEST', N'DATE', N'TIME', N'JUNK', N'BRIDGE_EMPLOYEE_HIERARCHY');

EXEC (@sql);
GO
