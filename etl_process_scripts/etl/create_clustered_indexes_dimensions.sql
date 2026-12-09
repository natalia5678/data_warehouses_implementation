-- ETL: clustered indexes (= primary keys) of the dimensions, on the IDENTITY surrogate keys (names and definitions as in
-- dw_creation_scripts/*/04_*dimensions_constraints_and_indexes.sql). Idempotent: a key that already exists is left alone.
-- Created after the first load of the dimensions; on later runs they exist and stay enabled during the load.
:on error exit
USE MarbleGuestRequestDW;
GO

IF OBJECT_ID(N'dbo.STAY_PROFILE') IS NOT NULL AND NOT EXISTS (SELECT 1 FROM sys.key_constraints WHERE parent_object_id = OBJECT_ID(N'dbo.STAY_PROFILE') AND type = 'PK')
    ALTER TABLE dbo.STAY_PROFILE ADD CONSTRAINT PK_STAY_PROFILE PRIMARY KEY CLUSTERED (Id_StayProfile);
IF OBJECT_ID(N'dbo.ROOM') IS NOT NULL AND NOT EXISTS (SELECT 1 FROM sys.key_constraints WHERE parent_object_id = OBJECT_ID(N'dbo.ROOM') AND type = 'PK')
    ALTER TABLE dbo.ROOM ADD CONSTRAINT PK_ROOM PRIMARY KEY CLUSTERED (Id_Room);
IF OBJECT_ID(N'dbo.HOTEL_BRANCH') IS NOT NULL AND NOT EXISTS (SELECT 1 FROM sys.key_constraints WHERE parent_object_id = OBJECT_ID(N'dbo.HOTEL_BRANCH') AND type = 'PK')
    ALTER TABLE dbo.HOTEL_BRANCH ADD CONSTRAINT PK_HOTEL_BRANCH PRIMARY KEY CLUSTERED (Id_Branch);
IF OBJECT_ID(N'dbo.EMPLOYEE') IS NOT NULL AND NOT EXISTS (SELECT 1 FROM sys.key_constraints WHERE parent_object_id = OBJECT_ID(N'dbo.EMPLOYEE') AND type = 'PK')
    ALTER TABLE dbo.EMPLOYEE ADD CONSTRAINT PK_EMPLOYEE PRIMARY KEY CLUSTERED (Id_Employee);
IF OBJECT_ID(N'dbo.GUEST') IS NOT NULL AND NOT EXISTS (SELECT 1 FROM sys.key_constraints WHERE parent_object_id = OBJECT_ID(N'dbo.GUEST') AND type = 'PK')
    ALTER TABLE dbo.GUEST ADD CONSTRAINT PK_GUEST PRIMARY KEY CLUSTERED (Id_Guest);
IF OBJECT_ID(N'dbo.DATE') IS NOT NULL AND NOT EXISTS (SELECT 1 FROM sys.key_constraints WHERE parent_object_id = OBJECT_ID(N'dbo.DATE') AND type = 'PK')
    ALTER TABLE dbo.[DATE] ADD CONSTRAINT PK_DATE PRIMARY KEY CLUSTERED (Id_Date);
IF OBJECT_ID(N'dbo.TIME') IS NOT NULL AND NOT EXISTS (SELECT 1 FROM sys.key_constraints WHERE parent_object_id = OBJECT_ID(N'dbo.TIME') AND type = 'PK')
    ALTER TABLE dbo.[TIME] ADD CONSTRAINT PK_TIME PRIMARY KEY CLUSTERED (Id_Time);
IF OBJECT_ID(N'dbo.JUNK') IS NOT NULL AND NOT EXISTS (SELECT 1 FROM sys.key_constraints WHERE parent_object_id = OBJECT_ID(N'dbo.JUNK') AND type = 'PK')
    ALTER TABLE dbo.JUNK ADD CONSTRAINT PK_JUNK PRIMARY KEY CLUSTERED (Id_Junk);
IF OBJECT_ID(N'dbo.BRIDGE_EMPLOYEE_HIERARCHY') IS NOT NULL AND NOT EXISTS (SELECT 1 FROM sys.key_constraints WHERE parent_object_id = OBJECT_ID(N'dbo.BRIDGE_EMPLOYEE_HIERARCHY') AND type = 'PK')
    ALTER TABLE dbo.BRIDGE_EMPLOYEE_HIERARCHY ADD CONSTRAINT PK_BRIDGE_EMPLOYEE_HIERARCHY PRIMARY KEY CLUSTERED (Id_Manager, Id_Employee);
GO
