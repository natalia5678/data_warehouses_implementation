-- Verification: the generated dimensions TIME, DATE and JUNK.
--   * TIME: the 24 hours, Id_Time = Hour (IDENTITY(0,1)), TimeOfDay as in the design
--   * DATE: whole years without gaps, the day-of-week number independent of DATEFIRST, and every day equal to the Task 4 sample
--           bulk/DATE.csv (2023-2025, the same conventions for holidays, vacations and working days)
--   * JUNK: the 12 request categories, every source category present
--   * TIME and JUNK equal the Task 4 samples bulk/TIME.csv and bulk/JUNK.csv
-- The samples are read from /dw_data/bulk (mounted by docker-compose.yml). Output: PASS / FAIL / INFO lines.
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
IF NOT EXISTS (SELECT 1 FROM sys.servers WHERE name = N'MARBLESRC')
    THROW 50020, 'The linked server MARBLESRC does not exist - run the ETL step link_source first.', 1;

DECLARE @R TABLE (Ord INT IDENTITY(1,1), [Check] NVARCHAR(300) NOT NULL, Expected NVARCHAR(100) NULL, Actual NVARCHAR(300) NULL);

DROP TABLE IF EXISTS #SampleDate, #SampleTime, #SampleJunk, #SrcCategory;
CREATE TABLE #SampleDate ([Date] DATE, [Year] SMALLINT, [Month] VARCHAR(10), MonthNo TINYINT, DayOfWeek VARCHAR(10), DayOfWeekNo TINYINT,
                          WorkingDay VARCHAR(15), Vacation VARCHAR(20), Holiday VARCHAR(50));
CREATE TABLE #SampleTime ([Hour] TINYINT, TimeOfDay VARCHAR(20));
CREATE TABLE #SampleJunk (Category VARCHAR(50));
BULK INSERT #SampleDate FROM '/dw_data/bulk/DATE.csv' WITH (FORMAT = 'CSV', FIRSTROW = 2, ROWTERMINATOR = '0x0a');
BULK INSERT #SampleTime FROM '/dw_data/bulk/TIME.csv' WITH (FORMAT = 'CSV', FIRSTROW = 2, ROWTERMINATOR = '0x0a');
BULK INSERT #SampleJunk FROM '/dw_data/bulk/JUNK.csv' WITH (FORMAT = 'CSV', FIRSTROW = 2, ROWTERMINATOR = '0x0a');
SELECT CAST(Category AS VARCHAR(50)) COLLATE DATABASE_DEFAULT AS Category INTO #SrcCategory
FROM OPENQUERY(MARBLESRC, 'SELECT DISTINCT Category FROM MarbleGuestRequest.dbo.REQUEST') AS c;

DECLARE @MinDate DATE, @MaxDate DATE, @Days INT;
SELECT @MinDate = MIN([Date]), @MaxDate = MAX([Date]), @Days = COUNT(*) FROM dbo.[DATE];

-- ---------------------------------------------------------------- TIME
INSERT @R ([Check], Expected, Actual)
SELECT N'TIME rows', N'24', CAST(COUNT(*) AS NVARCHAR(100)) FROM dbo.[TIME]
UNION ALL SELECT N'TIME distinct hours 0-23', N'24', CAST(COUNT(DISTINCT [Hour]) AS NVARCHAR(100)) FROM dbo.[TIME] WHERE [Hour] BETWEEN 0 AND 23
UNION ALL SELECT N'TIME rows with Id_Time <> Hour', N'0', CAST(COUNT(*) AS NVARCHAR(100)) FROM dbo.[TIME] WHERE Id_Time <> [Hour]
UNION ALL SELECT N'TIME rows with a wrong TimeOfDay (Morning 6-11, Afternoon 12-16, Evening 17-21, Night 22-5)', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.[TIME] WHERE TimeOfDay <> CASE WHEN [Hour] BETWEEN 6 AND 11 THEN 'Morning' WHEN [Hour] BETWEEN 12 AND 16 THEN 'Afternoon'
                                        WHEN [Hour] BETWEEN 17 AND 21 THEN 'Evening' ELSE 'Night' END
UNION ALL SELECT N'TIME rows differing from bulk/TIME.csv (both directions)', N'0', CAST(COUNT(*) AS NVARCHAR(100)) FROM (
    (SELECT [Hour], TimeOfDay FROM dbo.[TIME] EXCEPT SELECT [Hour], TimeOfDay FROM #SampleTime)
    UNION ALL (SELECT [Hour], TimeOfDay FROM #SampleTime EXCEPT SELECT [Hour], TimeOfDay FROM dbo.[TIME])) AS x;

-- ---------------------------------------------------------------- DATE
INSERT @R ([Check], Actual) VALUES (N'DATE range', CONCAT(@MinDate, ' .. ', @MaxDate, ', ', @Days, ' days'));
INSERT @R ([Check], Expected, Actual)
SELECT N'DATE days missing inside the range (gaps)', N'0', CAST(DATEDIFF(DAY, @MinDate, @MaxDate) + 1 - COUNT(DISTINCT [Date]) AS NVARCHAR(100)) FROM dbo.[DATE]
UNION ALL SELECT N'DATE duplicated days', N'0', CAST(COUNT(*) - COUNT(DISTINCT [Date]) AS NVARCHAR(100)) FROM dbo.[DATE]
UNION ALL SELECT N'DATE covers whole years (starts on 1 January, ends on 31 December)', N'1',
       CASE WHEN MONTH(@MinDate) = 1 AND DAY(@MinDate) = 1 AND MONTH(@MaxDate) = 12 AND DAY(@MaxDate) = 31 THEN N'1' ELSE N'0' END
UNION ALL SELECT N'DATE rows with wrong Year / MonthNo / DayOfWeekNo (Monday = 1, independent of DATEFIRST)', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.[DATE] WHERE [Year] <> YEAR([Date]) OR MonthNo <> MONTH([Date]) OR DayOfWeekNo <> DATEDIFF(DAY, '19000101', [Date]) % 7 + 1
UNION ALL SELECT N'DATE rows with WorkingDay = working day on a Saturday / Sunday', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.[DATE] WHERE DayOfWeekNo IN (6, 7) AND WorkingDay <> 'weekend'
UNION ALL SELECT N'DATE days compared with bulk/DATE.csv (the common range)', NULL, CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.[DATE] AS d JOIN #SampleDate AS s ON s.[Date] = d.[Date]
UNION ALL SELECT N'DATE days differing from bulk/DATE.csv in any column', N'0', CAST(COUNT(*) AS NVARCHAR(100)) FROM (
    SELECT [Date], [Year], [Month], MonthNo, DayOfWeek, DayOfWeekNo, WorkingDay, Vacation, Holiday FROM dbo.[DATE]
    WHERE [Date] BETWEEN (SELECT MIN([Date]) FROM #SampleDate) AND (SELECT MAX([Date]) FROM #SampleDate)
    EXCEPT SELECT [Date], [Year], [Month], MonthNo, DayOfWeek, DayOfWeekNo, WorkingDay, Vacation, Holiday FROM #SampleDate) AS x
UNION ALL SELECT N'DATE: days of bulk/DATE.csv missing in DATE (the range of the warehouse)', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM #SampleDate AS s WHERE s.[Date] BETWEEN @MinDate AND @MaxDate AND NOT EXISTS (SELECT 1 FROM dbo.[DATE] AS d WHERE d.[Date] = s.[Date]);

-- ---------------------------------------------------------------- JUNK
INSERT @R ([Check], Expected, Actual)
SELECT N'JUNK rows', N'12', CAST(COUNT(*) AS NVARCHAR(100)) FROM dbo.JUNK
UNION ALL SELECT N'JUNK: source request categories missing in JUNK', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM #SrcCategory AS c WHERE NOT EXISTS (SELECT 1 FROM dbo.JUNK AS j WHERE j.Category = c.Category)
UNION ALL SELECT N'JUNK rows differing from bulk/JUNK.csv (both directions)', N'0', CAST(COUNT(*) AS NVARCHAR(100)) FROM (
    (SELECT Category FROM dbo.JUNK EXCEPT SELECT Category FROM #SampleJunk)
    UNION ALL (SELECT Category FROM #SampleJunk EXCEPT SELECT Category FROM dbo.JUNK)) AS x;

SELECT CASE WHEN Expected IS NULL THEN 'INFO' WHEN Expected = Actual THEN 'PASS' ELSE 'FAIL' END + '  ' + [Check] + ': ' + ISNULL(Actual, '')
       + CASE WHEN Expected IS NULL OR Expected = Actual THEN '' ELSE ' (expected ' + Expected + ')' END AS Result
FROM @R ORDER BY Ord;
GO
