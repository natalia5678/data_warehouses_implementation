-- Verification: the SCD2 dimensions GUEST (IsCurrent only) and EMPLOYEE (ValidFrom / ValidTo / IsCurrent).
--   GUEST:    exactly one current version per GuestID; no version identical to the previous one of the same guest (a version
--             exists only because something changed); the current versions equal the source (MarbleGuestRequest.dbo.GUEST)
--   EMPLOYEE: exactly one current version per EmployeeID, and it is the latest one; the current version is open (ValidTo
--             9999-12-31), the others are closed; consecutive versions neither overlap nor leave a gap; WorkExperience and
--             AgeCategory are those of the version's ValidFrom; NameAndSurname; the names equal the source
--             (MarbleGuestRequest.dbo.EMPLOYEE: Name, Surname)
--   the history of EMP0101 (Receptionist -> Head Manager on 2025-01-02, in 2.hotel_employees.csv) is listed
-- Output: PASS / FAIL / INFO lines.
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
IF NOT EXISTS (SELECT 1 FROM sys.servers WHERE name = N'MARBLESRC')
    THROW 50020, 'The linked server MARBLESRC does not exist - run the ETL step link_source first.', 1;

DECLARE @R TABLE (Ord INT IDENTITY(1,1), [Check] NVARCHAR(300) NOT NULL, Expected NVARCHAR(100) NULL, Actual NVARCHAR(300) NULL);

DROP TABLE IF EXISTS #SrcGuest, #SrcEmployee;
SELECT GuestID, CAST(FirstName AS VARCHAR(30)) COLLATE DATABASE_DEFAULT AS FirstName, CAST(LastName AS VARCHAR(40)) COLLATE DATABASE_DEFAULT AS LastName,
       CAST(Email AS VARCHAR(50)) COLLATE DATABASE_DEFAULT AS Email, CAST(PhoneNumber AS VARCHAR(15)) COLLATE DATABASE_DEFAULT AS PhoneNumber, DateOfBirth
INTO #SrcGuest FROM OPENQUERY(MARBLESRC, 'SELECT GuestID, FirstName, LastName, Email, PhoneNumber, DateOfBirth FROM MarbleGuestRequest.dbo.GUEST') AS g;
SELECT CAST(EmployeeID AS VARCHAR(11)) COLLATE DATABASE_DEFAULT AS EmployeeID, CAST(Name AS VARCHAR(30)) COLLATE DATABASE_DEFAULT AS FirstName,
       CAST(Surname AS VARCHAR(40)) COLLATE DATABASE_DEFAULT AS LastName
INTO #SrcEmployee FROM OPENQUERY(MARBLESRC, 'SELECT EmployeeID, Name, Surname FROM MarbleGuestRequest.dbo.EMPLOYEE') AS e;

-- ---------------------------------------------------------------- GUEST
WITH g AS (SELECT *, LAG(Id_Guest) OVER (PARTITION BY GuestID ORDER BY Id_Guest) AS PrevId FROM dbo.GUEST)
INSERT @R ([Check], Expected, Actual)
SELECT N'GUEST versions (rows) / guests with more than one version', NULL,
       CONCAT((SELECT COUNT(*) FROM dbo.GUEST), ' / ', (SELECT COUNT(*) FROM (SELECT GuestID FROM dbo.GUEST GROUP BY GuestID HAVING COUNT(*) > 1) AS x))
UNION ALL SELECT N'GUEST: guests without exactly one current version', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM (SELECT GuestID FROM dbo.GUEST GROUP BY GuestID HAVING SUM(CAST(IsCurrent AS INT)) <> 1) AS x
UNION ALL SELECT N'GUEST: current version is not the newest version of the guest', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.GUEST AS c WHERE c.IsCurrent = 1 AND EXISTS (SELECT 1 FROM dbo.GUEST AS n WHERE n.GuestID = c.GuestID AND n.Id_Guest > c.Id_Guest)
UNION ALL SELECT N'GUEST: versions identical to the previous version (no tracked attribute changed)', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM g JOIN dbo.GUEST AS p ON p.Id_Guest = g.PrevId
WHERE p.FirstName = g.FirstName AND p.LastName = g.LastName AND ISNULL(p.Email, '') = ISNULL(g.Email, '')
  AND ISNULL(p.PhoneNumber, '') = ISNULL(g.PhoneNumber, '') AND p.DateOfBirth = g.DateOfBirth AND p.AgeCategoryGuest = g.AgeCategoryGuest
UNION ALL SELECT N'GUEST: current versions differing from the source (names, email, phone, date of birth)', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.GUEST AS c JOIN #SrcGuest AS s ON s.GuestID = c.GuestID
WHERE c.IsCurrent = 1 AND (c.FirstName <> s.FirstName OR c.LastName <> s.LastName OR ISNULL(c.Email, '') <> ISNULL(s.Email, '')
                           OR ISNULL(c.PhoneNumber, '') <> ISNULL(s.PhoneNumber, '') OR c.DateOfBirth <> s.DateOfBirth);

-- ---------------------------------------------------------------- EMPLOYEE
WITH e AS (SELECT *, LEAD(ValidFrom) OVER (PARTITION BY EmployeeID ORDER BY ValidFrom) AS NextFrom,
                  ROW_NUMBER() OVER (PARTITION BY EmployeeID ORDER BY ValidFrom DESC) AS RnDesc,
                  DATEDIFF(YEAR, DateOfBirth, ValidFrom)
                  - CASE WHEN DATEADD(YEAR, DATEDIFF(YEAR, DateOfBirth, ValidFrom), DateOfBirth) > ValidFrom THEN 1 ELSE 0 END AS Age
           FROM dbo.EMPLOYEE)
INSERT @R ([Check], Expected, Actual)
SELECT N'EMPLOYEE versions (rows) / employees with more than one version / employees with more than one position', NULL,
       CONCAT((SELECT COUNT(*) FROM dbo.EMPLOYEE), ' / ',
              (SELECT COUNT(*) FROM (SELECT EmployeeID FROM dbo.EMPLOYEE GROUP BY EmployeeID HAVING COUNT(*) > 1) AS x), ' / ',
              (SELECT COUNT(*) FROM (SELECT EmployeeID FROM dbo.EMPLOYEE GROUP BY EmployeeID HAVING COUNT(DISTINCT DateOfAcceptance) > 1) AS x))
UNION ALL SELECT N'EMPLOYEE: employees without exactly one current version', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM (SELECT EmployeeID FROM dbo.EMPLOYEE GROUP BY EmployeeID HAVING SUM(CAST(IsCurrent AS INT)) <> 1) AS x
UNION ALL SELECT N'EMPLOYEE: current flag not on the latest version', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM e WHERE (RnDesc = 1 AND IsCurrent = 0) OR (RnDesc > 1 AND IsCurrent = 1)
UNION ALL SELECT N'EMPLOYEE: current versions not open (ValidTo <> 9999-12-31) or closed versions open', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.EMPLOYEE WHERE (IsCurrent = 1 AND ValidTo <> '9999-12-31') OR (IsCurrent = 0 AND ValidTo = '9999-12-31')
UNION ALL SELECT N'EMPLOYEE: versions with ValidFrom > ValidTo', N'0', CAST(COUNT(*) AS NVARCHAR(100)) FROM dbo.EMPLOYEE WHERE ValidFrom > ValidTo
UNION ALL SELECT N'EMPLOYEE: consecutive versions overlapping or leaving a gap (ValidTo <> next ValidFrom - 1 day)', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM e WHERE NextFrom IS NOT NULL AND DATEADD(DAY, -1, NextFrom) <> ValidTo
UNION ALL SELECT N'EMPLOYEE: WorkExperience not the band of ValidFrom - DateOfAcceptance (1 and 5 years)', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.EMPLOYEE
WHERE WorkExperience <> CASE WHEN ValidFrom < DATEADD(YEAR, 1, DateOfAcceptance) THEN 'up to one year'
                             WHEN ValidFrom < DATEADD(YEAR, 5, DateOfAcceptance) THEN 'between one and five years'
                             ELSE 'more than five years' END
UNION ALL SELECT N'EMPLOYEE: AgeCategory not the age band on ValidFrom', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM e WHERE AgeCategory <> CASE WHEN Age < 18 THEN 'between 15 and 18' WHEN Age < 30 THEN 'from 18 to 30' WHEN Age < 40 THEN 'from 30 to 40'
                                 WHEN Age < 50 THEN 'from 40 to 50' WHEN Age < 60 THEN 'from 50 to 60' ELSE 'more than 60' END
UNION ALL SELECT N'EMPLOYEE: NameAndSurname <> FirstName + space + LastName', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.EMPLOYEE WHERE NameAndSurname <> FirstName + ' ' + LastName
UNION ALL SELECT N'EMPLOYEE: versions whose names differ from the source', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.EMPLOYEE AS d JOIN #SrcEmployee AS s ON s.EmployeeID = d.EmployeeID WHERE d.FirstName <> s.FirstName OR d.LastName <> s.LastName;

-- ---------------------------------------------------------------- history of EMP0101
INSERT @R ([Check], Actual)
SELECT N'EMP0101 version Id_Employee ' + CAST(Id_Employee AS NVARCHAR(10)),
       CONCAT([Role], ', ', WorkExperience, ', accepted ', DateOfAcceptance, ', valid ', ValidFrom, ' .. ', ValidTo, ', IsCurrent ', CAST(IsCurrent AS INT))
FROM dbo.EMPLOYEE WHERE EmployeeID = 'EMP0101' ORDER BY ValidFrom;

SELECT CASE WHEN Expected IS NULL THEN 'INFO' WHEN Expected = Actual THEN 'PASS' ELSE 'FAIL' END + '  ' + [Check] + ': ' + ISNULL(Actual, '')
       + CASE WHEN Expected IS NULL OR Expected = Actual THEN '' ELSE ' (expected ' + Expected + ')' END AS Result
FROM @R ORDER BY Ord;
GO
