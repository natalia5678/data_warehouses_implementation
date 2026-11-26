USE MarbleGuestRequestDW;
GO

-- Primary Keys (Clustered Indexes on Dimension Surrogate Keys)
ALTER TABLE dbo.STAY_PROFILE ADD CONSTRAINT PK_STAY_PROFILE PRIMARY KEY CLUSTERED (Id_StayProfile);
ALTER TABLE dbo.ROOM         ADD CONSTRAINT PK_ROOM         PRIMARY KEY CLUSTERED (Id_Room);
ALTER TABLE dbo.HOTEL_BRANCH ADD CONSTRAINT PK_HOTEL_BRANCH PRIMARY KEY CLUSTERED (Id_Branch);
ALTER TABLE dbo.EMPLOYEE     ADD CONSTRAINT PK_EMPLOYEE     PRIMARY KEY CLUSTERED (Id_Employee);
ALTER TABLE dbo.GUEST        ADD CONSTRAINT PK_GUEST        PRIMARY KEY CLUSTERED (Id_Guest);
ALTER TABLE dbo.DATE         ADD CONSTRAINT PK_DATE         PRIMARY KEY CLUSTERED (Id_Date);
ALTER TABLE dbo.TIME         ADD CONSTRAINT PK_TIME         PRIMARY KEY CLUSTERED (Id_Time);
ALTER TABLE dbo.JUNK         ADD CONSTRAINT PK_JUNK         PRIMARY KEY CLUSTERED (Id_Junk);

-- Composite PK and FKs on Recursive Bridge Table
ALTER TABLE dbo.BRIDGE_EMPLOYEE_HIERARCHY
    ADD CONSTRAINT PK_BRIDGE_EMPLOYEE_HIERARCHY PRIMARY KEY CLUSTERED (Id_Manager, Id_Employee);

ALTER TABLE dbo.BRIDGE_EMPLOYEE_HIERARCHY
    ADD CONSTRAINT FK_BRIDGE_MANAGER FOREIGN KEY (Id_Manager) REFERENCES dbo.EMPLOYEE (Id_Employee);

ALTER TABLE dbo.BRIDGE_EMPLOYEE_HIERARCHY
    ADD CONSTRAINT FK_BRIDGE_EMPLOYEE FOREIGN KEY (Id_Employee) REFERENCES dbo.EMPLOYEE (Id_Employee);

-- Check Constraints on Domain Values
ALTER TABLE dbo.STAY_PROFILE ADD CONSTRAINT CK_STAY_PROFILE_MEAL
    CHECK (MealOffer IN ('None', 'Breakfast Only', 'Supper Only', 'Breakfast and Supper'));

ALTER TABLE dbo.ROOM ADD CONSTRAINT CK_ROOM_APARTMENT
    CHECK (ApartmentType IN ('Standard', 'Deluxe', 'Superior'));

ALTER TABLE dbo.EMPLOYEE ADD CONSTRAINT CK_EMPLOYEE_ROLE
    CHECK (Role IN ('Receptionist', 'Housekeeper', 'Technician', 'Head Manager', 'Kitchen staff'));

ALTER TABLE dbo.EMPLOYEE ADD CONSTRAINT CK_EMPLOYEE_EDUCATION
    CHECK (Education IN ('Middle school', 'Graduate', 'First degree', 'Second degree'));

ALTER TABLE dbo.EMPLOYEE ADD CONSTRAINT CK_EMPLOYEE_EXPERIENCE
    CHECK (WorkExperience IN ('up to one year', 'between one and five years', 'more than five years'));

ALTER TABLE dbo.JUNK ADD CONSTRAINT CK_JUNK_CATEGORY
    CHECK (Category IN (
        'extra pillows', 'amenities restock', 'additional toilet paper',
        'ordering room service', 'towel exchange', 'wake-up call',
        'transportation request', 'equipment issue', 'ordering a meal to a specific room',
        'loud neighbor complaint', 'bad service complaint', 'other complaint'
    ));

-- Non-Clustered Indexes on Dimension Business Keys
CREATE NONCLUSTERED INDEX NCI_STAY_PROFILE_BK ON dbo.STAY_PROFILE (StayID);
CREATE NONCLUSTERED INDEX NCI_ROOM_BK         ON dbo.ROOM (RoomID);
CREATE NONCLUSTERED INDEX NCI_HOTEL_BRANCH_BK ON dbo.HOTEL_BRANCH (BranchID);
CREATE NONCLUSTERED INDEX NCI_EMPLOYEE_BK     ON dbo.EMPLOYEE (EmployeeID, IsCurrent) INCLUDE (ValidFrom, ValidTo);
CREATE NONCLUSTERED INDEX NCI_GUEST_BK        ON dbo.GUEST (GuestID, IsCurrent);
CREATE NONCLUSTERED INDEX NCI_DATE_DATE       ON dbo.DATE (Date);
CREATE NONCLUSTERED INDEX NCI_BRIDGE_EMP      ON dbo.BRIDGE_EMPLOYEE_HIERARCHY (Id_Employee) INCLUDE (Id_Manager, DepthDistance, IsTopFlag);
GO
