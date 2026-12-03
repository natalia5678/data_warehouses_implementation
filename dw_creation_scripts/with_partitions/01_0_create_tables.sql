-- This version adds dbo.STAY_FACT.CheckoutDate and dbo.GUEST_REQUEST.RequestDate (DATE)
-- and partitions both fact tables on PS_MONTHLY_DATE (00_prepare_partitions.sql).
IF DB_ID(N'MarbleGuestRequestDW') IS NULL
    CREATE DATABASE MarbleGuestRequestDW;
GO

USE MarbleGuestRequestDW;
GO

CREATE TABLE dbo.STAY_PROFILE (
    Id_StayProfile  INT IDENTITY(1,1) NOT NULL,
    StayID          VARCHAR(15)       NOT NULL,
    MealOffer       VARCHAR(20)       NOT NULL,
    CONSTRAINT CK_STAY_PROFILE_MealOffer CHECK (MealOffer IN ('None','Breakfast Only','Supper Only','Breakfast and Supper'))
);
GO

CREATE TABLE dbo.ROOM (
    Id_Room         INT IDENTITY(1,1) NOT NULL,
    RoomID          VARCHAR(10)       NOT NULL,
    RoomNumber      VARCHAR(10)       NOT NULL,
    ApartmentType   VARCHAR(20)       NOT NULL,
    CONSTRAINT CK_ROOM_ApartmentType CHECK (ApartmentType IN ('Standard','Deluxe','Superior'))
);
GO

CREATE TABLE dbo.HOTEL_BRANCH (
    Id_Branch       INT IDENTITY(1,1) NOT NULL,
    BranchID        INT               NOT NULL,
    BranchName      VARCHAR(30)       NOT NULL,
    City            VARCHAR(30)       NOT NULL,
    [Address]       VARCHAR(50)       NOT NULL,
    PostalCode      VARCHAR(10)       NOT NULL,
    YearOpened      SMALLINT          NOT NULL,
    CONSTRAINT CK_HOTEL_BRANCH_YearOpened CHECK (YearOpened BETWEEN 1800 AND 9999)
);
GO

CREATE TABLE dbo.EMPLOYEE (
    Id_Employee      INT IDENTITY(1,1) NOT NULL,
    EmployeeID       VARCHAR(11)       NOT NULL,
    FirstName        VARCHAR(30)       NOT NULL,
    LastName         VARCHAR(40)       NOT NULL,
    NameAndSurname   VARCHAR(70)       NOT NULL,
    [Role]           VARCHAR(30)       NOT NULL,
    Education        VARCHAR(30)       NOT NULL,
    DateOfAcceptance DATE              NOT NULL,
    WorkExperience   VARCHAR(30)       NOT NULL,
    DateOfBirth      DATE              NOT NULL,
    AgeCategory      VARCHAR(20)       NOT NULL,
    IsCurrent        BIT               NOT NULL CONSTRAINT DF_EMPLOYEE_IsCurrent DEFAULT 1,
    ValidFrom        DATE              NOT NULL,
    ValidTo          DATE              NOT NULL CONSTRAINT DF_EMPLOYEE_ValidTo DEFAULT '9999-12-31',
    CONSTRAINT CK_EMPLOYEE_Role CHECK ([Role] IN ('Receptionist','Housekeeper','Technician','Head Manager','Kitchen staff')),
    CONSTRAINT CK_EMPLOYEE_Education CHECK (Education IN ('Middle school','Graduate','First degree','Second degree')),
    CONSTRAINT CK_EMPLOYEE_WorkExperience CHECK (WorkExperience IN ('up to one year','between one and five years','more than five years')),
    CONSTRAINT CK_EMPLOYEE_AgeCategory CHECK (AgeCategory IN ('between 15 and 18','from 18 to 30','from 30 to 40',
                                                              'from 40 to 50','from 50 to 60','more than 60')),
    CONSTRAINT CK_EMPLOYEE_Validity CHECK (ValidFrom <= ValidTo)
);
GO

CREATE TABLE dbo.BRIDGE_EMPLOYEE_HIERARCHY (
    Id_Manager      INT               NOT NULL,
    Id_Employee     INT               NOT NULL,
    DepthDistance   TINYINT           NOT NULL,
    IsBottomFlag    BIT               NOT NULL,
    IsTopFlag       BIT               NOT NULL,
    CONSTRAINT CK_BRIDGE_DepthDistance CHECK (DepthDistance >= 0),
    CONSTRAINT CK_BRIDGE_SelfRow CHECK ((DepthDistance = 0 AND Id_Manager = Id_Employee) OR (DepthDistance > 0 AND Id_Manager <> Id_Employee))
);
GO

CREATE TABLE dbo.GUEST (
    Id_Guest         INT IDENTITY(1,1) NOT NULL,
    GuestID          INT               NOT NULL,
    FirstName        VARCHAR(30)       NOT NULL,
    LastName         VARCHAR(40)       NOT NULL,
    Email            VARCHAR(50)       NULL,
    PhoneNumber      VARCHAR(15)       NULL,
    DateOfBirth      DATE              NOT NULL,
    AgeCategoryGuest VARCHAR(20)       NOT NULL,
    IsCurrent        BIT               NOT NULL CONSTRAINT DF_GUEST_IsCurrent DEFAULT 1,
    CONSTRAINT CK_GUEST_AgeCategoryGuest CHECK (AgeCategoryGuest IN ('below 15','between 15 and 18','from 18 to 30','from 30 to 40',
                                                                     'from 40 to 50','from 50 to 60','more than 60'))
);
GO

CREATE TABLE dbo.[DATE] (
    Id_Date         INT IDENTITY(1,1) NOT NULL,
    [Date]          DATE              NOT NULL,
    [Year]          SMALLINT          NOT NULL,
    [Month]         VARCHAR(10)       NOT NULL,
    MonthNo         TINYINT           NOT NULL,
    DayOfWeek       VARCHAR(10)       NOT NULL,
    DayOfWeekNo     TINYINT           NOT NULL,
    WorkingDay      VARCHAR(15)       NOT NULL,
    Vacation        VARCHAR(20)       NOT NULL,
    Holiday         VARCHAR(50)       NOT NULL CONSTRAINT DF_DATE_Holiday DEFAULT 'None',
    CONSTRAINT CK_DATE_Year CHECK ([Year] BETWEEN 1000 AND 9999),
    CONSTRAINT CK_DATE_Month CHECK ([Month] IN ('January','February','March','April','May','June',
                                                'July','August','September','October','November','December')),
    CONSTRAINT CK_DATE_MonthNo CHECK (MonthNo BETWEEN 1 AND 12),
    CONSTRAINT CK_DATE_DayOfWeek CHECK (DayOfWeek IN ('Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday')),
    CONSTRAINT CK_DATE_DayOfWeekNo CHECK (DayOfWeekNo BETWEEN 1 AND 7),
    CONSTRAINT CK_DATE_WorkingDay CHECK (WorkingDay IN ('working day','weekend')),
    CONSTRAINT CK_DATE_Vacation CHECK (Vacation IN ('non-holiday','winter holiday','summer holiday')),
    CONSTRAINT CK_DATE_Holiday CHECK (Holiday IN ('Christmas','Easter','New Year''s Day','Epiphany','Labor Day','Constitution Day',
                                                  'Corpus Christi','Assumption of Mary','All Saints'' Day','Halloween',
                                                  'Independence Day','New Year''s Eve','None'))
);
GO

CREATE TABLE dbo.[TIME] (
    Id_Time         INT IDENTITY(0,1) NOT NULL,
    [Hour]          TINYINT           NOT NULL,
    TimeOfDay       VARCHAR(20)       NOT NULL,
    CONSTRAINT CK_TIME_Hour CHECK ([Hour] BETWEEN 0 AND 23),
    CONSTRAINT CK_TIME_TimeOfDay CHECK (TimeOfDay IN ('Morning','Afternoon','Evening','Night'))
);
GO

CREATE TABLE dbo.JUNK (
    Id_Junk         INT IDENTITY(1,1) NOT NULL,
    Category        VARCHAR(50)       NOT NULL,
    CONSTRAINT CK_JUNK_Category CHECK (Category IN ('extra pillows','amenities restock','additional toilet paper',
                                                    'ordering room service','towel exchange','wake-up call',
                                                    'transportation request','equipment issue','ordering a meal to a specific room',
                                                    'loud neighbor complaint','bad service complaint','other complaint'))
);
GO

CREATE TABLE dbo.STAY_FACT (
    Id_Stay              INT IDENTITY(1,1) NOT NULL,
    Id_StayProfile       INT               NOT NULL,
    Id_CheckinDate       INT               NOT NULL,
    Id_CheckoutDate      INT               NOT NULL,
    CheckoutDate         DATE              NOT NULL,  -- partitioning column (copy of the DATE row of Id_CheckoutDate)
    Id_Guest             INT               NOT NULL,
    Id_Room              INT               NOT NULL,
    Id_Branch            INT               NOT NULL,
    SurveyID             VARCHAR(15)       NOT NULL,
    LengthOfStayDays     INT               NOT NULL,
    TotalRequestsCount   INT               NOT NULL,
    TotalComplaintsCount INT               NOT NULL,
    OverallRating        TINYINT           NOT NULL,
    StaffRating          TINYINT           NOT NULL,
    ResponseRating       TINYINT           NOT NULL,
    StayCount            TINYINT           NOT NULL CONSTRAINT DF_STAY_FACT_StayCount DEFAULT 1,
    CONSTRAINT CK_STAY_FACT_LengthOfStayDays CHECK (LengthOfStayDays >= 0),
    CONSTRAINT CK_STAY_FACT_TotalRequestsCount CHECK (TotalRequestsCount >= 0),
    CONSTRAINT CK_STAY_FACT_TotalComplaintsCount CHECK (TotalComplaintsCount BETWEEN 0 AND TotalRequestsCount),
    CONSTRAINT CK_STAY_FACT_OverallRating CHECK (OverallRating BETWEEN 1 AND 10),
    CONSTRAINT CK_STAY_FACT_StaffRating CHECK (StaffRating BETWEEN 1 AND 10),
    CONSTRAINT CK_STAY_FACT_ResponseRating CHECK (ResponseRating BETWEEN 1 AND 10),
    CONSTRAINT CK_STAY_FACT_StayCount CHECK (StayCount = 1)
) ON PS_MONTHLY_DATE (CheckoutDate);
GO

CREATE TABLE dbo.GUEST_REQUEST (
    Id_Request               INT IDENTITY(1,1) NOT NULL,
    Id_StayProfile           INT               NOT NULL,
    Id_RequestDate           INT               NOT NULL,
    RequestDate              DATE              NOT NULL,  -- partitioning column (copy of the DATE row of Id_RequestDate)
    Id_ResolutionDate        INT               NOT NULL,
    Id_Time                  INT               NOT NULL,
    Id_Room                  INT               NOT NULL,
    Id_Employee              INT               NOT NULL,
    Id_Branch                INT               NOT NULL,
    Id_Junk                  INT               NOT NULL,
    RequestID                VARCHAR(15)       NOT NULL,
    ResponseTimeMinutes      INT               NOT NULL,
    ManagerInterventionCount TINYINT           NOT NULL,
    RequestCount             TINYINT           NOT NULL CONSTRAINT DF_GUEST_REQUEST_RequestCount DEFAULT 1,
    CONSTRAINT CK_GUEST_REQUEST_ResponseTimeMinutes CHECK (ResponseTimeMinutes >= 0),
    CONSTRAINT CK_GUEST_REQUEST_ManagerInterventionCount CHECK (ManagerInterventionCount IN (0, 1)),
    CONSTRAINT CK_GUEST_REQUEST_RequestCount CHECK (RequestCount = 1)
) ON PS_MONTHLY_DATE (RequestDate);
GO
