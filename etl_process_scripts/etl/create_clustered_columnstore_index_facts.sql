-- ETL: clustered columnstore indexes of the fact tables (CCI_STAY_FACT, CCI_GUEST_REQUEST) and their nonclustered primary keys
-- (names and definitions as in dw_creation_scripts/*/04_*facts_constraints_and_indexes.sql and with_partitions/01_01_*.sql).
-- Idempotent. A CCI is created AFTER the load when it does not exist (a columnstore built over loaded data gets full, ordered row
-- groups); when it already exists the rows loaded in the meantime are compressed (REORGANIZE ... COMPRESS_ALL_ROW_GROUPS) instead.
-- The layout of the warehouse is detected, separately for each fact table:
--   * the partitioning column (STAY_FACT.CheckoutDate / GUEST_REQUEST.RequestDate) exists and the partition scheme PS_MONTHLY_DATE
--     exists (dw_creation_scripts/with_partitions; the CCIs are normally created there before the first load by 01_01)
--       -> CCI ... ORDER (<date column>) ON PS_MONTHLY_DATE (<date column>), PK (Id, <date column>) ON PS_MONTHLY_DATE (<date column>)
--          (a unique index of a partitioned table must contain the partitioning column)
--   * otherwise (dw_creation_scripts/without_partitions)
--       -> CCI ... ORDER (Id_CheckoutDate / Id_RequestDate) (ORDER needs SQL Server 2022+), PK (Id)
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;

DECLARE @Partitioned BIT = CASE WHEN EXISTS (SELECT 1 FROM sys.partition_schemes WHERE name = N'PS_MONTHLY_DATE') THEN 1 ELSE 0 END;
DECLARE @StayPart BIT = CASE WHEN @Partitioned = 1 AND COL_LENGTH('dbo.STAY_FACT', 'CheckoutDate') IS NOT NULL THEN 1 ELSE 0 END;
DECLARE @RequestPart BIT = CASE WHEN @Partitioned = 1 AND COL_LENGTH('dbo.GUEST_REQUEST', 'RequestDate') IS NOT NULL THEN 1 ELSE 0 END;

-- ---------------------------------------------------------------- STAY_FACT
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.STAY_FACT') AND name = N'CCI_STAY_FACT')
BEGIN
    IF @StayPart = 1
        EXEC (N'CREATE CLUSTERED COLUMNSTORE INDEX CCI_STAY_FACT ON dbo.STAY_FACT ORDER (CheckoutDate) ON PS_MONTHLY_DATE (CheckoutDate);');
    ELSE
        EXEC (N'CREATE CLUSTERED COLUMNSTORE INDEX CCI_STAY_FACT ON dbo.STAY_FACT ORDER (Id_CheckoutDate);');
END
ELSE
    ALTER INDEX CCI_STAY_FACT ON dbo.STAY_FACT REORGANIZE WITH (COMPRESS_ALL_ROW_GROUPS = ON);

IF NOT EXISTS (SELECT 1 FROM sys.key_constraints WHERE parent_object_id = OBJECT_ID(N'dbo.STAY_FACT') AND name = N'PK_STAY_FACT')
BEGIN
    IF @StayPart = 1
        EXEC (N'ALTER TABLE dbo.STAY_FACT ADD CONSTRAINT PK_STAY_FACT PRIMARY KEY NONCLUSTERED (Id_Stay, CheckoutDate) ON PS_MONTHLY_DATE (CheckoutDate);');
    ELSE
        EXEC (N'ALTER TABLE dbo.STAY_FACT ADD CONSTRAINT PK_STAY_FACT PRIMARY KEY NONCLUSTERED (Id_Stay);');
END

-- ---------------------------------------------------------------- GUEST_REQUEST
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.GUEST_REQUEST') AND name = N'CCI_GUEST_REQUEST')
BEGIN
    IF @RequestPart = 1
        EXEC (N'CREATE CLUSTERED COLUMNSTORE INDEX CCI_GUEST_REQUEST ON dbo.GUEST_REQUEST ORDER (RequestDate) ON PS_MONTHLY_DATE (RequestDate);');
    ELSE
        EXEC (N'CREATE CLUSTERED COLUMNSTORE INDEX CCI_GUEST_REQUEST ON dbo.GUEST_REQUEST ORDER (Id_RequestDate);');
END
ELSE
    ALTER INDEX CCI_GUEST_REQUEST ON dbo.GUEST_REQUEST REORGANIZE WITH (COMPRESS_ALL_ROW_GROUPS = ON);

IF NOT EXISTS (SELECT 1 FROM sys.key_constraints WHERE parent_object_id = OBJECT_ID(N'dbo.GUEST_REQUEST') AND name = N'PK_GUEST_REQUEST')
BEGIN
    IF @RequestPart = 1
        EXEC (N'ALTER TABLE dbo.GUEST_REQUEST ADD CONSTRAINT PK_GUEST_REQUEST PRIMARY KEY NONCLUSTERED (Id_Request, RequestDate) ON PS_MONTHLY_DATE (RequestDate);');
    ELSE
        EXEC (N'ALTER TABLE dbo.GUEST_REQUEST ADD CONSTRAINT PK_GUEST_REQUEST PRIMARY KEY NONCLUSTERED (Id_Request);');
END

SELECT CASE @StayPart WHEN 1 THEN 'partitioned (PS_MONTHLY_DATE)' ELSE 'not partitioned' END AS STAY_FACT_Layout,
       CASE @RequestPart WHEN 1 THEN 'partitioned (PS_MONTHLY_DATE)' ELSE 'not partitioned' END AS GUEST_REQUEST_Layout;
GO
