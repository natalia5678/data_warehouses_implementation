-- ETL extract: the external file hotel_data.csv -> temporary tables in MarbleGuestRequestDW.
-- Its two "sheets" are two files (comma separated, header row, LF); N = the version chosen by 02_ETL.py --csv N
-- (1 = as known at the end of 2024, 2 = complete, with the later position changes):
--   Sheet 1 N.hotel_branches.csv  : BranchID, Branch Name, City, Address, Postal code, Year opened          -> dbo.temp_CsvBranch
--   Sheet 2 N.hotel_employees.csv : EmployeeID, FK_BranchID, FirstName, LastName, Role, Education,
--                                 Date of acceptance for work on the current position, Date of birth, Boss  -> dbo.temp_CsvEmployee
-- The rows are kept as text first (temp_*Raw) and converted with TRY_CONVERT, so a malformed value stops the ETL with a clear
-- message instead of a cryptic BULK INSERT error. Both tables are read by several dimension scripts (HOTEL_BRANCH, EMPLOYEE,
-- bridge), so they are dropped only by delete_temporary_tables.sql.
-- The operational database itself is NOT copied: the load scripts read it through the linked server MARBLESRC.
-- Order of runs: the periods and the csv versions must be loaded in time order. Before anything is loaded, the script stops
--   * when the period ends before data already in the warehouse (an older period after a newer one would give the guests
--     the age band of the older date and create wrong GUEST versions), and
--   * when the csv lacks a position stint that EMPLOYEE already holds (an older csv after a newer one).
--
-- sqlcmd variables:  SourceDir   folder with the files as seen by the container (/dw_data/sources)
--                    CsvPart     N, the version of the files
--                    ToDate      the end of the period (yyyy-mm-dd)
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;

DROP TABLE IF EXISTS dbo.temp_CsvBranchRaw, dbo.temp_CsvEmployeeRaw, dbo.temp_CsvBranch, dbo.temp_CsvEmployee;

CREATE TABLE dbo.temp_CsvBranchRaw (
    BranchID VARCHAR(20), BranchName VARCHAR(100), City VARCHAR(100), Address VARCHAR(200), PostalCode VARCHAR(50), YearOpened VARCHAR(20));
CREATE TABLE dbo.temp_CsvEmployeeRaw (
    EmployeeID VARCHAR(50), FK_BranchID VARCHAR(20), FirstName VARCHAR(100), LastName VARCHAR(100), Role VARCHAR(100),
    Education VARCHAR(100), DateOfAcceptance VARCHAR(20), DateOfBirth VARCHAR(20), Boss VARCHAR(50));

BULK INSERT dbo.temp_CsvBranchRaw   FROM '$(SourceDir)/$(CsvPart).hotel_branches.csv'
    WITH (FORMAT = 'CSV', FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '0x0a', TABLOCK);
BULK INSERT dbo.temp_CsvEmployeeRaw FROM '$(SourceDir)/$(CsvPart).hotel_employees.csv'
    WITH (FORMAT = 'CSV', FIRSTROW = 2, FIELDTERMINATOR = ',', ROWTERMINATOR = '0x0a', TABLOCK);

-- typed tables
SELECT TRY_CONVERT(INT, BranchID) AS BranchID, LTRIM(RTRIM(BranchName)) AS BranchName, LTRIM(RTRIM(City)) AS City,
       LTRIM(RTRIM(Address)) AS Address, LTRIM(RTRIM(PostalCode)) AS PostalCode, TRY_CONVERT(INT, YearOpened) AS YearOpened
INTO dbo.temp_CsvBranch
FROM dbo.temp_CsvBranchRaw;

SELECT LTRIM(RTRIM(EmployeeID)) AS EmployeeID, TRY_CONVERT(INT, FK_BranchID) AS FK_BranchID,
       LTRIM(RTRIM(FirstName)) AS FirstName, LTRIM(RTRIM(LastName)) AS LastName, LTRIM(RTRIM(Role)) AS Role,
       LTRIM(RTRIM(Education)) AS Education, TRY_CONVERT(DATE, DateOfAcceptance, 23) AS DateOfAcceptance,
       TRY_CONVERT(DATE, DateOfBirth, 23) AS DateOfBirth, NULLIF(LTRIM(RTRIM(Boss)), '') AS Boss
INTO dbo.temp_CsvEmployee
FROM dbo.temp_CsvEmployeeRaw;

DROP TABLE dbo.temp_CsvBranchRaw, dbo.temp_CsvEmployeeRaw;

-- validation of the file contents (values the warehouse cannot store stop the ETL here)
IF EXISTS (SELECT 1 FROM dbo.temp_CsvBranch WHERE BranchID IS NULL OR YearOpened IS NULL OR BranchName = '')
    THROW 50030, '$(CsvPart).hotel_branches.csv: BranchID / Year opened is not a number or Branch Name is empty.', 1;
IF EXISTS (SELECT BranchID FROM dbo.temp_CsvBranch GROUP BY BranchID HAVING COUNT(*) > 1)
    THROW 50031, '$(CsvPart).hotel_branches.csv: duplicated BranchID.', 1;
IF EXISTS (SELECT 1 FROM dbo.temp_CsvEmployee WHERE EmployeeID IS NULL OR FK_BranchID IS NULL OR DateOfAcceptance IS NULL OR DateOfBirth IS NULL)
    THROW 50032, '$(CsvPart).hotel_employees.csv: EmployeeID / FK_BranchID / a date is missing or malformed (dates must be yyyy-mm-dd).', 1;
IF EXISTS (SELECT 1 FROM dbo.temp_CsvEmployee
           WHERE Role NOT IN ('Receptionist', 'Housekeeper', 'Technician', 'Head Manager', 'Kitchen staff')
              OR Education NOT IN ('Middle school', 'Graduate', 'First degree', 'Second degree'))
    THROW 50033, '$(CsvPart).hotel_employees.csv: Role or Education outside the allowed values.', 1;
IF EXISTS (SELECT 1 FROM dbo.temp_CsvEmployee AS e WHERE NOT EXISTS (SELECT 1 FROM dbo.temp_CsvBranch AS b WHERE b.BranchID = e.FK_BranchID))
    THROW 50034, '$(CsvPart).hotel_employees.csv: FK_BranchID not present in hotel_branches.csv.', 1;
IF EXISTS (SELECT 1 FROM dbo.temp_CsvEmployee AS e
           WHERE e.Boss IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.temp_CsvEmployee AS b WHERE b.EmployeeID = e.Boss))
    THROW 50035, '$(CsvPart).hotel_employees.csv: Boss does not reference an EmployeeID of the file.', 1;

IF EXISTS (SELECT EmployeeID FROM dbo.temp_CsvEmployee GROUP BY EmployeeID, DateOfAcceptance HAVING COUNT(*) > 1)
    THROW 50036, '$(CsvPart).hotel_employees.csv: two rows of one employee with the same date of acceptance (one position stint per date).', 1;

-- order of runs (see the header); on an empty warehouse both checks pass
DECLARE @LoadedUpTo DATE, @Msg NVARCHAR(400);
SELECT @LoadedUpTo = MAX(x.[Date])
FROM (SELECT MAX(d.[Date]) AS [Date] FROM dbo.STAY_FACT AS f JOIN dbo.[DATE] AS d ON d.Id_Date = f.Id_CheckoutDate
      UNION ALL
      SELECT MAX(d.[Date]) FROM dbo.GUEST_REQUEST AS f JOIN dbo.[DATE] AS d ON d.Id_Date = f.Id_RequestDate) AS x;
IF CAST('$(ToDate)' AS DATE) < @LoadedUpTo
BEGIN
    SET @Msg = CONCAT(N'The period ends on $(ToDate), but the warehouse already holds stays and requests up to ', CONVERT(CHAR(10), @LoadedUpTo, 23),
                      N' - load the periods in time order (an older period would create wrong GUEST versions).');
    THROW 50037, @Msg, 1;
END;
IF EXISTS (SELECT 1 FROM dbo.EMPLOYEE AS d
           WHERE NOT EXISTS (SELECT 1 FROM dbo.temp_CsvEmployee AS c WHERE c.EmployeeID = d.EmployeeID AND c.DateOfAcceptance = d.DateOfAcceptance))
    THROW 50038, '$(CsvPart).hotel_employees.csv lacks a position stint that EMPLOYEE already holds - an older csv was chosen; use the newest one (--csv).', 1;

SELECT '$(CsvPart).hotel_branches.csv' AS [File], COUNT(*) AS [Rows] FROM dbo.temp_CsvBranch
UNION ALL
SELECT '$(CsvPart).hotel_employees.csv', COUNT(*) FROM dbo.temp_CsvEmployee;

-- several rows of one employee = history (e.g. a promotion); shown for information
SELECT EmployeeID AS EmployeeWithSeveralRows, COUNT(*) AS [Rows]
FROM dbo.temp_CsvEmployee GROUP BY EmployeeID HAVING COUNT(*) > 1;
GO
