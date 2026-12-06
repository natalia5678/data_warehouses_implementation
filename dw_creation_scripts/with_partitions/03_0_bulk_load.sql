-- This load stores the partitioning columns STAY_FACT.CheckoutDate and
-- GUEST_REQUEST.RequestDate; the partitioned CCIs (01_01_fact_CCI_partitioned.sql) must already exist.
USE MarbleGuestRequestDW;
GO.

SET XACT_ABORT ON;
GO

DROP TABLE IF EXISTS #StageDate, #StageTime, #StageJunk, #StageBranch, #StageRoom, #StageGuest,
                     #StageEmployee, #StageStayProfile, #StageStay, #StageRequest, #Edge;

IF EXISTS (SELECT 1 FROM dbo.[DATE])
   OR EXISTS (SELECT 1 FROM dbo.[TIME])
   OR EXISTS (SELECT 1 FROM dbo.JUNK)
   OR EXISTS (SELECT 1 FROM dbo.HOTEL_BRANCH)
   OR EXISTS (SELECT 1 FROM dbo.ROOM)
   OR EXISTS (SELECT 1 FROM dbo.GUEST)
   OR EXISTS (SELECT 1 FROM dbo.EMPLOYEE)
   OR EXISTS (SELECT 1 FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY)
   OR EXISTS (SELECT 1 FROM dbo.STAY_PROFILE)
   OR EXISTS (SELECT 1 FROM dbo.STAY_FACT)
   OR EXISTS (SELECT 1 FROM dbo.GUEST_REQUEST)
    THROW 50000, 'Target tables must be empty before loading the sample data.', 1;

BEGIN TRY
CREATE TABLE #StageDate (
    [Date] DATE NOT NULL, [Year] SMALLINT NOT NULL, [Month] VARCHAR(10) NOT NULL, MonthNo TINYINT NOT NULL,
    DayOfWeek VARCHAR(10) NOT NULL, DayOfWeekNo TINYINT NOT NULL, WorkingDay VARCHAR(15) NOT NULL,
    Vacation VARCHAR(20) NOT NULL, Holiday VARCHAR(50) NOT NULL
);

CREATE TABLE #StageTime (
    [Hour] TINYINT NOT NULL, TimeOfDay VARCHAR(20) NOT NULL
);

CREATE TABLE #StageJunk (
    Category VARCHAR(50) NOT NULL
);

CREATE TABLE #StageBranch (
    BranchID INT NOT NULL, BranchName VARCHAR(30) NOT NULL, City VARCHAR(30) NOT NULL,
    [Address] VARCHAR(50) NOT NULL, PostalCode VARCHAR(10) NOT NULL, YearOpened SMALLINT NOT NULL
);

-- BranchID (FK_BranchID) is used only to resolve Id_Branch of the facts.
CREATE TABLE #StageRoom (
    RoomID VARCHAR(10) NOT NULL, BranchID INT NOT NULL, RoomNumber VARCHAR(10) NOT NULL, ApartmentType VARCHAR(20) NOT NULL
);

CREATE TABLE #StageGuest (
    GuestID INT NOT NULL, FirstName VARCHAR(30) NOT NULL, LastName VARCHAR(40) NOT NULL,
    Email VARCHAR(50) NULL, PhoneNumber VARCHAR(15) NULL, DateOfBirth DATE NOT NULL,
    AgeCategoryGuest VARCHAR(20) NOT NULL, IsCurrent BIT NOT NULL
);

-- hotel_data.csv Sheet 2 (hotel_employees.csv) joined with EMPLOYEE (employee.bulk), one row per SCD2 version.
-- BossEmployeeID (column I, Boss) is not stored in the dimension; it is used to build BRIDGE_EMPLOYEE_HIERARCHY.
CREATE TABLE #StageEmployee (
    EmployeeID VARCHAR(11) NOT NULL, BossEmployeeID VARCHAR(11) NULL, FirstName VARCHAR(30) NOT NULL,
    LastName VARCHAR(40) NOT NULL, NameAndSurname VARCHAR(70) NOT NULL, [Role] VARCHAR(30) NOT NULL,
    Education VARCHAR(30) NOT NULL, DateOfAcceptance DATE NOT NULL, WorkExperience VARCHAR(30) NOT NULL,
    DateOfBirth DATE NOT NULL, AgeCategory VARCHAR(20) NOT NULL, IsCurrent BIT NOT NULL,
    ValidFrom DATE NOT NULL, ValidTo DATE NOT NULL
);

CREATE TABLE #StageStayProfile (
    StayID VARCHAR(15) NOT NULL, MealOffer VARCHAR(20) NOT NULL
);

CREATE TABLE #StageStay (
    StayID VARCHAR(15) NOT NULL, GuestID INT NOT NULL, RoomID VARCHAR(10) NOT NULL,
    CheckinDate DATETIME2(0) NOT NULL, CheckOutDate DATETIME2(0) NOT NULL, SurveyID VARCHAR(15) NOT NULL,
    OverallRating TINYINT NOT NULL, StaffRating TINYINT NOT NULL, ResponseRating TINYINT NOT NULL
);

CREATE TABLE #StageRequest (
    RequestID VARCHAR(15) NOT NULL, StayID VARCHAR(15) NOT NULL, EmployeeID VARCHAR(11) NOT NULL,
    Category VARCHAR(50) NOT NULL, RequestTime DATETIME2(0) NOT NULL, ResolutionTime DATETIME2(0) NOT NULL,
    ManagerIntervention BIT NOT NULL
);

    BEGIN TRANSACTION;

    BULK INSERT #StageDate        FROM '/dw_data/bulk/DATE.csv'          WITH (FORMAT = 'CSV', FIRSTROW = 2, ROWTERMINATOR = '0x0a', TABLOCK);
    BULK INSERT #StageTime        FROM '/dw_data/bulk/TIME.csv'          WITH (FORMAT = 'CSV', FIRSTROW = 2, ROWTERMINATOR = '0x0a', TABLOCK);
    BULK INSERT #StageJunk        FROM '/dw_data/bulk/JUNK.csv'          WITH (FORMAT = 'CSV', FIRSTROW = 2, ROWTERMINATOR = '0x0a', TABLOCK);
    BULK INSERT #StageBranch      FROM '/dw_data/bulk/HOTEL_BRANCH.csv'  WITH (FORMAT = 'CSV', FIRSTROW = 2, ROWTERMINATOR = '0x0a', TABLOCK);
    BULK INSERT #StageRoom        FROM '/dw_data/bulk/ROOM.csv'          WITH (FORMAT = 'CSV', FIRSTROW = 2, ROWTERMINATOR = '0x0a', TABLOCK);
    BULK INSERT #StageGuest       FROM '/dw_data/bulk/GUEST.csv'         WITH (FORMAT = 'CSV', FIRSTROW = 2, ROWTERMINATOR = '0x0a', TABLOCK);
    BULK INSERT #StageEmployee    FROM '/dw_data/bulk/EMPLOYEE.csv'      WITH (FORMAT = 'CSV', FIRSTROW = 2, ROWTERMINATOR = '0x0a', TABLOCK);
    BULK INSERT #StageStayProfile FROM '/dw_data/bulk/STAY_PROFILE.csv'  WITH (FORMAT = 'CSV', FIRSTROW = 2, ROWTERMINATOR = '0x0a', TABLOCK);
    BULK INSERT #StageStay        FROM '/dw_data/bulk/STAY_FACT.csv'     WITH (FORMAT = 'CSV', FIRSTROW = 2, ROWTERMINATOR = '0x0a', TABLOCK);
    BULK INSERT #StageRequest     FROM '/dw_data/bulk/GUEST_REQUEST.csv' WITH (FORMAT = 'CSV', FIRSTROW = 2, ROWTERMINATOR = '0x0a', TABLOCK);

    INSERT dbo.[DATE] ([Date], [Year], [Month], MonthNo, DayOfWeek, DayOfWeekNo, WorkingDay, Vacation, Holiday)
    SELECT [Date], [Year], [Month], MonthNo, DayOfWeek, DayOfWeekNo, WorkingDay, Vacation, Holiday
    FROM #StageDate
    ORDER BY [Date];

    INSERT dbo.[TIME] ([Hour], TimeOfDay)
    SELECT [Hour], TimeOfDay
    FROM #StageTime
    ORDER BY [Hour];

    INSERT dbo.JUNK (Category)
    SELECT Category
    FROM #StageJunk;

    INSERT dbo.HOTEL_BRANCH (BranchID, BranchName, City, [Address], PostalCode, YearOpened)
    SELECT BranchID, BranchName, City, [Address], PostalCode, YearOpened
    FROM #StageBranch
    ORDER BY BranchID;

    INSERT dbo.ROOM (RoomID, RoomNumber, ApartmentType)
    SELECT RoomID, RoomNumber, ApartmentType
    FROM #StageRoom
    ORDER BY RoomID;

    -- Historical versions first, so the current version of a guest gets the highest surrogate key.
    INSERT dbo.GUEST (GuestID, FirstName, LastName, Email, PhoneNumber, DateOfBirth, AgeCategoryGuest, IsCurrent)
    SELECT GuestID, FirstName, LastName, NULLIF(Email, ''), NULLIF(PhoneNumber, ''), DateOfBirth, AgeCategoryGuest, IsCurrent
    FROM #StageGuest
    ORDER BY GuestID, IsCurrent;

    INSERT dbo.EMPLOYEE (EmployeeID, FirstName, LastName, NameAndSurname, [Role], Education, DateOfAcceptance,
                         WorkExperience, DateOfBirth, AgeCategory, IsCurrent, ValidFrom, ValidTo)
    SELECT EmployeeID, FirstName, LastName, NameAndSurname, [Role], Education, DateOfAcceptance,
           WorkExperience, DateOfBirth, AgeCategory, IsCurrent, ValidFrom, ValidTo
    FROM #StageEmployee
    ORDER BY EmployeeID, ValidFrom;

    INSERT dbo.STAY_PROFILE (StayID, MealOffer)
    SELECT StayID, MealOffer
    FROM #StageStayProfile
    ORDER BY StayID;

    -- ===================== BRIDGE_EMPLOYEE_HIERARCHY =====================

    -- Direct edges between employee versions: an employee version reports to every version of its boss
    -- whose validity period overlaps the employee version's validity period.
    CREATE TABLE #Edge (Id_Manager INT NOT NULL, Id_Employee INT NOT NULL, PRIMARY KEY (Id_Manager, Id_Employee));

    INSERT #Edge (Id_Manager, Id_Employee)
    SELECT DISTINCT boss.Id_Employee, emp.Id_Employee
    FROM #StageEmployee AS stage
    JOIN dbo.EMPLOYEE AS emp
      ON emp.EmployeeID = stage.EmployeeID AND emp.ValidFrom = stage.ValidFrom
    JOIN dbo.EMPLOYEE AS boss
      ON boss.EmployeeID = NULLIF(stage.BossEmployeeID, '')
     AND boss.ValidFrom <= stage.ValidTo
     AND boss.ValidTo >= stage.ValidFrom;

    IF EXISTS (SELECT 1 FROM #StageEmployee AS stage
               WHERE NULLIF(stage.BossEmployeeID, '') IS NOT NULL
                 AND NOT EXISTS (SELECT 1 FROM dbo.EMPLOYEE AS emp
                                 JOIN #Edge AS edge ON edge.Id_Employee = emp.Id_Employee
                                 WHERE emp.EmployeeID = stage.EmployeeID AND emp.ValidFrom = stage.ValidFrom))
        THROW 50001, 'An employee references a boss that does not exist in its validity period.', 1;

    -- Depth 0 for every version (self-reflexive row), then one level deeper per recursion step.
    WITH Closure AS (
        SELECT Id_Employee AS Id_Manager, Id_Employee, CAST(0 AS INT) AS DepthDistance
        FROM dbo.EMPLOYEE
        UNION ALL
        SELECT closure.Id_Manager, edge.Id_Employee, closure.DepthDistance + 1
        FROM Closure AS closure
        JOIN #Edge AS edge ON edge.Id_Manager = closure.Id_Employee
    )
    INSERT dbo.BRIDGE_EMPLOYEE_HIERARCHY (Id_Manager, Id_Employee, DepthDistance, IsBottomFlag, IsTopFlag)
    SELECT closure.Id_Manager,
           closure.Id_Employee,
           closure.DepthDistance,
           CASE WHEN EXISTS (SELECT 1 FROM #Edge AS e WHERE e.Id_Manager = closure.Id_Employee) THEN 0 ELSE 1 END,
           CASE WHEN EXISTS (SELECT 1 FROM #Edge AS e WHERE e.Id_Employee = closure.Id_Manager) THEN 0 ELSE 1 END
    FROM Closure AS closure
    OPTION (MAXRECURSION 32);

    INSERT dbo.STAY_FACT (Id_StayProfile, Id_CheckinDate, Id_CheckoutDate, CheckoutDate, Id_Guest, Id_Room, Id_Branch, SurveyID,
                          LengthOfStayDays, TotalRequestsCount, TotalComplaintsCount,
                          OverallRating, StaffRating, ResponseRating, StayCount)
    SELECT profile.Id_StayProfile, checkinDate.Id_Date, checkoutDate.Id_Date, checkoutDate.[Date], guest.Id_Guest, room.Id_Room, branch.Id_Branch,
           stage.SurveyID,
           DATEDIFF(DAY, stage.CheckinDate, stage.CheckOutDate),
           ISNULL(req.TotalRequestsCount, 0),
           ISNULL(req.TotalComplaintsCount, 0),
           stage.OverallRating, stage.StaffRating, stage.ResponseRating, 1
    FROM #StageStay AS stage
    JOIN dbo.STAY_PROFILE AS profile   ON profile.StayID = stage.StayID
    JOIN dbo.[DATE] AS checkinDate     ON checkinDate.[Date] = CAST(stage.CheckinDate AS DATE)
    JOIN dbo.[DATE] AS checkoutDate    ON checkoutDate.[Date] = CAST(stage.CheckOutDate AS DATE)
    JOIN dbo.GUEST AS guest            ON guest.GuestID = stage.GuestID AND guest.IsCurrent = 1
    JOIN dbo.ROOM AS room              ON room.RoomID = stage.RoomID
    JOIN #StageRoom AS stageRoom       ON stageRoom.RoomID = stage.RoomID
    JOIN dbo.HOTEL_BRANCH AS branch    ON branch.BranchID = stageRoom.BranchID
    OUTER APPLY (
        SELECT COUNT(*) AS TotalRequestsCount,
               SUM(CASE WHEN r.Category IN ('equipment issue', 'loud neighbor complaint', 'bad service complaint', 'other complaint')
                        THEN 1 ELSE 0 END) AS TotalComplaintsCount
        FROM #StageRequest AS r
        WHERE r.StayID = stage.StayID
    ) AS req
    ORDER BY stage.CheckOutDate, stage.StayID;

    IF @@ROWCOUNT <> (SELECT COUNT(*) FROM #StageStay)
        THROW 50002, 'Some stays could not be matched with their dimension rows.', 1;

    INSERT dbo.GUEST_REQUEST (Id_StayProfile, Id_RequestDate, RequestDate, Id_ResolutionDate, Id_Time, Id_Room, Id_Employee, Id_Branch,
                              Id_Junk, RequestID, ResponseTimeMinutes, ManagerInterventionCount, RequestCount)
    SELECT profile.Id_StayProfile, requestDate.Id_Date, requestDate.[Date], resolutionDate.Id_Date, requestTime.Id_Time, room.Id_Room,
           employee.Id_Employee, branch.Id_Branch, junk.Id_Junk, stage.RequestID,
           DATEDIFF(MINUTE, stage.RequestTime, stage.ResolutionTime),
           CASE WHEN stage.ManagerIntervention = 1 THEN 1 ELSE 0 END,
           1
    FROM #StageRequest AS stage
    JOIN dbo.STAY_PROFILE AS profile   ON profile.StayID = stage.StayID
    JOIN #StageStay AS stay            ON stay.StayID = stage.StayID
    JOIN dbo.ROOM AS room              ON room.RoomID = stay.RoomID
    JOIN #StageRoom AS stageRoom       ON stageRoom.RoomID = stay.RoomID
    JOIN dbo.HOTEL_BRANCH AS branch    ON branch.BranchID = stageRoom.BranchID
    JOIN dbo.[DATE] AS requestDate     ON requestDate.[Date] = CAST(stage.RequestTime AS DATE)
    JOIN dbo.[DATE] AS resolutionDate  ON resolutionDate.[Date] = CAST(stage.ResolutionTime AS DATE)
    JOIN dbo.[TIME] AS requestTime     ON requestTime.[Hour] = DATEPART(HOUR, stage.RequestTime)
    JOIN dbo.JUNK AS junk              ON junk.Category = stage.Category
    -- SCD2 check, the employee version valid on the request date.
    JOIN dbo.EMPLOYEE AS employee      ON employee.EmployeeID = stage.EmployeeID
                                      AND CAST(stage.RequestTime AS DATE) BETWEEN employee.ValidFrom AND employee.ValidTo
    ORDER BY stage.RequestTime, stage.RequestID;

    IF @@ROWCOUNT <> (SELECT COUNT(*) FROM #StageRequest)
        THROW 50003, 'Some requests could not be matched with their dimension rows.', 1;

    COMMIT TRANSACTION;

    DROP TABLE IF EXISTS #StageDate, #StageTime, #StageJunk, #StageBranch, #StageRoom, #StageGuest,
                         #StageEmployee, #StageStayProfile, #StageStay, #StageRequest, #Edge;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0
        ROLLBACK TRANSACTION;

    DROP TABLE IF EXISTS #StageDate, #StageTime, #StageJunk, #StageBranch, #StageRoom, #StageGuest,
                         #StageEmployee, #StageStayProfile, #StageStay, #StageRequest, #Edge;

    THROW;
END CATCH;
GO

SELECT TOP (20) * FROM dbo.[DATE]                    ORDER BY Id_Date;
SELECT TOP (20) * FROM dbo.[TIME]                    ORDER BY Id_Time;
SELECT TOP (20) * FROM dbo.JUNK                      ORDER BY Id_Junk;
SELECT TOP (20) * FROM dbo.HOTEL_BRANCH              ORDER BY Id_Branch;
SELECT TOP (20) * FROM dbo.ROOM                      ORDER BY Id_Room;
SELECT TOP (20) * FROM dbo.GUEST                     ORDER BY Id_Guest;
SELECT TOP (20) * FROM dbo.EMPLOYEE                  ORDER BY Id_Employee;
SELECT TOP (50) * FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY ORDER BY Id_Manager, DepthDistance, Id_Employee;
SELECT TOP (20) * FROM dbo.STAY_PROFILE              ORDER BY Id_StayProfile;
SELECT TOP (20) * FROM dbo.STAY_FACT                 ORDER BY Id_Stay;
SELECT TOP (30) * FROM dbo.GUEST_REQUEST             ORDER BY Id_Request;
GO
