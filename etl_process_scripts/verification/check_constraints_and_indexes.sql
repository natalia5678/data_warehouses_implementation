-- Verification: the keys, constraints and indexes created by the ETL (the same names and definitions as the 04_ scripts of
-- dw_creation_scripts/) exist, are enabled and trusted after the run.
--   * the 9 primary keys and 9 nonclustered indexes of the dimensions, the 2 columnstore indexes, 2 primary keys and
--     16 nonclustered indexes of the facts
--   * no disabled index; every foreign key and check constraint enabled and trusted (WITH CHECK: no row violates them)
--   * partitioned layout: every index of the facts is on the partition scheme PS_MONTHLY_DATE
-- Output: PASS / FAIL / INFO lines.
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
DECLARE @R TABLE (Ord INT IDENTITY(1,1), [Check] NVARCHAR(300) NOT NULL, Expected NVARCHAR(100) NULL, Actual NVARCHAR(300) NULL);
DECLARE @Ix TABLE (TableName SYSNAME, IndexName SYSNAME);
INSERT @Ix VALUES
    (N'STAY_PROFILE', N'PK_STAY_PROFILE'), (N'ROOM', N'PK_ROOM'), (N'HOTEL_BRANCH', N'PK_HOTEL_BRANCH'), (N'EMPLOYEE', N'PK_EMPLOYEE'),
    (N'GUEST', N'PK_GUEST'), (N'DATE', N'PK_DATE'), (N'TIME', N'PK_TIME'), (N'JUNK', N'PK_JUNK'),
    (N'BRIDGE_EMPLOYEE_HIERARCHY', N'PK_BRIDGE_EMPLOYEE_HIERARCHY'),
    (N'STAY_PROFILE', N'UX_STAY_PROFILE_StayID'), (N'ROOM', N'UX_ROOM_RoomID'), (N'HOTEL_BRANCH', N'UX_HOTEL_BRANCH_BranchID'),
    (N'DATE', N'UX_DATE_Date'), (N'TIME', N'UX_TIME_Hour'), (N'JUNK', N'UX_JUNK_Category'), (N'EMPLOYEE', N'UX_EMPLOYEE_EmployeeID_ValidFrom'),
    (N'GUEST', N'IX_GUEST_GuestID'), (N'BRIDGE_EMPLOYEE_HIERARCHY', N'IX_BRIDGE_Id_Employee'),
    (N'STAY_FACT', N'CCI_STAY_FACT'), (N'STAY_FACT', N'PK_STAY_FACT'), (N'GUEST_REQUEST', N'CCI_GUEST_REQUEST'), (N'GUEST_REQUEST', N'PK_GUEST_REQUEST'),
    (N'STAY_FACT', N'IX_STAY_FACT_Id_StayProfile'), (N'STAY_FACT', N'IX_STAY_FACT_Id_CheckinDate'), (N'STAY_FACT', N'IX_STAY_FACT_Id_CheckoutDate'),
    (N'STAY_FACT', N'IX_STAY_FACT_Id_Guest'), (N'STAY_FACT', N'IX_STAY_FACT_Id_Room'), (N'STAY_FACT', N'IX_STAY_FACT_Id_Branch'),
    (N'STAY_FACT', N'IX_STAY_FACT_SurveyID'),
    (N'GUEST_REQUEST', N'IX_GUEST_REQUEST_Id_StayProfile'), (N'GUEST_REQUEST', N'IX_GUEST_REQUEST_Id_RequestDate'),
    (N'GUEST_REQUEST', N'IX_GUEST_REQUEST_Id_ResolutionDate'), (N'GUEST_REQUEST', N'IX_GUEST_REQUEST_Id_Time'),
    (N'GUEST_REQUEST', N'IX_GUEST_REQUEST_Id_Room'), (N'GUEST_REQUEST', N'IX_GUEST_REQUEST_Id_Employee'),
    (N'GUEST_REQUEST', N'IX_GUEST_REQUEST_Id_Branch'), (N'GUEST_REQUEST', N'IX_GUEST_REQUEST_Id_Junk'), (N'GUEST_REQUEST', N'IX_GUEST_REQUEST_RequestID');
DECLARE @Fk TABLE (FkName SYSNAME);
INSERT @Fk VALUES (N'FK_BRIDGE_MANAGER'), (N'FK_BRIDGE_EMPLOYEE'),
    (N'FK_STAY_FACT_STAY_PROFILE'), (N'FK_STAY_FACT_CheckinDate'), (N'FK_STAY_FACT_CheckoutDate'), (N'FK_STAY_FACT_GUEST'),
    (N'FK_STAY_FACT_ROOM'), (N'FK_STAY_FACT_HOTEL_BRANCH'),
    (N'FK_GUEST_REQUEST_STAY_PROFILE'), (N'FK_GUEST_REQUEST_RequestDate'), (N'FK_GUEST_REQUEST_ResolutionDate'), (N'FK_GUEST_REQUEST_TIME'),
    (N'FK_GUEST_REQUEST_ROOM'), (N'FK_GUEST_REQUEST_EMPLOYEE'), (N'FK_GUEST_REQUEST_HOTEL_BRANCH'), (N'FK_GUEST_REQUEST_JUNK');

INSERT @R ([Check], Expected, Actual)
SELECT N'indexes of the 04_ scripts missing (of ' + CAST((SELECT COUNT(*) FROM @Ix) AS NVARCHAR(10)) + N')', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM @Ix AS x WHERE NOT EXISTS (SELECT 1 FROM sys.indexes AS i WHERE i.object_id = OBJECT_ID(N'dbo.' + QUOTENAME(x.TableName)) AND i.name = x.IndexName)
UNION ALL SELECT N'disabled indexes', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM sys.indexes AS i WHERE OBJECTPROPERTY(i.object_id, 'IsUserTable') = 1 AND i.is_disabled = 1
UNION ALL SELECT N'foreign keys of the 04_ scripts missing (of ' + CAST((SELECT COUNT(*) FROM @Fk) AS NVARCHAR(10)) + N')', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM @Fk AS x WHERE NOT EXISTS (SELECT 1 FROM sys.foreign_keys AS k WHERE k.name = x.FkName)
UNION ALL SELECT N'foreign keys disabled or not trusted', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM sys.foreign_keys WHERE is_disabled = 1 OR is_not_trusted = 1
UNION ALL SELECT N'check constraints disabled or not trusted (of ' + CAST((SELECT COUNT(*) FROM sys.check_constraints) AS NVARCHAR(10)) + N')', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM sys.check_constraints WHERE is_disabled = 1 OR is_not_trusted = 1;

IF EXISTS (SELECT 1 FROM sys.partition_schemes WHERE name = N'PS_MONTHLY_DATE') AND COL_LENGTH('dbo.STAY_FACT', 'CheckoutDate') IS NOT NULL
    INSERT @R ([Check], Expected, Actual)
    SELECT N'partitioned layout: indexes of the facts not on PS_MONTHLY_DATE', N'0', CAST(COUNT(*) AS NVARCHAR(100))
    FROM sys.indexes AS i JOIN sys.data_spaces AS ds ON ds.data_space_id = i.data_space_id
    WHERE i.object_id IN (OBJECT_ID(N'dbo.STAY_FACT'), OBJECT_ID(N'dbo.GUEST_REQUEST')) AND i.index_id > 0
      AND NOT (ds.type = 'PS' AND ds.name = N'PS_MONTHLY_DATE');
ELSE
    INSERT @R ([Check], Actual) VALUES (N'layout', N'warehouse without partitions');

SELECT CASE WHEN Expected IS NULL THEN 'INFO' WHEN Expected = Actual THEN 'PASS' ELSE 'FAIL' END + '  ' + [Check] + ': ' + ISNULL(Actual, '')
       + CASE WHEN Expected IS NULL OR Expected = Actual THEN '' ELSE ' (expected ' + Expected + ')' END AS Result
FROM @R ORDER BY Ord;
GO
