-- ETL: nonclustered indexes of the dimensions (names and definitions as in dw_creation_scripts/*/04_*dimensions_constraints_and_indexes.sql).
-- Idempotent: a missing index is created, a DISABLED one (see disable_constraints_dimensions.sql) is rebuilt, an existing enabled
-- one is left alone.
--   business keys: unique for STAY_PROFILE, ROOM, HOTEL_BRANCH, DATE, TIME, JUNK and for EMPLOYEE (EmployeeID, ValidFrom) - one
--                  version per start date; NOT unique for GUEST (SCD2 with IsCurrent only: GuestID repeats across versions)
--   foreign key:   BRIDGE_EMPLOYEE_HIERARCHY.Id_Employee (Id_Manager is the first column of the primary key)
:on error exit
USE MarbleGuestRequestDW;
GO

-- STAY_PROFILE.UX_STAY_PROFILE_StayID
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.STAY_PROFILE') AND name = N'UX_STAY_PROFILE_StayID')
    CREATE UNIQUE NONCLUSTERED INDEX UX_STAY_PROFILE_StayID ON dbo.STAY_PROFILE (StayID);
ELSE IF EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.STAY_PROFILE') AND name = N'UX_STAY_PROFILE_StayID' AND is_disabled = 1)
    ALTER INDEX UX_STAY_PROFILE_StayID ON dbo.STAY_PROFILE REBUILD;

-- ROOM.UX_ROOM_RoomID
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.ROOM') AND name = N'UX_ROOM_RoomID')
    CREATE UNIQUE NONCLUSTERED INDEX UX_ROOM_RoomID ON dbo.ROOM (RoomID);
ELSE IF EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.ROOM') AND name = N'UX_ROOM_RoomID' AND is_disabled = 1)
    ALTER INDEX UX_ROOM_RoomID ON dbo.ROOM REBUILD;

-- HOTEL_BRANCH.UX_HOTEL_BRANCH_BranchID
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.HOTEL_BRANCH') AND name = N'UX_HOTEL_BRANCH_BranchID')
    CREATE UNIQUE NONCLUSTERED INDEX UX_HOTEL_BRANCH_BranchID ON dbo.HOTEL_BRANCH (BranchID);
ELSE IF EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.HOTEL_BRANCH') AND name = N'UX_HOTEL_BRANCH_BranchID' AND is_disabled = 1)
    ALTER INDEX UX_HOTEL_BRANCH_BranchID ON dbo.HOTEL_BRANCH REBUILD;

-- DATE.UX_DATE_Date
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.DATE') AND name = N'UX_DATE_Date')
    CREATE UNIQUE NONCLUSTERED INDEX UX_DATE_Date ON dbo.[DATE] ([Date]);
ELSE IF EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.DATE') AND name = N'UX_DATE_Date' AND is_disabled = 1)
    ALTER INDEX UX_DATE_Date ON dbo.[DATE] REBUILD;

-- TIME.UX_TIME_Hour
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.TIME') AND name = N'UX_TIME_Hour')
    CREATE UNIQUE NONCLUSTERED INDEX UX_TIME_Hour ON dbo.[TIME] ([Hour]);
ELSE IF EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.TIME') AND name = N'UX_TIME_Hour' AND is_disabled = 1)
    ALTER INDEX UX_TIME_Hour ON dbo.[TIME] REBUILD;

-- JUNK.UX_JUNK_Category
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.JUNK') AND name = N'UX_JUNK_Category')
    CREATE UNIQUE NONCLUSTERED INDEX UX_JUNK_Category ON dbo.JUNK (Category);
ELSE IF EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.JUNK') AND name = N'UX_JUNK_Category' AND is_disabled = 1)
    ALTER INDEX UX_JUNK_Category ON dbo.JUNK REBUILD;

-- EMPLOYEE.UX_EMPLOYEE_EmployeeID_ValidFrom
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.EMPLOYEE') AND name = N'UX_EMPLOYEE_EmployeeID_ValidFrom')
    CREATE UNIQUE NONCLUSTERED INDEX UX_EMPLOYEE_EmployeeID_ValidFrom ON dbo.EMPLOYEE (EmployeeID, ValidFrom) INCLUDE (ValidTo, IsCurrent);
ELSE IF EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.EMPLOYEE') AND name = N'UX_EMPLOYEE_EmployeeID_ValidFrom' AND is_disabled = 1)
    ALTER INDEX UX_EMPLOYEE_EmployeeID_ValidFrom ON dbo.EMPLOYEE REBUILD;

-- GUEST.IX_GUEST_GuestID
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.GUEST') AND name = N'IX_GUEST_GuestID')
    CREATE NONCLUSTERED INDEX IX_GUEST_GuestID ON dbo.GUEST (GuestID) INCLUDE (IsCurrent);
ELSE IF EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.GUEST') AND name = N'IX_GUEST_GuestID' AND is_disabled = 1)
    ALTER INDEX IX_GUEST_GuestID ON dbo.GUEST REBUILD;

-- BRIDGE_EMPLOYEE_HIERARCHY.IX_BRIDGE_Id_Employee
IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.BRIDGE_EMPLOYEE_HIERARCHY') AND name = N'IX_BRIDGE_Id_Employee')
    CREATE NONCLUSTERED INDEX IX_BRIDGE_Id_Employee ON dbo.BRIDGE_EMPLOYEE_HIERARCHY (Id_Employee) INCLUDE (DepthDistance, IsTopFlag);
ELSE IF EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.BRIDGE_EMPLOYEE_HIERARCHY') AND name = N'IX_BRIDGE_Id_Employee' AND is_disabled = 1)
    ALTER INDEX IX_BRIDGE_Id_Employee ON dbo.BRIDGE_EMPLOYEE_HIERARCHY REBUILD;
GO
