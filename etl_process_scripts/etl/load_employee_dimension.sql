-- ETL load: dimension EMPLOYEE - SCD type 2 with ValidFrom / ValidTo / IsCurrent (relational design §3).
--
-- Sources: N.hotel_employees.csv (Sheet 2 of hotel_data.csv, dbo.temp_CsvEmployee from the extract step): EmployeeID, FirstName,
-- LastName, Role, Education, Date of acceptance for work on the current position, Date of birth, Boss. One csv row = one "stint" of
-- an employee on a position; several rows of one EmployeeID = history (EMP0101: Receptionist -> Head Manager on 2025-01-02, only
-- in 2.hotel_employees.csv). MarbleGuestRequest.dbo.EMPLOYEE (through MARBLESRC) holds the same people with the same names: every
-- employee of the source system must be in the csv (the requests point to them); differing names are reported.
--
-- Versions (one row of EMPLOYEE each):
--   * a new stint (new row in the csv)                    -> new version, ValidFrom = its DateOfAcceptance
--   * WorkExperience band change inside a stint           -> new version, ValidFrom = DateOfAcceptance + 1 year / + 5 years
--     (WorkExperience: up to one year | between one and five years | more than five years, measured from DateOfAcceptance;
--      a request thus gets the experience valid on its day through the point-in-time lookup of the fact load)
--   * change of the reporting line above the employee  -> new version, ValidFrom = the day of the change
--     (the boss - or a manager higher up - starts a new stint, i.e. a new position: EMP0101 becomes Head Manager on
--      2025-01-02, so each of its subordinates gets a version from 2025-01-02. Boss is not a column of EMPLOYEE, but it decides
--      the version's place in BRIDGE_EMPLOYEE_HIERARCHY: one version = one path to the top, so the bridge never mixes the
--      line before and after the change. Like john-book's SELLER, whose version includes the boss.)
--   * AgeCategory is computed as of the version's ValidFrom (it does not create versions by itself).
--   ValidTo = next ValidFrom - 1 day; the last version: ValidTo = 9999-12-31 (the default of the column) and IsCurrent = 1,
--   all others IsCurrent = 0. So every employee has exactly one current version and the validity ranges have no gaps or overlaps.
--
-- Incremental behaviour: a version is created once its ValidFrom <= @Ref, where @Ref = the end of the loaded period (ToDate, but
-- not later than the newest date in the source - the "today" of the source system). A later run with a later @Ref (and the newer
-- csv) adds the following versions and closes the previous ones: only ValidTo and IsCurrent of an existing version are updated,
-- versions are never deleted.
-- Data issue of the generated source (reported, not fixed): many DateOfAcceptance values are later than the employee's first
-- requests. Every employee of the csv therefore gets its FIRST version even if it starts after @Ref, and the fact load uses the
-- nearest (earliest) version for requests dated before it - the same "nearest version" rule as the sample project.
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF NOT EXISTS (SELECT 1 FROM sys.servers WHERE name = N'MARBLESRC')
    THROW 50020, 'The linked server MARBLESRC does not exist - run the step link_source (create_link_to_data_source.sql) first.', 1;
IF OBJECT_ID(N'dbo.temp_CsvEmployee', N'U') IS NULL
    THROW 50021, 'dbo.temp_CsvEmployee does not exist - run the step extract first.', 1;

-- ---------------------------------------------------------------- the employees of the source system
DROP TABLE IF EXISTS #SourceEmployee;
SELECT CAST(EmployeeID AS VARCHAR(11)) COLLATE DATABASE_DEFAULT AS EmployeeID,
       CAST(Name AS VARCHAR(30)) COLLATE DATABASE_DEFAULT AS FirstName,
       CAST(Surname AS VARCHAR(40)) COLLATE DATABASE_DEFAULT AS LastName
INTO #SourceEmployee
FROM MARBLESRC.MarbleGuestRequest.dbo.EMPLOYEE;

IF EXISTS (SELECT 1 FROM #SourceEmployee AS s WHERE NOT EXISTS (SELECT 1 FROM dbo.temp_CsvEmployee AS c WHERE c.EmployeeID = s.EmployeeID))
    THROW 50050, 'An employee of MarbleGuestRequest.EMPLOYEE is missing in hotel_employees.csv (its role, education and dates are unknown).', 1;

-- reference date of the run
DECLARE @Ref DATE, @MaxSource DATE, @OpenEnd DATE = '9999-12-31';
SELECT @MaxSource = MaxSource
FROM OPENQUERY(MARBLESRC, 'SELECT CAST(MAX(d) AS DATE) AS MaxSource
                           FROM (SELECT MAX(CheckOutDate) AS d FROM MarbleGuestRequest.dbo.STAY
                                 UNION ALL SELECT MAX(ResolutionTime) FROM MarbleGuestRequest.dbo.REQUEST) AS x');
SET @Ref = CASE WHEN CAST('$(ToDate)' AS DATE) < @MaxSource THEN CAST('$(ToDate)' AS DATE) ELSE @MaxSource END;

-- ---------------------------------------------------------------- stints known at @Ref
DROP TABLE IF EXISTS #Stint, #KnownStint;
SELECT e.EmployeeID, e.FirstName, e.LastName, e.Role, e.Education, e.DateOfAcceptance AS StintStart, e.DateOfBirth, e.Boss,
       ROW_NUMBER() OVER (PARTITION BY e.EmployeeID ORDER BY e.DateOfAcceptance) AS StintNo
INTO #Stint
FROM dbo.temp_CsvEmployee AS e;

-- a later stint is not known yet at @Ref; the first one always is (data issue above). LEAD runs over the known stints only.
SELECT s.EmployeeID, s.FirstName, s.LastName, s.Role, s.Education, s.StintStart, s.DateOfBirth, s.Boss, s.StintNo,
       DATEADD(DAY, -1, LEAD(s.StintStart) OVER (PARTITION BY s.EmployeeID ORDER BY s.StintStart)) AS StintEnd
INTO #KnownStint
FROM #Stint AS s
WHERE s.StintStart <= @Ref OR s.StintNo = 1;

-- ---------------------------------------------------------------- changes of the reporting line
-- A known later stint of an employee (new position, new boss) changes the line of everybody below it. The dates are passed down
-- the hierarchy (boss -> subordinate, through the Boss of the subordinate's stint) until no new date appears; a date counts for
-- a stint only when it falls inside it (after its start, up to its end).
DROP TABLE IF EXISTS #LineChange;
CREATE TABLE #LineChange (EmployeeID VARCHAR(11) NOT NULL, ChangeDate DATE NOT NULL, PRIMARY KEY (EmployeeID, ChangeDate));

INSERT #LineChange (EmployeeID, ChangeDate)
SELECT EmployeeID, StintStart FROM #KnownStint WHERE StintNo > 1;

WHILE 1 = 1
BEGIN
    INSERT #LineChange (EmployeeID, ChangeDate)
    SELECT DISTINCT s.EmployeeID, lc.ChangeDate
    FROM #KnownStint AS s
    JOIN #LineChange AS lc ON lc.EmployeeID = s.Boss
    WHERE lc.ChangeDate > s.StintStart AND (s.StintEnd IS NULL OR lc.ChangeDate <= s.StintEnd)
      AND NOT EXISTS (SELECT 1 FROM #LineChange AS x WHERE x.EmployeeID = s.EmployeeID AND x.ChangeDate = lc.ChangeDate);
    IF @@ROWCOUNT = 0 BREAK;
END;

-- ---------------------------------------------------------------- versions known at @Ref
-- version starts of a stint: its start, the WorkExperience anniversaries (+1 and +5 years) and the line changes inside it
DROP TABLE IF EXISTS #Version;
SELECT st.EmployeeID, st.FirstName, st.LastName, CAST(st.FirstName + ' ' + st.LastName AS VARCHAR(70)) AS NameAndSurname,
       st.Role, st.Education, st.StintStart AS DateOfAcceptance, w.WorkExperience, st.DateOfBirth,
       CASE WHEN a.Age < 18 THEN 'between 15 and 18'
            WHEN a.Age < 30 THEN 'from 18 to 30'
            WHEN a.Age < 40 THEN 'from 30 to 40'
            WHEN a.Age < 50 THEN 'from 40 to 50'
            WHEN a.Age < 60 THEN 'from 50 to 60'
            ELSE 'more than 60' END AS AgeCategory,
       b.ValidFrom, b.LineChange
INTO #Version
FROM #KnownStint AS st
CROSS APPLY (SELECT x.ValidFrom, MIN(x.LineChange) AS LineChange
             FROM (SELECT y.ValidFrom, 0 AS LineChange
                   FROM (VALUES (st.StintStart), (DATEADD(YEAR, 1, st.StintStart)), (DATEADD(YEAR, 5, st.StintStart))) AS y (ValidFrom)
                   UNION ALL
                   SELECT lc.ChangeDate, 1
                   FROM #LineChange AS lc
                   WHERE lc.EmployeeID = st.EmployeeID AND lc.ChangeDate > st.StintStart) AS x
             GROUP BY x.ValidFrom) AS b
CROSS APPLY (SELECT CASE WHEN b.ValidFrom < DATEADD(YEAR, 1, st.StintStart) THEN 'up to one year'
                         WHEN b.ValidFrom < DATEADD(YEAR, 5, st.StintStart) THEN 'between one and five years'
                         ELSE 'more than five years' END AS WorkExperience) AS w
CROSS APPLY (SELECT DATEDIFF(YEAR, st.DateOfBirth, b.ValidFrom)
                    - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, st.DateOfBirth, b.ValidFrom), st.DateOfBirth) > b.ValidFrom THEN 1 ELSE 0 END
                    AS Age) AS a
WHERE (st.StintEnd IS NULL OR b.ValidFrom <= st.StintEnd)              -- the band starts before the stint ends
  AND (b.ValidFrom <= @Ref OR (st.StintNo = 1 AND b.ValidFrom = st.StintStart));   -- known at @Ref (the very first version always)

DECLARE @Inserted INT, @Closed INT, @LastIdBefore INT = (SELECT ISNULL(MAX(Id_Employee), 0) FROM dbo.EMPLOYEE);

BEGIN TRY
    BEGIN TRANSACTION;

    -- new versions (a version is identified by EmployeeID + ValidFrom)
    INSERT dbo.EMPLOYEE (EmployeeID, FirstName, LastName, NameAndSurname, [Role], Education, DateOfAcceptance, WorkExperience,
                         DateOfBirth, AgeCategory, IsCurrent, ValidFrom, ValidTo)
    SELECT v.EmployeeID, v.FirstName, v.LastName, v.NameAndSurname, v.Role, v.Education, v.DateOfAcceptance, v.WorkExperience,
           v.DateOfBirth, v.AgeCategory, 0, v.ValidFrom, @OpenEnd
    FROM #Version AS v
    WHERE NOT EXISTS (SELECT 1 FROM dbo.EMPLOYEE AS d WHERE d.EmployeeID = v.EmployeeID AND d.ValidFrom = v.ValidFrom)
    ORDER BY v.EmployeeID, v.ValidFrom;
    SET @Inserted = @@ROWCOUNT;

    -- validity chain: ValidTo = next ValidFrom - 1 day, the last version is the current one
    ;WITH Chain AS (
        SELECT d.Id_Employee,
               ISNULL(DATEADD(DAY, -1, LEAD(d.ValidFrom) OVER (PARTITION BY d.EmployeeID ORDER BY d.ValidFrom)), @OpenEnd) AS NewValidTo,
               CASE WHEN LEAD(d.ValidFrom) OVER (PARTITION BY d.EmployeeID ORDER BY d.ValidFrom) IS NULL THEN 1 ELSE 0 END AS NewIsCurrent
        FROM dbo.EMPLOYEE AS d
    )
    UPDATE d SET d.ValidTo = c.NewValidTo, d.IsCurrent = c.NewIsCurrent
    FROM dbo.EMPLOYEE AS d
    JOIN Chain AS c ON c.Id_Employee = d.Id_Employee
    WHERE d.ValidTo <> c.NewValidTo OR d.IsCurrent <> c.NewIsCurrent;

    -- versions of earlier runs that were closed (ValidTo / IsCurrent changed) by the new ones
    SELECT @Closed = COUNT(*) FROM dbo.EMPLOYEE AS d
    WHERE d.Id_Employee <= @LastIdBefore AND d.ValidTo <> @OpenEnd AND d.IsCurrent = 0
      AND EXISTS (SELECT 1 FROM dbo.EMPLOYEE AS n WHERE n.EmployeeID = d.EmployeeID AND n.Id_Employee > @LastIdBefore);

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

SELECT 'DIM EMPLOYEE: reference date ' + CONVERT(CHAR(10), @Ref, 23) AS Step, NULL AS RowsAffected
UNION ALL SELECT 'DIM EMPLOYEE: new versions inserted', @Inserted
UNION ALL SELECT 'DIM EMPLOYEE: versions of earlier runs closed by a new version (ValidTo, IsCurrent = 0)', @Closed
-- an existing version whose attributes differ from the csv now (a correction of the source) is reported, not rewritten
UNION ALL SELECT 'DIM EMPLOYEE: versions differing from the csv (not changed)', COUNT(*)
          FROM dbo.EMPLOYEE AS d
          JOIN #Version AS v ON v.EmployeeID = d.EmployeeID AND v.ValidFrom = d.ValidFrom
          WHERE d.[Role] <> v.Role OR d.Education <> v.Education OR d.FirstName <> v.FirstName OR d.LastName <> v.LastName
             OR d.DateOfAcceptance <> v.DateOfAcceptance OR d.DateOfBirth <> v.DateOfBirth
UNION ALL SELECT 'DIM EMPLOYEE: versions not derivable from this csv (an older csv or a later period was loaded before)', COUNT(*)
          FROM dbo.EMPLOYEE AS d
          WHERE NOT EXISTS (SELECT 1 FROM #Version AS v WHERE v.EmployeeID = d.EmployeeID AND v.ValidFrom = d.ValidFrom)
UNION ALL SELECT 'DIM EMPLOYEE: employees whose names differ between MarbleGuestRequest.EMPLOYEE and the csv', COUNT(*)
          FROM #SourceEmployee AS s
          WHERE EXISTS (SELECT 1 FROM dbo.temp_CsvEmployee AS c
                        WHERE c.EmployeeID = s.EmployeeID AND (c.FirstName <> s.FirstName OR c.LastName <> s.LastName))
UNION ALL SELECT 'DIM EMPLOYEE: versions started by a change of the reporting line (of all known versions)', COUNT(*)
          FROM #Version WHERE LineChange = 1
UNION ALL SELECT 'DIM EMPLOYEE: versions in total', COUNT(*) FROM dbo.EMPLOYEE
UNION ALL SELECT 'DIM EMPLOYEE: employees', COUNT(DISTINCT EmployeeID) FROM dbo.EMPLOYEE
UNION ALL SELECT 'DIM EMPLOYEE: current versions', COUNT(*) FROM dbo.EMPLOYEE WHERE IsCurrent = 1;

-- several stints = the history of a position change (shown for information)
SELECT d.EmployeeID, d.[Role], d.WorkExperience, d.ValidFrom, d.ValidTo, d.IsCurrent
FROM dbo.EMPLOYEE AS d
WHERE d.EmployeeID IN (SELECT EmployeeID FROM #KnownStint GROUP BY EmployeeID HAVING COUNT(*) > 1)
ORDER BY d.EmployeeID, d.ValidFrom;
GO
