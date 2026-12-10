-- ETL load: BRIDGE_EMPLOYEE_HIERARCHY (relational design §3) - the management hierarchy between EMPLOYEE versions.
-- Same semantics as the Task 4 load (dw_creation_scripts/*/03_bulk_load.sql):
--   * direct edge  : an employee version reports to every version of its boss whose validity overlaps the employee version's
--                    validity (the boss of a version = column Boss of its csv row, the stint with the same DateOfAcceptance);
--   * closure      : recursive CTE over the edges, with a depth-0 self row for every version; DepthDistance = number of levels;
--   * IsTopFlag    = the manager version has no boss (a Head Manager), IsBottomFlag = the employee version has no subordinates.
-- Rule added for the generated data (reported): many employees start (DateOfAcceptance) before their boss's first stint, so an
-- early version can have no overlapping boss version. It is linked to the boss's EARLIEST version - the same "nearest version" rule
-- as the fact load - so every version still reaches a Head Manager.
-- One version has ONE reporting line: load_employee_dimension.sql starts a new version of every subordinate when a manager above it
-- changes position, so the boss versions overlapping one employee version are versions of the same person in the same position
-- (they differ only in WorkExperience) and all its paths lead to the same Head Manager.
-- The same (manager, employee) pair can be reached on two paths (e.g. through two versions of the boss): it is stored once, with
-- the smallest depth.
-- The bridge depends on all EMPLOYEE versions (a new version can change the edges of older ones), so it is rebuilt completely on
-- every run (TRUNCATE + INSERT in one transaction). It needs dbo.temp_CsvEmployee (extract) and the EMPLOYEE load.
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF OBJECT_ID(N'dbo.temp_CsvEmployee', N'U') IS NULL
    THROW 50021, 'dbo.temp_CsvEmployee does not exist - run the step extract first.', 1;

-- the boss of every EMPLOYEE version (from its stint in the csv)
DROP TABLE IF EXISTS #VersionBoss;
SELECT d.Id_Employee, d.EmployeeID, d.ValidFrom, d.ValidTo, c.Boss
INTO #VersionBoss
FROM dbo.EMPLOYEE AS d
LEFT JOIN dbo.temp_CsvEmployee AS c ON c.EmployeeID = d.EmployeeID AND c.DateOfAcceptance = d.DateOfAcceptance;

IF EXISTS (SELECT 1 FROM #VersionBoss AS v
           WHERE NOT EXISTS (SELECT 1 FROM dbo.temp_CsvEmployee AS c
                             WHERE c.EmployeeID = v.EmployeeID AND c.DateOfAcceptance = (SELECT e.DateOfAcceptance FROM dbo.EMPLOYEE AS e
                                                                                         WHERE e.Id_Employee = v.Id_Employee)))
    THROW 50060, 'An EMPLOYEE version has no stint (EmployeeID + date of acceptance) in hotel_employees.csv - load the newest csv (--csv).', 1;
IF EXISTS (SELECT 1 FROM #VersionBoss AS v WHERE v.Boss IS NOT NULL
           AND NOT EXISTS (SELECT 1 FROM dbo.EMPLOYEE AS b WHERE b.EmployeeID = v.Boss))
    THROW 50061, 'A boss of an employee has no version in EMPLOYEE - run the step load_employee first.', 1;

-- ---------------------------------------------------------------- direct edges
DROP TABLE IF EXISTS #Edge;
CREATE TABLE #Edge (Id_Manager INT NOT NULL, Id_Employee INT NOT NULL, Nearest BIT NOT NULL, PRIMARY KEY (Id_Manager, Id_Employee));

INSERT #Edge (Id_Manager, Id_Employee, Nearest)
SELECT DISTINCT b.Id_Employee, v.Id_Employee, 0
FROM #VersionBoss AS v
JOIN dbo.EMPLOYEE AS b ON b.EmployeeID = v.Boss AND b.ValidFrom <= v.ValidTo AND b.ValidTo >= v.ValidFrom;

-- versions with a boss but no overlapping boss version -> the boss's earliest version
INSERT #Edge (Id_Manager, Id_Employee, Nearest)
SELECT f.Id_Employee, v.Id_Employee, 1
FROM #VersionBoss AS v
CROSS APPLY (SELECT TOP (1) b.Id_Employee FROM dbo.EMPLOYEE AS b WHERE b.EmployeeID = v.Boss ORDER BY b.ValidFrom) AS f
WHERE v.Boss IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM #Edge AS e WHERE e.Id_Employee = v.Id_Employee);

DECLARE @n INT;

BEGIN TRY
    BEGIN TRANSACTION;

    TRUNCATE TABLE dbo.BRIDGE_EMPLOYEE_HIERARCHY;

    -- depth 0 for every version (self-reflexive row), then one level deeper per recursion step
    WITH Closure AS (
        SELECT Id_Employee AS Id_Manager, Id_Employee, CAST(0 AS INT) AS DepthDistance
        FROM dbo.EMPLOYEE
        UNION ALL
        SELECT c.Id_Manager, e.Id_Employee, c.DepthDistance + 1
        FROM Closure AS c
        JOIN #Edge AS e ON e.Id_Manager = c.Id_Employee
    ),
    Pair AS (
        SELECT Id_Manager, Id_Employee, MIN(DepthDistance) AS DepthDistance
        FROM Closure
        GROUP BY Id_Manager, Id_Employee
    )
    INSERT dbo.BRIDGE_EMPLOYEE_HIERARCHY WITH (TABLOCK) (Id_Manager, Id_Employee, DepthDistance, IsBottomFlag, IsTopFlag)
    SELECT p.Id_Manager,
           p.Id_Employee,
           p.DepthDistance,
           CASE WHEN EXISTS (SELECT 1 FROM #Edge AS e WHERE e.Id_Manager = p.Id_Employee) THEN 0 ELSE 1 END,
           CASE WHEN EXISTS (SELECT 1 FROM #Edge AS e WHERE e.Id_Employee = p.Id_Manager) THEN 0 ELSE 1 END
    FROM Pair AS p
    ORDER BY p.Id_Manager, p.Id_Employee
    OPTION (MAXRECURSION 32);
    SET @n = @@ROWCOUNT;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

SELECT 'BRIDGE: rows inserted (table rebuilt)' AS Step, @n AS RowsAffected
UNION ALL SELECT 'BRIDGE: direct edges (overlapping validity)', COUNT(*) FROM #Edge WHERE Nearest = 0
UNION ALL SELECT 'BRIDGE: direct edges to the boss''s earliest version (no overlapping boss version)', COUNT(*) FROM #Edge WHERE Nearest = 1
UNION ALL SELECT 'BRIDGE: top manager versions (no boss)', COUNT(DISTINCT Id_Manager) FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY WHERE IsTopFlag = 1
UNION ALL SELECT 'BRIDGE: maximum depth', MAX(DepthDistance) FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY
UNION ALL SELECT 'BRIDGE: versions that reach no top manager (must be 0)', COUNT(*)
          FROM dbo.EMPLOYEE AS d
          WHERE NOT EXISTS (SELECT 1 FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY AS h WHERE h.Id_Employee = d.Id_Employee AND h.IsTopFlag = 1);
GO
