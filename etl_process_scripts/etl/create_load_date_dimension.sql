-- ETL: dimension DATE (generated prior to the facts, relational design §3 "DATE: generated tuple by tuple based on calendar").
-- Every calendar day from 1 Jan of the earliest to 31 Dec of the latest year of any date the facts of this run will reference:
--   check-in / check-out of the stays CHECKED OUT in FromDate..ToDate (STAY_FACT),
--   request / resolution time of the requests LOGGED in FromDate..ToDate (GUEST_REQUEST)
-- (MarbleGuestRequest read through the linked server MARBLESRC; the filter runs on the source in OPENQUERY).
-- Idempotent: only the missing days are added, in calendar order, so an incremental run extends the calendar when new data reach a
-- new year. Id_Date is an IDENTITY; the facts look the row up by [Date].
--
-- Attributes (relational design, DATE) - the same conventions as the Task 4 sample bulk/DATE.csv:
--   DayOfWeekNo  1 = Monday ... 7 = Sunday, computed independently of SET DATEFIRST / language (1900-01-01 was a Monday)
--   Holiday      only the values allowed by the design: Christmas (25 and 26 Dec), Easter (Sunday and Monday), New Year's Day,
--                Epiphany, Labor Day, Constitution Day, Corpus Christi (Easter + 60), Assumption of Mary, All Saints' Day,
--                Halloween, Independence Day, New Year's Eve, otherwise 'None'. Easter: Gauss/Meeus Gregorian algorithm.
--   WorkingDay   'weekend' for Saturday, Sunday and Polish public holidays (all listed holidays except the observances
--                Halloween and New Year's Eve), otherwise 'working day'
--   Vacation     Polish school holidays: 'winter holiday' from 23 Dec to 6 Jan (Christmas break) and from 15 Jan to the end of
--                February (winter break), 'summer holiday' in July-August, otherwise 'non-holiday'
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF NOT EXISTS (SELECT 1 FROM sys.servers WHERE name = N'MARBLESRC')
    THROW 50020, 'The linked server MARBLESRC does not exist - run the step link_source (create_link_to_data_source.sql) first.', 1;

DECLARE @From DATE, @To DATE;
SELECT @From = DATEFROMPARTS(YEAR(MIN(d.D)), 1, 1),
       @To   = DATEFROMPARTS(YEAR(MAX(d.D)), 12, 31)
FROM OPENQUERY(MARBLESRC, '
    SELECT CAST(CheckinDate AS DATE) AS D FROM MarbleGuestRequest.dbo.STAY
    WHERE CAST(CheckOutDate AS DATE) BETWEEN ''$(FromDate)'' AND ''$(ToDate)''
    UNION ALL
    SELECT CAST(CheckOutDate AS DATE) FROM MarbleGuestRequest.dbo.STAY
    WHERE CAST(CheckOutDate AS DATE) BETWEEN ''$(FromDate)'' AND ''$(ToDate)''
    UNION ALL
    SELECT CAST(RequestTime AS DATE) FROM MarbleGuestRequest.dbo.REQUEST
    WHERE CAST(RequestTime AS DATE) BETWEEN ''$(FromDate)'' AND ''$(ToDate)''
    UNION ALL
    SELECT CAST(ResolutionTime AS DATE) FROM MarbleGuestRequest.dbo.REQUEST
    WHERE CAST(RequestTime AS DATE) BETWEEN ''$(FromDate)'' AND ''$(ToDate)'' AND ResolutionTime IS NOT NULL') AS d;

IF @From IS NULL
BEGIN
    SELECT 'no stays / requests in the extracted period - nothing to add' AS DATE_dimension;
    RETURN;
END;

-- ---------------------------------------------------------------- holidays of the years @From..@To
DROP TABLE IF EXISTS #Holiday;
CREATE TABLE #Holiday (HDate DATE NOT NULL PRIMARY KEY, Name VARCHAR(50) NOT NULL, IsPublic BIT NOT NULL);

;WITH Years AS (
    SELECT TOP (YEAR(@To) - YEAR(@From) + 1) YEAR(@From) - 1 + ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) AS Y
    FROM sys.all_objects
),
Easter AS (   -- Easter Sunday (Gregorian calendar, Gauss/Meeus algorithm)
    SELECT y.Y, DATEFROMPARTS(y.Y, s8.mo, s8.da) AS EasterSunday
    FROM Years AS y
    CROSS APPLY (SELECT a = y.Y % 19, b = y.Y / 100, c = y.Y % 100)                                        AS s1
    CROSS APPLY (SELECT d = s1.b / 4, e = s1.b % 4, f = (s1.b + 8) / 25)                                   AS s2
    CROSS APPLY (SELECT g = (s1.b - s2.f + 1) / 3)                                                         AS s3
    CROSS APPLY (SELECT h = (19 * s1.a + s1.b - s2.d - s3.g + 15) % 30)                                    AS s4
    CROSS APPLY (SELECT i = s1.c / 4, k = s1.c % 4)                                                        AS s5
    CROSS APPLY (SELECT l = (32 + 2 * s2.e + 2 * s5.i - s4.h - s5.k) % 7)                                  AS s6
    CROSS APPLY (SELECT m = (s1.a + 11 * s4.h + 22 * s6.l) / 451)                                          AS s7
    CROSS APPLY (SELECT mo = (s4.h + s6.l - 7 * s7.m + 114) / 31, da = (s4.h + s6.l - 7 * s7.m + 114) % 31 + 1) AS s8
)
INSERT #Holiday (HDate, Name, IsPublic)
SELECT DATEFROMPARTS(y.Y, f.M, f.D), f.Name, f.IsPublic
FROM Years AS y
CROSS JOIN (VALUES
    (1,  1, 'New Year''s Day',     1),
    (1,  6, 'Epiphany',            1),
    (5,  1, 'Labor Day',           1),
    (5,  3, 'Constitution Day',    1),
    (8, 15, 'Assumption of Mary',  1),
    (10,31, 'Halloween',           0),
    (11, 1, 'All Saints'' Day',    1),
    (11,11, 'Independence Day',    1),
    (12,25, 'Christmas',           1),
    (12,26, 'Christmas',           1),
    (12,31, 'New Year''s Eve',     0)
) AS f (M, D, Name, IsPublic)
UNION ALL
SELECT DATEADD(DAY, f.Offset, e.EasterSunday), f.Name, 1
FROM Easter AS e
CROSS JOIN (VALUES (0, 'Easter'), (1, 'Easter'), (60, 'Corpus Christi')) AS f (Offset, Name);
-- (the movable dates - 22 Mar..26 Apr and 21 May..24 Jun - never fall on one of the fixed dates, so HDate stays unique)

-- ---------------------------------------------------------------- DATE
DECLARE @DateRows INT;

BEGIN TRY
    BEGIN TRANSACTION;

    ;WITH Days AS (
        SELECT TOP (DATEDIFF(DAY, @From, @To) + 1)
               DATEADD(DAY, ROW_NUMBER() OVER (ORDER BY (SELECT NULL)) - 1, @From) AS D
        FROM sys.all_objects AS a CROSS JOIN sys.all_objects AS b
    )
    INSERT dbo.[DATE] ([Date], [Year], [Month], MonthNo, DayOfWeek, DayOfWeekNo, WorkingDay, Vacation, Holiday)
    SELECT d.D,
           YEAR(d.D),
           CHOOSE(MONTH(d.D), 'January','February','March','April','May','June','July','August','September','October','November','December'),
           MONTH(d.D),
           CHOOSE(w.No, 'Monday','Tuesday','Wednesday','Thursday','Friday','Saturday','Sunday'),
           w.No,
           CASE WHEN w.No >= 6 OR hol.IsPublic = 1 THEN 'weekend' ELSE 'working day' END,
           CASE WHEN (MONTH(d.D) = 12 AND DAY(d.D) >= 23) OR (MONTH(d.D) = 1 AND DAY(d.D) <= 6)
                     OR (MONTH(d.D) = 1 AND DAY(d.D) >= 15) OR MONTH(d.D) = 2 THEN 'winter holiday'
                WHEN MONTH(d.D) IN (7, 8) THEN 'summer holiday'
                ELSE 'non-holiday' END,
           ISNULL(hol.Name, 'None')
    FROM Days AS d
    CROSS APPLY (SELECT DATEDIFF(DAY, '19000101', d.D) % 7 + 1 AS No) AS w
    OUTER APPLY (SELECT h.Name, h.IsPublic FROM #Holiday AS h WHERE h.HDate = d.D) AS hol
    WHERE NOT EXISTS (SELECT 1 FROM dbo.[DATE] AS x WHERE x.[Date] = d.D)
    ORDER BY d.D;
    SET @DateRows = @@ROWCOUNT;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

SELECT @From AS DateFrom, @To AS DateTo, @DateRows AS DateRowsAdded, (SELECT COUNT(*) FROM dbo.[DATE]) AS DateRowsTotal;
GO
