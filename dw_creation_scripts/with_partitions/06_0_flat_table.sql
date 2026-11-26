-- Compared with without_partitions, FLAT_TABLE and FLAT_TABLE2 and their ordered CCIs are partitioned monthly
-- on CheckoutDate / RequestDate using PS_MONTHLY_DATE.
USE MarbleGuestRequestDW;
GO

-- Physical ("normal") flat tables loaded from the non-materialized views of 05_flat_table_view.sql.
-- Load pattern (lab 4): load the history, build the ordered clustered columnstore index, then append the
-- increment and REORGANIZE, which compresses only the new delta rowgroups. Rerunning the script recreates the tables.

-- ===================== FLAT_TABLE (Fact 1: stays) =====================

DROP TABLE IF EXISTS dbo.FLAT_TABLE;
GO

CREATE TABLE dbo.FLAT_TABLE (
    Id_Stay                    INT           NOT NULL,
    SurveyID                   VARCHAR(15)   NOT NULL,
    LengthOfStayDays           INT           NOT NULL,
    TotalRequestsCount         INT           NOT NULL,
    TotalComplaintsCount       INT           NOT NULL,
    OverallRating              TINYINT       NOT NULL,
    StaffRating                TINYINT       NOT NULL,
    ResponseRating             TINYINT       NOT NULL,
    StayCount                  TINYINT       NOT NULL,
    StayRequestVolumeCategory  VARCHAR(20)   NOT NULL,
    StayID                     VARCHAR(15)   NOT NULL,
    MealOffer                  VARCHAR(20)   NOT NULL,
    RoomID                     VARCHAR(10)   NOT NULL,
    RoomNumber                 VARCHAR(10)   NOT NULL,
    ApartmentType              VARCHAR(20)   NOT NULL,
    BranchID                   INT           NOT NULL,
    BranchName                 VARCHAR(30)   NOT NULL,
    City                       VARCHAR(30)   NOT NULL,
    [Address]                  VARCHAR(50)   NOT NULL,
    PostalCode                 VARCHAR(10)   NOT NULL,
    YearOpened                 SMALLINT      NOT NULL,
    BranchOpeningCategory      VARCHAR(20)   NOT NULL,
    GuestID                    INT           NOT NULL,
    FirstName                  VARCHAR(30)   NOT NULL,
    LastName                   VARCHAR(40)   NOT NULL,
    Email                      VARCHAR(50)   NULL,
    PhoneNumber                VARCHAR(15)   NULL,
    DateOfBirth                DATE          NOT NULL,
    AgeCategoryGuest           VARCHAR(20)   NOT NULL,
    CheckinYear                SMALLINT      NOT NULL,
    CheckinMonth               VARCHAR(10)   NOT NULL,
    CheckinMonthNo             TINYINT       NOT NULL,
    CheckinDate                DATE          NOT NULL,
    CheckinDayOfWeek           VARCHAR(10)   NOT NULL,
    CheckinDayOfWeekNo         TINYINT       NOT NULL,
    WorkingCheckinDay          VARCHAR(15)   NOT NULL,
    VacationCheckinDay         VARCHAR(20)   NOT NULL,
    HolidayCheckinDay          VARCHAR(50)   NOT NULL,
    CheckoutYear               SMALLINT      NOT NULL,
    CheckoutMonth              VARCHAR(10)   NOT NULL,
    CheckoutMonthNo            TINYINT       NOT NULL,
    CheckoutDate               DATE          NOT NULL,
    CheckoutDayOfWeek          VARCHAR(10)   NOT NULL,
    CheckoutDayOfWeekNo        TINYINT       NOT NULL,
    WorkingCheckoutDay         VARCHAR(15)   NOT NULL,
    VacationCheckoutDay        VARCHAR(20)   NOT NULL,
    HolidayCheckoutDay         VARCHAR(50)   NOT NULL
) ON PS_MONTHLY_DATE (CheckoutDate);
GO

-- Copies the MS_Description properties of dbo.FlatTable to dbo.FLAT_TABLE (dbo.SetDesc from 02_extended_properties.sql).
DECLARE @col SYSNAME, @desc NVARCHAR(3750);
DECLARE desc_cursor CURSOR LOCAL FAST_FORWARD FOR
    SELECT c.name, CAST(ep.value AS NVARCHAR(3750))
    FROM sys.extended_properties AS ep
    LEFT JOIN sys.columns AS c ON c.object_id = ep.major_id AND c.column_id = ep.minor_id
    WHERE ep.class = 1 AND ep.name = N'MS_Description' AND ep.major_id = OBJECT_ID(N'dbo.FlatTable');
OPEN desc_cursor;
FETCH NEXT FROM desc_cursor INTO @col, @desc;
WHILE @@FETCH_STATUS = 0
BEGIN
    IF @col IS NULL
        SET @desc = REPLACE(@desc, N'Semantic layer view', N'Semantic layer table (physical copy of dbo.FlatTable)');
    EXEC dbo.SetDesc N'FLAT_TABLE', @col, @desc;
    FETCH NEXT FROM desc_cursor INTO @col, @desc;
END;
CLOSE desc_cursor;
DEALLOCATE desc_cursor;
GO

-- History: stays checked out before 2025.

INSERT INTO dbo.FLAT_TABLE (
    Id_Stay, SurveyID, LengthOfStayDays, TotalRequestsCount, TotalComplaintsCount, OverallRating,
    StaffRating, ResponseRating, StayCount, StayRequestVolumeCategory, StayID, MealOffer,
    RoomID, RoomNumber, ApartmentType, BranchID, BranchName, City,
    [Address], PostalCode, YearOpened, BranchOpeningCategory, GuestID, FirstName,
    LastName, Email, PhoneNumber, DateOfBirth, AgeCategoryGuest, CheckinYear,
    CheckinMonth, CheckinMonthNo, CheckinDate, CheckinDayOfWeek, CheckinDayOfWeekNo, WorkingCheckinDay,
    VacationCheckinDay, HolidayCheckinDay, CheckoutYear, CheckoutMonth, CheckoutMonthNo, CheckoutDate,
    CheckoutDayOfWeek, CheckoutDayOfWeekNo, WorkingCheckoutDay, VacationCheckoutDay, HolidayCheckoutDay
)
SELECT
    Id_Stay, SurveyID, LengthOfStayDays, TotalRequestsCount, TotalComplaintsCount, OverallRating,
    StaffRating, ResponseRating, StayCount, StayRequestVolumeCategory, StayID, MealOffer,
    RoomID, RoomNumber, ApartmentType, BranchID, BranchName, City,
    [Address], PostalCode, YearOpened, BranchOpeningCategory, GuestID, FirstName,
    LastName, Email, PhoneNumber, DateOfBirth, AgeCategoryGuest, CheckinYear,
    CheckinMonth, CheckinMonthNo, CheckinDate, CheckinDayOfWeek, CheckinDayOfWeekNo, WorkingCheckinDay,
    VacationCheckinDay, HolidayCheckinDay, CheckoutYear, CheckoutMonth, CheckoutMonthNo, CheckoutDate,
    CheckoutDayOfWeek, CheckoutDayOfWeekNo, WorkingCheckoutDay, VacationCheckoutDay, HolidayCheckoutDay
FROM dbo.FlatTable
WHERE CheckoutDate < '2025-01-01';
GO

CREATE CLUSTERED COLUMNSTORE INDEX CCI_FLAT_TABLE
    ON dbo.FLAT_TABLE
    ORDER (CheckoutDate)
    ON PS_MONTHLY_DATE (CheckoutDate);
GO

-- Increment: stays checked out from 2025 on.

INSERT INTO dbo.FLAT_TABLE (
    Id_Stay, SurveyID, LengthOfStayDays, TotalRequestsCount, TotalComplaintsCount, OverallRating,
    StaffRating, ResponseRating, StayCount, StayRequestVolumeCategory, StayID, MealOffer,
    RoomID, RoomNumber, ApartmentType, BranchID, BranchName, City,
    [Address], PostalCode, YearOpened, BranchOpeningCategory, GuestID, FirstName,
    LastName, Email, PhoneNumber, DateOfBirth, AgeCategoryGuest, CheckinYear,
    CheckinMonth, CheckinMonthNo, CheckinDate, CheckinDayOfWeek, CheckinDayOfWeekNo, WorkingCheckinDay,
    VacationCheckinDay, HolidayCheckinDay, CheckoutYear, CheckoutMonth, CheckoutMonthNo, CheckoutDate,
    CheckoutDayOfWeek, CheckoutDayOfWeekNo, WorkingCheckoutDay, VacationCheckoutDay, HolidayCheckoutDay
)
SELECT
    Id_Stay, SurveyID, LengthOfStayDays, TotalRequestsCount, TotalComplaintsCount, OverallRating,
    StaffRating, ResponseRating, StayCount, StayRequestVolumeCategory, StayID, MealOffer,
    RoomID, RoomNumber, ApartmentType, BranchID, BranchName, City,
    [Address], PostalCode, YearOpened, BranchOpeningCategory, GuestID, FirstName,
    LastName, Email, PhoneNumber, DateOfBirth, AgeCategoryGuest, CheckinYear,
    CheckinMonth, CheckinMonthNo, CheckinDate, CheckinDayOfWeek, CheckinDayOfWeekNo, WorkingCheckinDay,
    VacationCheckinDay, HolidayCheckinDay, CheckoutYear, CheckoutMonth, CheckoutMonthNo, CheckoutDate,
    CheckoutDayOfWeek, CheckoutDayOfWeekNo, WorkingCheckoutDay, VacationCheckoutDay, HolidayCheckoutDay
FROM dbo.FlatTable
WHERE CheckoutDate >= '2025-01-01';
GO

ALTER INDEX CCI_FLAT_TABLE ON dbo.FLAT_TABLE REORGANIZE WITH (COMPRESS_ALL_ROW_GROUPS = ON);
GO

-- ===================== FLAT_TABLE2 (Fact 2: guest requests) =====================

DROP TABLE IF EXISTS dbo.FLAT_TABLE2;
GO

CREATE TABLE dbo.FLAT_TABLE2 (
    Id_Request                INT           NOT NULL,
    Id_Employee               INT           NOT NULL,
    RequestID                 VARCHAR(15)   NOT NULL,
    ResponseTimeMinutes       INT           NOT NULL,
    ManagerInterventionCount  TINYINT       NOT NULL,
    RequestCount              TINYINT       NOT NULL,
    Category                  VARCHAR(50)   NOT NULL,
    StayID                    VARCHAR(15)   NOT NULL,
    MealOffer                 VARCHAR(20)   NOT NULL,
    EmployeeID                VARCHAR(11)   NOT NULL,
    FirstName                 VARCHAR(30)   NOT NULL,
    LastName                  VARCHAR(40)   NOT NULL,
    NameAndSurname            VARCHAR(70)   NOT NULL,
    [Role]                    VARCHAR(30)   NOT NULL,
    Education                 VARCHAR(30)   NOT NULL,
    DateOfAcceptance          DATE          NOT NULL,
    WorkExperience            VARCHAR(30)   NOT NULL,
    DateOfBirth               DATE          NOT NULL,
    AgeCategory               VARCHAR(20)   NOT NULL,
    HotelManager              VARCHAR(70)   NULL,
    DepartmentManager         VARCHAR(70)   NULL,
    RoomID                    VARCHAR(10)   NOT NULL,
    RoomNumber                VARCHAR(10)   NOT NULL,
    ApartmentType             VARCHAR(20)   NOT NULL,
    BranchID                  INT           NOT NULL,
    BranchName                VARCHAR(30)   NOT NULL,
    City                      VARCHAR(30)   NOT NULL,
    [Address]                 VARCHAR(50)   NOT NULL,
    PostalCode                VARCHAR(10)   NOT NULL,
    YearOpened                SMALLINT      NOT NULL,
    BranchOpeningCategory     VARCHAR(20)   NOT NULL,
    TimeOfDay                 VARCHAR(20)   NOT NULL,
    [Hour]                    TINYINT       NOT NULL,
    RequestYear               SMALLINT      NOT NULL,
    RequestMonth              VARCHAR(10)   NOT NULL,
    RequestMonthNo            TINYINT       NOT NULL,
    RequestDate               DATE          NOT NULL,
    RequestDayOfWeek          VARCHAR(10)   NOT NULL,
    RequestDayOfWeekNo        TINYINT       NOT NULL,
    WorkingRequestDay         VARCHAR(15)   NOT NULL,
    VacationRequestDay        VARCHAR(20)   NOT NULL,
    HolidayRequestDay         VARCHAR(50)   NOT NULL,
    ResolutionYear            SMALLINT      NOT NULL,
    ResolutionMonth           VARCHAR(10)   NOT NULL,
    ResolutionMonthNo         TINYINT       NOT NULL,
    ResolutionDate            DATE          NOT NULL,
    ResolutionDayOfWeek       VARCHAR(10)   NOT NULL,
    ResolutionDayOfWeekNo     TINYINT       NOT NULL,
    WorkingResolutionDay      VARCHAR(15)   NOT NULL,
    VacationResolutionDay     VARCHAR(20)   NOT NULL,
    HolidayResolutionDay      VARCHAR(50)   NOT NULL
) ON PS_MONTHLY_DATE (RequestDate);
GO

-- Copies the MS_Description properties of dbo.FlatTable2 to dbo.FLAT_TABLE2 (dbo.SetDesc from 02_extended_properties.sql).
DECLARE @col SYSNAME, @desc NVARCHAR(3750);
DECLARE desc_cursor CURSOR LOCAL FAST_FORWARD FOR
    SELECT c.name, CAST(ep.value AS NVARCHAR(3750))
    FROM sys.extended_properties AS ep
    LEFT JOIN sys.columns AS c ON c.object_id = ep.major_id AND c.column_id = ep.minor_id
    WHERE ep.class = 1 AND ep.name = N'MS_Description' AND ep.major_id = OBJECT_ID(N'dbo.FlatTable2');
OPEN desc_cursor;
FETCH NEXT FROM desc_cursor INTO @col, @desc;
WHILE @@FETCH_STATUS = 0
BEGIN
    IF @col IS NULL
        SET @desc = REPLACE(@desc, N'Semantic layer view', N'Semantic layer table (physical copy of dbo.FlatTable2)');
    EXEC dbo.SetDesc N'FLAT_TABLE2', @col, @desc;
    FETCH NEXT FROM desc_cursor INTO @col, @desc;
END;
CLOSE desc_cursor;
DEALLOCATE desc_cursor;
GO

-- History: requests logged before 2025.

INSERT INTO dbo.FLAT_TABLE2 (
    Id_Request, Id_Employee, RequestID, ResponseTimeMinutes, ManagerInterventionCount, RequestCount,
    Category, StayID, MealOffer, EmployeeID, FirstName, LastName,
    NameAndSurname, [Role], Education, DateOfAcceptance, WorkExperience, DateOfBirth,
    AgeCategory, HotelManager, DepartmentManager, RoomID, RoomNumber, ApartmentType,
    BranchID, BranchName, City, [Address], PostalCode, YearOpened,
    BranchOpeningCategory, TimeOfDay, [Hour], RequestYear, RequestMonth, RequestMonthNo,
    RequestDate, RequestDayOfWeek, RequestDayOfWeekNo, WorkingRequestDay, VacationRequestDay, HolidayRequestDay,
    ResolutionYear, ResolutionMonth, ResolutionMonthNo, ResolutionDate, ResolutionDayOfWeek, ResolutionDayOfWeekNo,
    WorkingResolutionDay, VacationResolutionDay, HolidayResolutionDay
)
SELECT
    Id_Request, Id_Employee, RequestID, ResponseTimeMinutes, ManagerInterventionCount, RequestCount,
    Category, StayID, MealOffer, EmployeeID, FirstName, LastName,
    NameAndSurname, [Role], Education, DateOfAcceptance, WorkExperience, DateOfBirth,
    AgeCategory, HotelManager, DepartmentManager, RoomID, RoomNumber, ApartmentType,
    BranchID, BranchName, City, [Address], PostalCode, YearOpened,
    BranchOpeningCategory, TimeOfDay, [Hour], RequestYear, RequestMonth, RequestMonthNo,
    RequestDate, RequestDayOfWeek, RequestDayOfWeekNo, WorkingRequestDay, VacationRequestDay, HolidayRequestDay,
    ResolutionYear, ResolutionMonth, ResolutionMonthNo, ResolutionDate, ResolutionDayOfWeek, ResolutionDayOfWeekNo,
    WorkingResolutionDay, VacationResolutionDay, HolidayResolutionDay
FROM dbo.FlatTable2
WHERE RequestDate < '2025-01-01';
GO

CREATE CLUSTERED COLUMNSTORE INDEX CCI_FLAT_TABLE2
    ON dbo.FLAT_TABLE2
    ORDER (RequestDate)
    ON PS_MONTHLY_DATE (RequestDate);
GO

-- Increment: requests logged from 2025 on.

INSERT INTO dbo.FLAT_TABLE2 (
    Id_Request, Id_Employee, RequestID, ResponseTimeMinutes, ManagerInterventionCount, RequestCount,
    Category, StayID, MealOffer, EmployeeID, FirstName, LastName,
    NameAndSurname, [Role], Education, DateOfAcceptance, WorkExperience, DateOfBirth,
    AgeCategory, HotelManager, DepartmentManager, RoomID, RoomNumber, ApartmentType,
    BranchID, BranchName, City, [Address], PostalCode, YearOpened,
    BranchOpeningCategory, TimeOfDay, [Hour], RequestYear, RequestMonth, RequestMonthNo,
    RequestDate, RequestDayOfWeek, RequestDayOfWeekNo, WorkingRequestDay, VacationRequestDay, HolidayRequestDay,
    ResolutionYear, ResolutionMonth, ResolutionMonthNo, ResolutionDate, ResolutionDayOfWeek, ResolutionDayOfWeekNo,
    WorkingResolutionDay, VacationResolutionDay, HolidayResolutionDay
)
SELECT
    Id_Request, Id_Employee, RequestID, ResponseTimeMinutes, ManagerInterventionCount, RequestCount,
    Category, StayID, MealOffer, EmployeeID, FirstName, LastName,
    NameAndSurname, [Role], Education, DateOfAcceptance, WorkExperience, DateOfBirth,
    AgeCategory, HotelManager, DepartmentManager, RoomID, RoomNumber, ApartmentType,
    BranchID, BranchName, City, [Address], PostalCode, YearOpened,
    BranchOpeningCategory, TimeOfDay, [Hour], RequestYear, RequestMonth, RequestMonthNo,
    RequestDate, RequestDayOfWeek, RequestDayOfWeekNo, WorkingRequestDay, VacationRequestDay, HolidayRequestDay,
    ResolutionYear, ResolutionMonth, ResolutionMonthNo, ResolutionDate, ResolutionDayOfWeek, ResolutionDayOfWeekNo,
    WorkingResolutionDay, VacationResolutionDay, HolidayResolutionDay
FROM dbo.FlatTable2
WHERE RequestDate >= '2025-01-01';
GO

ALTER INDEX CCI_FLAT_TABLE2 ON dbo.FLAT_TABLE2 REORGANIZE WITH (COMPRESS_ALL_ROW_GROUPS = ON);
GO

-- ===================== Test queries =====================

SELECT TOP (20) * FROM dbo.FLAT_TABLE  ORDER BY CheckoutDate, StayID;
SELECT TOP (30) * FROM dbo.FLAT_TABLE2 ORDER BY RequestDate, RequestID;
GO

-- The physical tables must contain exactly the rows of the views.
SELECT (SELECT COUNT(*) FROM dbo.FLAT_TABLE)  AS FlatTableRows,  (SELECT COUNT(*) FROM dbo.FlatTable)  AS FlatTableViewRows,
       (SELECT COUNT(*) FROM dbo.FLAT_TABLE2) AS FlatTable2Rows, (SELECT COUNT(*) FROM dbo.FlatTable2) AS FlatTable2ViewRows;
GO


-- Rows per monthly partition (partition elimination: a filter on one month reads only that month's partition).
SELECT 'FLAT_TABLE' AS TableName, $PARTITION.PF_MONTHLY_DATE(CheckoutDate) AS PartitionNumber,
       DATEFROMPARTS(YEAR(MIN(CheckoutDate)), MONTH(MIN(CheckoutDate)), 1) AS PartitionMonth, COUNT(*) AS RowsInPartition
FROM dbo.FLAT_TABLE
GROUP BY $PARTITION.PF_MONTHLY_DATE(CheckoutDate)
UNION ALL
SELECT 'FLAT_TABLE2', $PARTITION.PF_MONTHLY_DATE(RequestDate),
       DATEFROMPARTS(YEAR(MIN(RequestDate)), MONTH(MIN(RequestDate)), 1), COUNT(*)
FROM dbo.FLAT_TABLE2
GROUP BY $PARTITION.PF_MONTHLY_DATE(RequestDate)
ORDER BY TableName, PartitionNumber;
GO
