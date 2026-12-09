-- ETL load: the physical flat tables dbo.FLAT_TABLE (stays) and dbo.FLAT_TABLE2 (requests), copies of the views dbo.FlatTable /
-- dbo.FlatTable2 stored with a clustered columnstore index (CCI_FLAT_TABLE / CCI_FLAT_TABLE2, ordered and - on the partitioned
-- layout - partitioned by CheckoutDate / RequestDate).
-- The flat tables are rebuilt completely (TRUNCATE + one ordered INSERT ... SELECT each), because rows loaded earlier can change:
-- the bridge (HotelManager / DepartmentManager of FLAT_TABLE2) is rebuilt on every run and the SCD2 flags move to new versions.
-- Run after the facts are loaded. The views, the tables, their indexes and their descriptions (extended properties) are created by
-- dw_creation_scripts/ (05_*flat_table_view.sql, 06_*flat_table.sql), not by the ETL; this script only reloads the rows.
-- The derived columns (StayRequestVolumeCategory, BranchOpeningCategory, AgeCategoryGuest, WorkExperience, ...) are computed by
-- the views; the month-over-month measures (OverallSatisfactionDeltaMoM, ResponseTimeImprovementMoM) are computed in Cube from
-- the rows of these tables.
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;

IF OBJECT_ID(N'dbo.FlatTable') IS NULL OR OBJECT_ID(N'dbo.FlatTable2') IS NULL
    THROW 50080, 'The view dbo.FlatTable or dbo.FlatTable2 does not exist - create them with dw_creation_scripts/*/05_*flat_table_view.sql first.', 1;
IF OBJECT_ID(N'dbo.FLAT_TABLE') IS NULL OR OBJECT_ID(N'dbo.FLAT_TABLE2') IS NULL
    THROW 50081, 'The table dbo.FLAT_TABLE or dbo.FLAT_TABLE2 does not exist - create them with dw_creation_scripts/*/06_*flat_table.sql first.', 1;

-- ---------------------------------------------------------------- FLAT_TABLE (fact STAY_FACT)
TRUNCATE TABLE dbo.FLAT_TABLE;

INSERT INTO dbo.FLAT_TABLE WITH (TABLOCK) (
    Id_Stay, SurveyID, LengthOfStayDays, TotalRequestsCount, TotalComplaintsCount, OverallRating,
    StaffRating, ResponseRating, StayCount, StayRequestVolumeCategory, StayID, MealOffer,
    RoomID, RoomNumber, ApartmentType, BranchID, BranchName, City,
    [Address], PostalCode, YearOpened, BranchOpeningCategory, GuestID, FirstName,
    LastName, Email, PhoneNumber, DateOfBirth, AgeCategoryGuest, CheckinYear,
    CheckinMonth, CheckinMonthNo, CheckinDate, CheckinDayOfWeek, CheckinDayOfWeekNo, WorkingCheckinDay,
    VacationCheckinDay, HolidayCheckinDay, CheckoutYear, CheckoutMonth, CheckoutMonthNo, CheckoutDate,
    CheckoutDayOfWeek, CheckoutDayOfWeekNo, WorkingCheckoutDay, VacationCheckoutDay, HolidayCheckoutDay
)
SELECT
    Id_Stay, SurveyID, LengthOfStayDays, TotalRequestsCount, TotalComplaintsCount, OverallRating,
    StaffRating, ResponseRating, StayCount, StayRequestVolumeCategory, StayID, MealOffer,
    RoomID, RoomNumber, ApartmentType, BranchID, BranchName, City,
    [Address], PostalCode, YearOpened, BranchOpeningCategory, GuestID, FirstName,
    LastName, Email, PhoneNumber, DateOfBirth, AgeCategoryGuest, CheckinYear,
    CheckinMonth, CheckinMonthNo, CheckinDate, CheckinDayOfWeek, CheckinDayOfWeekNo, WorkingCheckinDay,
    VacationCheckinDay, HolidayCheckinDay, CheckoutYear, CheckoutMonth, CheckoutMonthNo, CheckoutDate,
    CheckoutDayOfWeek, CheckoutDayOfWeekNo, WorkingCheckoutDay, VacationCheckoutDay, HolidayCheckoutDay
FROM dbo.FlatTable
ORDER BY CheckoutDate, StayID;

-- compress the rows that are still in delta rowgroups (a no-op for a table without a columnstore index)
IF EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.FLAT_TABLE') AND name = N'CCI_FLAT_TABLE')
    ALTER INDEX CCI_FLAT_TABLE ON dbo.FLAT_TABLE REORGANIZE WITH (COMPRESS_ALL_ROW_GROUPS = ON);

-- ---------------------------------------------------------------- FLAT_TABLE2 (fact GUEST_REQUEST)
TRUNCATE TABLE dbo.FLAT_TABLE2;

INSERT INTO dbo.FLAT_TABLE2 WITH (TABLOCK) (
    Id_Request, Id_Employee, RequestID, ResponseTimeMinutes, ManagerInterventionCount, RequestCount,
    Category, StayID, MealOffer, EmployeeID, FirstName, LastName,
    NameAndSurname, [Role], Education, DateOfAcceptance, WorkExperience, DateOfBirth,
    AgeCategory, HotelManager, DepartmentManager, RoomID, RoomNumber, ApartmentType,
    BranchID, BranchName, City, [Address], PostalCode, YearOpened,
    BranchOpeningCategory, TimeOfDay, [Hour], RequestYear, RequestMonth, RequestMonthNo,
    RequestDate, RequestDayOfWeek, RequestDayOfWeekNo, WorkingRequestDay, VacationRequestDay, HolidayRequestDay,
    ResolutionYear, ResolutionMonth, ResolutionMonthNo, ResolutionDate, ResolutionDayOfWeek, ResolutionDayOfWeekNo,
    WorkingResolutionDay, VacationResolutionDay, HolidayResolutionDay
)
SELECT
    Id_Request, Id_Employee, RequestID, ResponseTimeMinutes, ManagerInterventionCount, RequestCount,
    Category, StayID, MealOffer, EmployeeID, FirstName, LastName,
    NameAndSurname, [Role], Education, DateOfAcceptance, WorkExperience, DateOfBirth,
    AgeCategory, HotelManager, DepartmentManager, RoomID, RoomNumber, ApartmentType,
    BranchID, BranchName, City, [Address], PostalCode, YearOpened,
    BranchOpeningCategory, TimeOfDay, [Hour], RequestYear, RequestMonth, RequestMonthNo,
    RequestDate, RequestDayOfWeek, RequestDayOfWeekNo, WorkingRequestDay, VacationRequestDay, HolidayRequestDay,
    ResolutionYear, ResolutionMonth, ResolutionMonthNo, ResolutionDate, ResolutionDayOfWeek, ResolutionDayOfWeekNo,
    WorkingResolutionDay, VacationResolutionDay, HolidayResolutionDay
FROM dbo.FlatTable2
ORDER BY RequestDate, RequestID;

IF EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.FLAT_TABLE2') AND name = N'CCI_FLAT_TABLE2')
    ALTER INDEX CCI_FLAT_TABLE2 ON dbo.FLAT_TABLE2 REORGANIZE WITH (COMPRESS_ALL_ROW_GROUPS = ON);

SELECT 'FLAT_TABLE: rows' AS Step, COUNT(*) AS RowsAffected FROM dbo.FLAT_TABLE
UNION ALL SELECT 'FLAT_TABLE2: rows', COUNT(*) FROM dbo.FLAT_TABLE2;
GO
