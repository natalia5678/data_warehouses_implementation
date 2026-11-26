-- ============================================================================
-- Marble Guest Request DW & Semantic Layer - All 11 Analytical Queries
-- Source: Requirements Specification (data_warehouses_hotel-2.pdf) &
--         Semantic Layer Design (data_warehouses_hotel-1.pdf)
-- ============================================================================

USE MarbleGuestRequestDW;
GO

-- Q1: Compare the average response time by request category in the analyzed month
-- relative to previous months.
WITH MonthlyCat AS (
    SELECT
        Category,
        RequestYear,
        RequestMonthNo,
        RequestMonth,
        AVG(CAST(ResponseTimeMinutes AS FLOAT)) AS AvgResponseTimeMinutes
    FROM dbo.FlatTableRequest
    GROUP BY Category, RequestYear, RequestMonthNo, RequestMonth
)
SELECT
    Category,
    RequestYear,
    RequestMonthNo,
    RequestMonth,
    AvgResponseTimeMinutes,
    LAG(AvgResponseTimeMinutes) OVER (PARTITION BY Category ORDER BY RequestYear, RequestMonthNo) AS PrevMonthAvgResponseTimeMinutes
FROM MonthlyCat
ORDER BY RequestYear, RequestMonthNo, Category;

-- Q2: Compare the volume of guest requests on weekends versus weekdays in the current month.
SELECT
    RequestYear,
    RequestMonthNo,
    RequestMonth,
    WorkingRequestDay,
    COUNT(*) AS RequestCount
FROM dbo.FlatTableRequest
WHERE RequestYear = 2026 AND RequestMonthNo = 5
GROUP BY RequestYear, RequestMonthNo, RequestMonth, WorkingRequestDay
ORDER BY WorkingRequestDay;

-- Q3: What is the ratio of requests requiring Head Manager intervention across different apartment types?
SELECT
    ApartmentType,
    SUM(ManagerInterventionCount) AS ManagerInterventionsCount,
    SUM(RequestCount) AS TotalRequestsCount,
    100.0 * SUM(ManagerInterventionCount) / NULLIF(SUM(RequestCount), 0) AS ManagerInterventionRatioPct
FROM dbo.FlatTableRequest
GROUP BY ApartmentType
ORDER BY ApartmentType;

-- Q4: Compare response times across different hotel branches against opening year
-- in the current and previous month.
WITH MonthlyBranch AS (
    SELECT
        BranchOpeningCategory,
        YearOpened,
        BranchName,
        RequestYear,
        RequestMonthNo,
        RequestMonth,
        AVG(CAST(ResponseTimeMinutes AS FLOAT)) AS AvgResponseTimeMinutes
    FROM dbo.FlatTableRequest
    GROUP BY BranchOpeningCategory, YearOpened, BranchName, RequestYear, RequestMonthNo, RequestMonth
)
SELECT
    BranchOpeningCategory,
    YearOpened,
    BranchName,
    RequestYear,
    RequestMonthNo,
    RequestMonth,
    AvgResponseTimeMinutes,
    LAG(AvgResponseTimeMinutes) OVER (PARTITION BY BranchName ORDER BY RequestYear, RequestMonthNo) AS PrevMonthAvgResponseTimeMinutes
FROM MonthlyBranch
ORDER BY RequestYear, RequestMonthNo, BranchName;

-- Q5: Compare the average request resolution time across different request categories
-- in relation to the employee's experience.
SELECT
    Category,
    Role,
    WorkExperience,
    AVG(CAST(ResponseTimeMinutes AS FLOAT)) AS AvgResolutionTimeMinutes,
    COUNT(*) AS RequestCount
FROM dbo.FlatTableRequest
GROUP BY Category, Role, WorkExperience
ORDER BY Category, Role, WorkExperience;

-- Q6: Compare the average overall rating between Standard, Deluxe, and Superior rooms
-- in the current month.
SELECT
    CheckoutYear,
    CheckoutMonthNo,
    CheckoutMonth,
    ApartmentType,
    AVG(CAST(OverallRating AS FLOAT)) AS AvgOverallRating,
    COUNT(*) AS StaysCount
FROM dbo.FlatTableStay
WHERE CheckoutYear = 2026 AND CheckoutMonthNo = 5
GROUP BY CheckoutYear, CheckoutMonthNo, CheckoutMonth, ApartmentType
ORDER BY ApartmentType;

-- Q7: Compare the satisfaction scores for stays with reported complaints (meaning requests)
-- versus stays without any requests.
SELECT
    StayRequestVolumeCategory,
    AVG(CAST(OverallRating AS FLOAT))  AS AvgOverallRating,
    AVG(CAST(StaffRating AS FLOAT))    AS AvgStaffRating,
    AVG(CAST(ResponseRating AS FLOAT)) AS AvgResponseRating,
    COUNT(*) AS StaysCount
FROM dbo.FlatTableStay
GROUP BY StayRequestVolumeCategory
ORDER BY StayRequestVolumeCategory;

-- Q8: How does the chosen meal offer affect the overall stay rating?
SELECT
    MealOffer,
    AVG(CAST(OverallRating AS FLOAT)) AS AvgOverallRating,
    COUNT(*) AS StaysCount
FROM dbo.FlatTableStay
GROUP BY MealOffer
ORDER BY AvgOverallRating DESC;

-- Q9: What is the average staff rating grouped by the specific staff roles handling the requests?
-- Fanout-safe: deduplicate StayFact grain per StayProfile & Role before averaging StaffRating
WITH StayRoleDedup AS (
    SELECT DISTINCT
        sf.Id_Stay,
        sf.StaffRating,
        gr.Role
    FROM dbo.STAY_FACT sf
    JOIN dbo.GUEST_REQUEST gr
        ON sf.Id_StayProfile = gr.Id_StayProfile
    JOIN dbo.EMPLOYEE e
        ON gr.Id_Employee = e.Id_Employee
)
SELECT
    Role,
    AVG(CAST(StaffRating AS FLOAT)) AS AvgStaffRating
FROM StayRoleDedup
GROUP BY Role
ORDER BY Role;

-- Q10: Compare the average overall satisfaction score across different hotel cities.
SELECT
    City,
    AVG(CAST(OverallRating AS FLOAT)) AS AvgOverallRating,
    COUNT(*) AS StaysCount
FROM dbo.FlatTableStay
GROUP BY City
ORDER BY AvgOverallRating DESC;

-- Q11: Compare the percentage of complaints across hotel branches in regard to the opening year.
SELECT
    BranchOpeningCategory,
    YearOpened,
    BranchName,
    SUM(TotalComplaintsCount) AS TotalComplaintsCount,
    SUM(TotalRequestsCount)   AS TotalRequestsCount,
    100.0 * SUM(TotalComplaintsCount) / NULLIF(SUM(TotalRequestsCount), 0) AS ComplaintPercentage
FROM dbo.FlatTableStay
GROUP BY BranchOpeningCategory, YearOpened, BranchName
ORDER BY YearOpened, BranchName;
GO
