-- ETL: nonclustered indexes of the facts (one per foreign key + the degenerate dimensions STAY_FACT.SurveyID and
-- GUEST_REQUEST.RequestID; names and definitions as in dw_creation_scripts/*/04_*facts_constraints_and_indexes.sql).
-- Idempotent: a missing index is created, a DISABLED one (see disable_constraints_facts.sql) is rebuilt, an existing enabled one is
-- left alone. On the partitioned layout (partitioning column + PS_MONTHLY_DATE, see create_clustered_columnstore_index_facts.sql)
-- every index is created aligned with the table: ON PS_MONTHLY_DATE (CheckoutDate / RequestDate).
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;

DECLARE @Partitioned BIT = CASE WHEN EXISTS (SELECT 1 FROM sys.partition_schemes WHERE name = N'PS_MONTHLY_DATE') THEN 1 ELSE 0 END;
DECLARE @StayOn NVARCHAR(100) =
    CASE WHEN @Partitioned = 1 AND COL_LENGTH('dbo.STAY_FACT', 'CheckoutDate') IS NOT NULL THEN N' ON PS_MONTHLY_DATE (CheckoutDate)' ELSE N'' END;
DECLARE @RequestOn NVARCHAR(100) =
    CASE WHEN @Partitioned = 1 AND COL_LENGTH('dbo.GUEST_REQUEST', 'RequestDate') IS NOT NULL THEN N' ON PS_MONTHLY_DATE (RequestDate)' ELSE N'' END;

DECLARE @Index TABLE (Ord INT NOT NULL, TableName SYSNAME NOT NULL, IndexName SYSNAME NOT NULL, Columns NVARCHAR(200) NOT NULL);
INSERT @Index (Ord, TableName, IndexName, Columns) VALUES
    (1,  N'STAY_FACT',     N'IX_STAY_FACT_Id_StayProfile',        N'Id_StayProfile'),
    (2,  N'STAY_FACT',     N'IX_STAY_FACT_Id_CheckinDate',        N'Id_CheckinDate'),
    (3,  N'STAY_FACT',     N'IX_STAY_FACT_Id_CheckoutDate',       N'Id_CheckoutDate'),
    (4,  N'STAY_FACT',     N'IX_STAY_FACT_Id_Guest',              N'Id_Guest'),
    (5,  N'STAY_FACT',     N'IX_STAY_FACT_Id_Room',               N'Id_Room'),
    (6,  N'STAY_FACT',     N'IX_STAY_FACT_Id_Branch',             N'Id_Branch'),
    (7,  N'STAY_FACT',     N'IX_STAY_FACT_SurveyID',              N'SurveyID'),
    (8,  N'GUEST_REQUEST', N'IX_GUEST_REQUEST_Id_StayProfile',    N'Id_StayProfile'),
    (9,  N'GUEST_REQUEST', N'IX_GUEST_REQUEST_Id_RequestDate',    N'Id_RequestDate'),
    (10, N'GUEST_REQUEST', N'IX_GUEST_REQUEST_Id_ResolutionDate', N'Id_ResolutionDate'),
    (11, N'GUEST_REQUEST', N'IX_GUEST_REQUEST_Id_Time',           N'Id_Time'),
    (12, N'GUEST_REQUEST', N'IX_GUEST_REQUEST_Id_Room',           N'Id_Room'),
    (13, N'GUEST_REQUEST', N'IX_GUEST_REQUEST_Id_Employee',       N'Id_Employee'),
    (14, N'GUEST_REQUEST', N'IX_GUEST_REQUEST_Id_Branch',         N'Id_Branch'),
    (15, N'GUEST_REQUEST', N'IX_GUEST_REQUEST_Id_Junk',           N'Id_Junk'),
    (16, N'GUEST_REQUEST', N'IX_GUEST_REQUEST_RequestID',         N'RequestID');

DECLARE @sql NVARCHAR(MAX) = N'';
SELECT @sql += CASE
        WHEN i.object_id IS NULL
            THEN N'CREATE NONCLUSTERED INDEX ' + QUOTENAME(x.IndexName) + N' ON dbo.' + QUOTENAME(x.TableName) + N' (' + QUOTENAME(x.Columns) + N')'
                 + CASE x.TableName WHEN N'STAY_FACT' THEN @StayOn ELSE @RequestOn END + N';' + CHAR(10)
        WHEN i.is_disabled = 1
            THEN N'ALTER INDEX ' + QUOTENAME(x.IndexName) + N' ON dbo.' + QUOTENAME(x.TableName) + N' REBUILD;' + CHAR(10)
        ELSE N'' END
FROM @Index AS x
LEFT JOIN sys.indexes AS i ON i.object_id = OBJECT_ID(N'dbo.' + x.TableName) AND i.name = x.IndexName
ORDER BY x.Ord;

EXEC (@sql);
GO
