USE MarbleGuestRequestDW;
GO

:setvar BulkPath "/var/opt/mssql/bulk"

-- Projection views omitting IDENTITY(1,1) columns so ID-less CSVs bulk-insert cleanly
CREATE OR ALTER VIEW dbo.vw_Load_STAY_PROFILE AS SELECT StayID, MealOffer FROM dbo.STAY_PROFILE;
GO
CREATE OR ALTER VIEW dbo.vw_Load_ROOM AS SELECT RoomID, RoomNumber, ApartmentType FROM dbo.ROOM;
GO
CREATE OR ALTER VIEW dbo.vw_Load_HOTEL_BRANCH AS SELECT BranchID, BranchName, City, [Address], PostalCode, YearOpened FROM dbo.HOTEL_BRANCH;
GO
CREATE OR ALTER VIEW dbo.vw_Load_EMPLOYEE AS SELECT EmployeeID, BossEmployeeID, FirstName, LastName, NameAndSurname, [Role], Education, DateOfAcceptance, WorkExperience, DateOfBirth, AgeCategory, IsCurrent, ValidFrom, ValidTo FROM dbo.EMPLOYEE;
GO
CREATE OR ALTER VIEW dbo.vw_Load_GUEST AS SELECT GuestID, FirstName, LastName, Email, PhoneNumber, DateOfBirth, AgeCategoryGuest, IsCurrent FROM dbo.GUEST;
GO
CREATE OR ALTER VIEW dbo.vw_Load_DATE AS SELECT [Date], [Year], [Month], MonthNo, DayOfWeek, DayOfWeekNo, WorkingDay, Vacation, Holiday FROM dbo.[DATE];
GO
CREATE OR ALTER VIEW dbo.vw_Load_TIME AS SELECT [Hour], TimeOfDay FROM dbo.[TIME];
GO
CREATE OR ALTER VIEW dbo.vw_Load_JUNK AS SELECT Category FROM dbo.JUNK;
GO
CREATE OR ALTER VIEW dbo.vw_Load_STAY_FACT AS SELECT Id_StayProfile, Id_CheckinDate, CheckinDate, Id_CheckoutDate, CheckoutDate, Id_Guest, Id_Room, Id_Branch, SurveyID, LengthOfStayDays, TotalRequestsCount, TotalComplaintsCount, OverallRating, StaffRating, ResponseRating, StayCount FROM dbo.STAY_FACT;
GO
CREATE OR ALTER VIEW dbo.vw_Load_GUEST_REQUEST AS SELECT Id_StayProfile, Id_RequestDate, RequestDate, Id_ResolutionDate, ResolutionDate, Id_Time, Id_Room, Id_Employee, Id_Branch, Id_Junk, RequestID, ResponseTimeMinutes, ManagerInterventionCount, RequestCount FROM dbo.GUEST_REQUEST;
GO

BULK INSERT dbo.vw_Load_HOTEL_BRANCH FROM '$(BulkPath)/HOTEL_BRANCH.csv' WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);
BULK INSERT dbo.vw_Load_ROOM         FROM '$(BulkPath)/ROOM.csv'         WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);
BULK INSERT dbo.vw_Load_GUEST        FROM '$(BulkPath)/GUEST.csv'        WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);
BULK INSERT dbo.vw_Load_EMPLOYEE     FROM '$(BulkPath)/EMPLOYEE.csv'     WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', KEEPNULLS, TABLOCK);
BULK INSERT dbo.vw_Load_STAY_PROFILE FROM '$(BulkPath)/STAY_PROFILE.csv' WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);
BULK INSERT dbo.vw_Load_DATE         FROM '$(BulkPath)/DATE.csv'         WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);
BULK INSERT dbo.vw_Load_TIME         FROM '$(BulkPath)/TIME.csv'         WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);
BULK INSERT dbo.vw_Load_JUNK         FROM '$(BulkPath)/JUNK.csv'         WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);

-- Recursive CTE populating BRIDGE_EMPLOYEE_HIERARCHY using auto-generated Id_Employee keys
TRUNCATE TABLE dbo.BRIDGE_EMPLOYEE_HIERARCHY;

WITH DirectEdges AS (
    SELECT
        mgr.Id_Employee AS Id_Manager,
        emp.Id_Employee AS Id_Employee
    FROM dbo.EMPLOYEE emp
    JOIN dbo.EMPLOYEE mgr
        ON mgr.EmployeeID = emp.BossEmployeeID
       AND mgr.IsCurrent = 1
    WHERE emp.IsCurrent = 1
),
HierarchyCTE AS (
    SELECT
        e.Id_Employee AS Id_Manager,
        e.Id_Employee AS Id_Employee,
        CAST(0 AS TINYINT) AS DepthDistance
    FROM dbo.EMPLOYEE e
    WHERE e.IsCurrent = 1

    UNION ALL

    SELECT
        h.Id_Manager,
        d.Id_Employee,
        CAST(h.DepthDistance + 1 AS TINYINT)
    FROM HierarchyCTE h
    JOIN DirectEdges d
        ON h.Id_Employee = d.Id_Manager
)
INSERT INTO dbo.BRIDGE_EMPLOYEE_HIERARCHY (Id_Manager, Id_Employee, DepthDistance, IsBottomFlag, IsTopFlag)
SELECT
    h.Id_Manager,
    h.Id_Employee,
    h.DepthDistance,
    CASE WHEN NOT EXISTS (SELECT 1 FROM DirectEdges de WHERE de.Id_Manager = h.Id_Employee) THEN CAST(1 AS BIT) ELSE CAST(0 AS BIT) END,
    CASE WHEN NOT EXISTS (SELECT 1 FROM DirectEdges de WHERE de.Id_Employee = h.Id_Manager) THEN CAST(1 AS BIT) ELSE CAST(0 AS BIT) END
FROM HierarchyCTE h
OPTION (MAXRECURSION 32);
GO

BULK INSERT dbo.vw_Load_STAY_FACT    FROM '$(BulkPath)/STAY_FACT.csv'    WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);
BULK INSERT dbo.vw_Load_GUEST_REQUEST FROM '$(BulkPath)/GUEST_REQUEST.csv' WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);
GO
