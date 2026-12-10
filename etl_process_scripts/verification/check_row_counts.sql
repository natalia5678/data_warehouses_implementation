-- Verification: row counts of the source (MarbleGuestRequest, read through the linked server MARBLESRC) against the warehouse.
-- Period = sqlcmd variables FromDate / ToDate (03_verify.py --from / --to, default everything), the same rules as the ETL:
--   STAY_FACT     = the stays (with their survey) checked out in the period
--   GUEST_REQUEST = the requests logged in the period
--   STAY_PROFILE  = every stay checked in, checked out or with a request in the period has a profile; no profile of an unknown stay
--   ROOM, HOTEL_BRANCH, GUEST, EMPLOYEE = every row of the source (not tied to the period; GUEST / EMPLOYEE counted by business key)
-- Output: one line per check, PASS / FAIL (expected <> actual) / INFO.
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
IF NOT EXISTS (SELECT 1 FROM sys.servers WHERE name = N'MARBLESRC')
    THROW 50020, 'The linked server MARBLESRC does not exist - run the ETL step link_source first.', 1;

DECLARE @From DATE = '$(FromDate)', @To DATE = '$(ToDate)';
DECLARE @R TABLE (Ord INT IDENTITY(1,1), [Check] NVARCHAR(300) NOT NULL, Expected NVARCHAR(100) NULL, Actual NVARCHAR(300) NULL);

DROP TABLE IF EXISTS #Src, #Stay;
SELECT * INTO #Src FROM OPENQUERY(MARBLESRC, '
    SELECT (SELECT COUNT(*) FROM MarbleGuestRequest.dbo.STAY AS s JOIN MarbleGuestRequest.dbo.SURVEY AS v ON v.FK_StayID = s.StayID
            WHERE CAST(s.CheckOutDate AS DATE) BETWEEN ''$(FromDate)'' AND ''$(ToDate)'') AS Stays,
           (SELECT COUNT(*) FROM MarbleGuestRequest.dbo.REQUEST WHERE CAST(RequestTime AS DATE) BETWEEN ''$(FromDate)'' AND ''$(ToDate)'') AS Requests,
           (SELECT COUNT(*) FROM MarbleGuestRequest.dbo.ROOM) AS Rooms,
           (SELECT COUNT(*) FROM MarbleGuestRequest.dbo.BRANCH) AS Branches,
           (SELECT COUNT(*) FROM MarbleGuestRequest.dbo.GUEST) AS Guests,
           (SELECT COUNT(*) FROM MarbleGuestRequest.dbo.EMPLOYEE) AS Employees') AS s;
-- every stay of the source with the flag "belongs to the period" (checked in / checked out / a request in it)
SELECT CAST(StayID AS VARCHAR(15)) COLLATE DATABASE_DEFAULT AS StayID, InPeriod INTO #Stay FROM OPENQUERY(MARBLESRC, '
    SELECT s.StayID, CASE WHEN CAST(s.CheckinDate AS DATE) BETWEEN ''$(FromDate)'' AND ''$(ToDate)''
                            OR CAST(s.CheckOutDate AS DATE) BETWEEN ''$(FromDate)'' AND ''$(ToDate)''
                            OR EXISTS (SELECT 1 FROM MarbleGuestRequest.dbo.REQUEST AS q WHERE q.FK_StayID = s.StayID
                                       AND CAST(q.RequestTime AS DATE) BETWEEN ''$(FromDate)'' AND ''$(ToDate)'') THEN 1 ELSE 0 END AS InPeriod
    FROM MarbleGuestRequest.dbo.STAY AS s') AS s;

INSERT @R ([Check], Expected, Actual)
SELECT N'STAY_FACT rows = source stays checked out in the period', (SELECT CAST(Stays AS NVARCHAR(100)) FROM #Src),
       CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.STAY_FACT AS f JOIN dbo.[DATE] AS d ON d.Id_Date = f.Id_CheckoutDate WHERE d.[Date] BETWEEN @From AND @To
UNION ALL
SELECT N'GUEST_REQUEST rows = source requests logged in the period', (SELECT CAST(Requests AS NVARCHAR(100)) FROM #Src),
       CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.GUEST_REQUEST AS f JOIN dbo.[DATE] AS d ON d.Id_Date = f.Id_RequestDate WHERE d.[Date] BETWEEN @From AND @To
UNION ALL
SELECT N'STAY_PROFILE: stays of the period without a profile', N'0',
       CAST(COUNT(*) AS NVARCHAR(100)) FROM #Stay AS s
WHERE s.InPeriod = 1 AND NOT EXISTS (SELECT 1 FROM dbo.STAY_PROFILE AS p WHERE p.StayID = s.StayID)
UNION ALL
SELECT N'STAY_PROFILE: profiles of stays unknown in the source', N'0',
       CAST(COUNT(*) AS NVARCHAR(100)) FROM dbo.STAY_PROFILE AS p WHERE NOT EXISTS (SELECT 1 FROM #Stay AS s WHERE s.StayID = p.StayID)
UNION ALL
SELECT N'ROOM rows = source rooms', (SELECT CAST(Rooms AS NVARCHAR(100)) FROM #Src), CAST(COUNT(*) AS NVARCHAR(100)) FROM dbo.ROOM
UNION ALL
SELECT N'HOTEL_BRANCH rows = source branches', (SELECT CAST(Branches AS NVARCHAR(100)) FROM #Src), CAST(COUNT(*) AS NVARCHAR(100)) FROM dbo.HOTEL_BRANCH
UNION ALL
SELECT N'GUEST: distinct GuestID = source guests', (SELECT CAST(Guests AS NVARCHAR(100)) FROM #Src), CAST(COUNT(DISTINCT GuestID) AS NVARCHAR(100)) FROM dbo.GUEST
UNION ALL
SELECT N'EMPLOYEE: distinct EmployeeID = source employees', (SELECT CAST(Employees AS NVARCHAR(100)) FROM #Src),
       CAST(COUNT(DISTINCT EmployeeID) AS NVARCHAR(100)) FROM dbo.EMPLOYEE;

INSERT @R ([Check], Actual)
SELECT N'rows in the warehouse', CONCAT('STAY_FACT ', (SELECT COUNT(*) FROM dbo.STAY_FACT), ', GUEST_REQUEST ', (SELECT COUNT(*) FROM dbo.GUEST_REQUEST),
       ', STAY_PROFILE ', (SELECT COUNT(*) FROM dbo.STAY_PROFILE), ', ROOM ', (SELECT COUNT(*) FROM dbo.ROOM),
       ', HOTEL_BRANCH ', (SELECT COUNT(*) FROM dbo.HOTEL_BRANCH), ', GUEST ', (SELECT COUNT(*) FROM dbo.GUEST),
       ', EMPLOYEE ', (SELECT COUNT(*) FROM dbo.EMPLOYEE), ', BRIDGE_EMPLOYEE_HIERARCHY ', (SELECT COUNT(*) FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY),
       ', DATE ', (SELECT COUNT(*) FROM dbo.[DATE]), ', TIME ', (SELECT COUNT(*) FROM dbo.[TIME]), ', JUNK ', (SELECT COUNT(*) FROM dbo.JUNK));

SELECT CASE WHEN Expected IS NULL THEN 'INFO' WHEN Expected = Actual THEN 'PASS' ELSE 'FAIL' END + '  ' + [Check] + ': ' + ISNULL(Actual, '')
       + CASE WHEN Expected IS NULL OR Expected = Actual THEN '' ELSE ' (expected ' + Expected + ')' END AS Result
FROM @R ORDER BY Ord;
GO
