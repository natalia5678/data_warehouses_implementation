USE MarbleGuestRequestDW;
GO

-- Sample data (for validation only) from the repository folder bulk/, mounted in the container mssql-db at /dw_data/bulk
-- (docker-compose.yml). The CSV files have CRLF line ends (kept by .gitattributes); in BULK INSERT ROWTERMINATOR = '\n' means CRLF.
:setvar BulkPath "/dw_data/bulk"

BULK INSERT dbo.HOTEL_BRANCH
FROM '$(BulkPath)/HOTEL_BRANCH.csv'
WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);

BULK INSERT dbo.ROOM
FROM '$(BulkPath)/ROOM.csv'
WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);

BULK INSERT dbo.GUEST
FROM '$(BulkPath)/GUEST.csv'
WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);

BULK INSERT dbo.EMPLOYEE
FROM '$(BulkPath)/EMPLOYEE.csv'
WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);

BULK INSERT dbo.EMPLOYEE_SUPERVISOR_STAGE
FROM '$(BulkPath)/EMPLOYEE_SUPERVISOR_STAGE.csv'
WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', KEEPNULLS, TABLOCK);

BULK INSERT dbo.STAY_PROFILE
FROM '$(BulkPath)/STAY_PROFILE.csv'
WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);

BULK INSERT dbo.DATE
FROM '$(BulkPath)/DATE.csv'
WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);

BULK INSERT dbo.TIME
FROM '$(BulkPath)/TIME.csv'
WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);

BULK INSERT dbo.JUNK
FROM '$(BulkPath)/JUNK.csv'
WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);

-- ============================================================================
-- RECURSIVE HIERARCHY POPULATION (BRIDGE_EMPLOYEE_HIERARCHY)
-- Traverses active employee-supervisor relationships using a recursive CTE
-- to compute every (Id_Manager, Id_Employee, DepthDistance, IsBottomFlag, IsTopFlag)
-- ============================================================================
TRUNCATE TABLE dbo.BRIDGE_EMPLOYEE_HIERARCHY;

WITH DirectEdges AS (
    SELECT
        mgr.Id_Employee AS Id_Manager,
        emp.Id_Employee AS Id_Employee
    FROM dbo.EMPLOYEE_SUPERVISOR_STAGE stg
    JOIN dbo.EMPLOYEE emp
        ON emp.EmployeeID = stg.EmployeeID AND emp.IsCurrent = 1
    JOIN dbo.EMPLOYEE mgr
        ON mgr.EmployeeID = stg.BossEmployeeID AND mgr.IsCurrent = 1
),
HierarchyCTE AS (
    -- Anchor: self-reflexive row (DepthDistance = 0) for every active employee
    SELECT
        e.Id_Employee AS Id_Manager,
        e.Id_Employee AS Id_Employee,
        0             AS DepthDistance
    FROM dbo.EMPLOYEE e
    WHERE e.IsCurrent = 1

    UNION ALL

    -- Recursive step: traverse downward from manager to indirect subordinates
    SELECT
        h.Id_Manager,
        d.Id_Employee,
        h.DepthDistance + 1
    FROM HierarchyCTE h
    JOIN DirectEdges d
        ON h.Id_Employee = d.Id_Manager
)
INSERT INTO dbo.BRIDGE_EMPLOYEE_HIERARCHY (
    Id_Manager,
    Id_Employee,
    DepthDistance,
    IsBottomFlag,
    IsTopFlag
)
SELECT
    h.Id_Manager,
    h.Id_Employee,
    h.DepthDistance,
    CASE
        WHEN NOT EXISTS (SELECT 1 FROM DirectEdges de WHERE de.Id_Manager = h.Id_Employee)
        THEN CAST(1 AS BIT) ELSE CAST(0 AS BIT)
    END AS IsBottomFlag,
    CASE
        WHEN NOT EXISTS (SELECT 1 FROM DirectEdges de WHERE de.Id_Employee = h.Id_Manager)
        THEN CAST(1 AS BIT) ELSE CAST(0 AS BIT)
    END AS IsTopFlag
FROM HierarchyCTE h
OPTION (MAXRECURSION 32);
GO

-- Load Fact Tables
BULK INSERT dbo.STAY_FACT
FROM '$(BulkPath)/STAY_FACT.csv'
WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);

BULK INSERT dbo.GUEST_REQUEST
FROM '$(BulkPath)/GUEST_REQUEST.csv'
WITH (FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '\n', TABLOCK);
GO
