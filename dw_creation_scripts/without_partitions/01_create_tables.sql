-- Marble Guest Request Data Warehouse (Non-Partitioned Version)
IF DB_ID(N'MarbleGuestRequestDW') IS NULL
BEGIN
    CREATE DATABASE MarbleGuestRequestDW;
END;
GO

USE MarbleGuestRequestDW;
GO

-- Drop views & tables in dependency order for idempotent execution
IF OBJECT_ID(N'dbo.FlatTableStay', N'V') IS NOT NULL DROP VIEW dbo.FlatTableStay;
IF OBJECT_ID(N'dbo.FlatTableRequest', N'V') IS NOT NULL DROP VIEW dbo.FlatTableRequest;
IF OBJECT_ID(N'dbo.FLAT_TABLE_STAY', N'U') IS NOT NULL DROP TABLE dbo.FLAT_TABLE_STAY;
IF OBJECT_ID(N'dbo.FLAT_TABLE_REQUEST', N'U') IS NOT NULL DROP TABLE dbo.FLAT_TABLE_REQUEST;

IF OBJECT_ID(N'dbo.GUEST_REQUEST', N'U') IS NOT NULL DROP TABLE dbo.GUEST_REQUEST;
IF OBJECT_ID(N'dbo.STAY_FACT', N'U') IS NOT NULL DROP TABLE dbo.STAY_FACT;
IF OBJECT_ID(N'dbo.BRIDGE_EMPLOYEE_HIERARCHY', N'U') IS NOT NULL DROP TABLE dbo.BRIDGE_EMPLOYEE_HIERARCHY;
IF OBJECT_ID(N'dbo.EMPLOYEE_SUPERVISOR_STAGE', N'U') IS NOT NULL DROP TABLE dbo.EMPLOYEE_SUPERVISOR_STAGE;

IF OBJECT_ID(N'dbo.STAY_PROFILE', N'U') IS NOT NULL DROP TABLE dbo.STAY_PROFILE;
IF OBJECT_ID(N'dbo.ROOM', N'U') IS NOT NULL DROP TABLE dbo.ROOM;
IF OBJECT_ID(N'dbo.HOTEL_BRANCH', N'U') IS NOT NULL DROP TABLE dbo.HOTEL_BRANCH;
IF OBJECT_ID(N'dbo.EMPLOYEE', N'U') IS NOT NULL DROP TABLE dbo.EMPLOYEE;
IF OBJECT_ID(N'dbo.GUEST', N'U') IS NOT NULL DROP TABLE dbo.GUEST;
IF OBJECT_ID(N'dbo.DATE', N'U') IS NOT NULL DROP TABLE dbo.DATE;
IF OBJECT_ID(N'dbo.TIME', N'U') IS NOT NULL DROP TABLE dbo.TIME;
IF OBJECT_ID(N'dbo.JUNK', N'U') IS NOT NULL DROP TABLE dbo.JUNK;
GO

-- Dimension Tables
CREATE TABLE dbo.STAY_PROFILE (
    Id_StayProfile INT NOT NULL,
    StayID         VARCHAR(15) NOT NULL,
    MealOffer      VARCHAR(20) NOT NULL
);

CREATE TABLE dbo.ROOM (
    Id_Room       INT NOT NULL,
    RoomID        VARCHAR(10) NOT NULL,
    RoomNumber    VARCHAR(10) NOT NULL,
    ApartmentType VARCHAR(20) NOT NULL
);

CREATE TABLE dbo.HOTEL_BRANCH (
    Id_Branch  INT NOT NULL,
    BranchID   INT NOT NULL,
    BranchName VARCHAR(30) NOT NULL,
    City       VARCHAR(30) NOT NULL,
    Address    VARCHAR(50) NOT NULL,
    PostalCode VARCHAR(10) NOT NULL,
    YearOpened INT NOT NULL
);

CREATE TABLE dbo.EMPLOYEE (
    Id_Employee      INT NOT NULL,
    EmployeeID       VARCHAR(11) NOT NULL,
    FirstName        VARCHAR(30) NOT NULL,
    LastName         VARCHAR(40) NOT NULL,
    NameAndSurname   VARCHAR(70) NOT NULL,
    Role             VARCHAR(30) NOT NULL,
    Education        VARCHAR(30) NOT NULL,
    DateOfAcceptance DATE NOT NULL,
    WorkExperience   VARCHAR(30) NOT NULL,
    DateOfBirth      DATE NOT NULL,
    AgeCategory      VARCHAR(20) NOT NULL,
    IsCurrent        BIT NOT NULL,
    ValidFrom        DATE NOT NULL,
    ValidTo          DATE NOT NULL
);

-- Staging table for direct supervisor relation (Column I in hotel_data.csv Sheet 2)
CREATE TABLE dbo.EMPLOYEE_SUPERVISOR_STAGE (
    EmployeeID     VARCHAR(11) NOT NULL,
    BossEmployeeID VARCHAR(11) NULL
);

-- Bridge table built recursively via CTE from EMPLOYEE + EMPLOYEE_SUPERVISOR_STAGE
CREATE TABLE dbo.BRIDGE_EMPLOYEE_HIERARCHY (
    Id_Manager    INT NOT NULL,
    Id_Employee   INT NOT NULL,
    DepthDistance INT NOT NULL,
    IsBottomFlag  BIT NOT NULL,
    IsTopFlag     BIT NOT NULL
);

CREATE TABLE dbo.GUEST (
    Id_Guest         INT NOT NULL,
    GuestID          INT NOT NULL,
    FirstName        VARCHAR(30) NOT NULL,
    LastName         VARCHAR(40) NOT NULL,
    Email            VARCHAR(50) NULL,
    PhoneNumber      VARCHAR(15) NULL,
    DateOfBirth      DATE NOT NULL,
    AgeCategoryGuest VARCHAR(20) NOT NULL,
    IsCurrent        BIT NOT NULL
);

CREATE TABLE dbo.DATE (
    Id_Date     INT NOT NULL,
    Date        DATE NOT NULL,
    Year        INT NOT NULL,
    Month       VARCHAR(10) NOT NULL,
    MonthNo     INT NOT NULL,
    DayOfWeek   VARCHAR(10) NOT NULL,
    DayOfWeekNo INT NOT NULL,
    WorkingDay  VARCHAR(15) NOT NULL,
    Vacation    VARCHAR(20) NOT NULL,
    Holiday     VARCHAR(50) NOT NULL
);

CREATE TABLE dbo.TIME (
    Id_Time   INT NOT NULL,
    Hour      INT NOT NULL,
    TimeOfDay VARCHAR(20) NOT NULL
);

CREATE TABLE dbo.JUNK (
    Id_Junk  INT NOT NULL,
    Category VARCHAR(50) NOT NULL
);

-- Fact Tables
CREATE TABLE dbo.STAY_FACT (
    Id_Stay              INT NOT NULL,
    Id_StayProfile       INT NOT NULL,
    Id_CheckinDate       INT NOT NULL,
    Id_CheckoutDate      INT NOT NULL,
    Id_Guest             INT NOT NULL,
    Id_Room              INT NOT NULL,
    Id_Branch            INT NOT NULL,
    SurveyID             VARCHAR(15) NOT NULL,
    LengthOfStayDays     INT NOT NULL,
    TotalRequestsCount   INT NOT NULL,
    TotalComplaintsCount INT NOT NULL,
    OverallRating        INT NOT NULL,
    StaffRating          INT NOT NULL,
    ResponseRating       INT NOT NULL,
    StayCount            INT NOT NULL
);

CREATE TABLE dbo.GUEST_REQUEST (
    Id_Request               INT NOT NULL,
    Id_StayProfile           INT NOT NULL,
    Id_RequestDate           INT NOT NULL,
    Id_ResolutionDate        INT NOT NULL,
    Id_Time                  INT NOT NULL,
    Id_Room                  INT NOT NULL,
    Id_Employee              INT NOT NULL,
    Id_Branch                INT NOT NULL,
    Id_Junk                  INT NOT NULL,
    RequestID                VARCHAR(15) NOT NULL,
    ResponseTimeMinutes      INT NOT NULL,
    ManagerInterventionCount INT NOT NULL,
    RequestCount             INT NOT NULL
);
GO
