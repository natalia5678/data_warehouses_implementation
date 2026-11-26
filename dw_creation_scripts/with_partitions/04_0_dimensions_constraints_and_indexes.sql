-- No partition-specific dimension changes: this script intentionally matches the without_partitions dimension script.
USE MarbleGuestRequestDW;
GO

-- This file is a collection of sections used at different points of the ETL process (see README.md):
-- for the initial load run only the creation sections, after 03_bulk_load.sql and before the fact script.

-- ===================== Dimension primary keys (clustered indexes on the IDENTITY surrogate keys) =====================

ALTER TABLE dbo.STAY_PROFILE ADD CONSTRAINT PK_STAY_PROFILE PRIMARY KEY CLUSTERED (Id_StayProfile);
ALTER TABLE dbo.ROOM         ADD CONSTRAINT PK_ROOM         PRIMARY KEY CLUSTERED (Id_Room);
ALTER TABLE dbo.HOTEL_BRANCH ADD CONSTRAINT PK_HOTEL_BRANCH PRIMARY KEY CLUSTERED (Id_Branch);
ALTER TABLE dbo.EMPLOYEE     ADD CONSTRAINT PK_EMPLOYEE     PRIMARY KEY CLUSTERED (Id_Employee);
ALTER TABLE dbo.GUEST        ADD CONSTRAINT PK_GUEST        PRIMARY KEY CLUSTERED (Id_Guest);
ALTER TABLE dbo.[DATE]       ADD CONSTRAINT PK_DATE         PRIMARY KEY CLUSTERED (Id_Date);
ALTER TABLE dbo.[TIME]       ADD CONSTRAINT PK_TIME         PRIMARY KEY CLUSTERED (Id_Time);
ALTER TABLE dbo.JUNK         ADD CONSTRAINT PK_JUNK         PRIMARY KEY CLUSTERED (Id_Junk);

-- The bridge is keyed by the (manager version, employee version) path.
ALTER TABLE dbo.BRIDGE_EMPLOYEE_HIERARCHY ADD CONSTRAINT PK_BRIDGE_EMPLOYEE_HIERARCHY PRIMARY KEY CLUSTERED (Id_Manager, Id_Employee);
GO

-- ===================== Foreign keys =====================

ALTER TABLE dbo.BRIDGE_EMPLOYEE_HIERARCHY ADD CONSTRAINT FK_BRIDGE_MANAGER  FOREIGN KEY (Id_Manager)  REFERENCES dbo.EMPLOYEE (Id_Employee);
ALTER TABLE dbo.BRIDGE_EMPLOYEE_HIERARCHY ADD CONSTRAINT FK_BRIDGE_EMPLOYEE FOREIGN KEY (Id_Employee) REFERENCES dbo.EMPLOYEE (Id_Employee);
GO

-- ===================== Business key indexes =====================

CREATE UNIQUE NONCLUSTERED INDEX UX_STAY_PROFILE_StayID   ON dbo.STAY_PROFILE (StayID);
CREATE UNIQUE NONCLUSTERED INDEX UX_ROOM_RoomID           ON dbo.ROOM (RoomID);
CREATE UNIQUE NONCLUSTERED INDEX UX_HOTEL_BRANCH_BranchID ON dbo.HOTEL_BRANCH (BranchID);
CREATE UNIQUE NONCLUSTERED INDEX UX_DATE_Date             ON dbo.[DATE] ([Date]);
CREATE UNIQUE NONCLUSTERED INDEX UX_TIME_Hour             ON dbo.[TIME] ([Hour]);
CREATE UNIQUE NONCLUSTERED INDEX UX_JUNK_Category         ON dbo.JUNK (Category);

-- SCD2 tables: the business key repeats across versions, so it is unique only together with the version start.
CREATE UNIQUE NONCLUSTERED INDEX UX_EMPLOYEE_EmployeeID_ValidFrom ON dbo.EMPLOYEE (EmployeeID, ValidFrom) INCLUDE (ValidTo, IsCurrent);
CREATE NONCLUSTERED INDEX IX_GUEST_GuestID ON dbo.GUEST (GuestID) INCLUDE (IsCurrent);
GO

-- ===================== Foreign key indexes =====================

-- Lookups from a subordinate to its managers (the clustered PK already serves Id_Manager lookups).
CREATE NONCLUSTERED INDEX IX_BRIDGE_Id_Employee ON dbo.BRIDGE_EMPLOYEE_HIERARCHY (Id_Employee) INCLUDE (DepthDistance, IsTopFlag);
GO

-- ===================== Disable foreign keys and nonclustered indexes (e.g. before a large dimension load) =====================

ALTER TABLE dbo.BRIDGE_EMPLOYEE_HIERARCHY NOCHECK CONSTRAINT FK_BRIDGE_MANAGER;
ALTER TABLE dbo.BRIDGE_EMPLOYEE_HIERARCHY NOCHECK CONSTRAINT FK_BRIDGE_EMPLOYEE;

ALTER INDEX UX_STAY_PROFILE_StayID           ON dbo.STAY_PROFILE DISABLE;
ALTER INDEX UX_ROOM_RoomID                   ON dbo.ROOM DISABLE;
ALTER INDEX UX_HOTEL_BRANCH_BranchID         ON dbo.HOTEL_BRANCH DISABLE;
ALTER INDEX UX_DATE_Date                     ON dbo.[DATE] DISABLE;
ALTER INDEX UX_TIME_Hour                     ON dbo.[TIME] DISABLE;
ALTER INDEX UX_JUNK_Category                 ON dbo.JUNK DISABLE;
ALTER INDEX UX_EMPLOYEE_EmployeeID_ValidFrom ON dbo.EMPLOYEE DISABLE;
ALTER INDEX IX_GUEST_GuestID                 ON dbo.GUEST DISABLE;
ALTER INDEX IX_BRIDGE_Id_Employee            ON dbo.BRIDGE_EMPLOYEE_HIERARCHY DISABLE;
GO

-- ===================== Rebuild nonclustered indexes and re-enable foreign keys =====================

ALTER INDEX UX_STAY_PROFILE_StayID           ON dbo.STAY_PROFILE REBUILD;
ALTER INDEX UX_ROOM_RoomID                   ON dbo.ROOM REBUILD;
ALTER INDEX UX_HOTEL_BRANCH_BranchID         ON dbo.HOTEL_BRANCH REBUILD;
ALTER INDEX UX_DATE_Date                     ON dbo.[DATE] REBUILD;
ALTER INDEX UX_TIME_Hour                     ON dbo.[TIME] REBUILD;
ALTER INDEX UX_JUNK_Category                 ON dbo.JUNK REBUILD;
ALTER INDEX UX_EMPLOYEE_EmployeeID_ValidFrom ON dbo.EMPLOYEE REBUILD;
ALTER INDEX IX_GUEST_GuestID                 ON dbo.GUEST REBUILD;
ALTER INDEX IX_BRIDGE_Id_Employee            ON dbo.BRIDGE_EMPLOYEE_HIERARCHY REBUILD;

ALTER TABLE dbo.BRIDGE_EMPLOYEE_HIERARCHY WITH CHECK CHECK CONSTRAINT FK_BRIDGE_MANAGER;
ALTER TABLE dbo.BRIDGE_EMPLOYEE_HIERARCHY WITH CHECK CHECK CONSTRAINT FK_BRIDGE_EMPLOYEE;
GO
