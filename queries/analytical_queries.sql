-- ============================================================================
-- Marble Guest Request DW - SQL cross-check of the Cube Playground queries (queries/cube_playground/*.json)
-- Run against the flat views (dbo.FlatTable, dbo.FlatTable2); the results must match the Playground results.
-- "Current month" of the sample data = February 2025, "previous month" = January 2025.
-- ============================================================================
USE MarbleGuestRequestDW;
GO

-- ===================== Analytical problem 1: Why are there delays in guest request handling? =====================

-- AP1 Q1: average response time by request category in the analyzed month relative to previous months.
SELECT RequestYear, RequestMonthNo, Category,
       AVG(CAST(ResponseTimeMinutes AS DECIMAL(12,2))) AS AvgResponseTimeMinutes, COUNT(*) AS Requests
FROM dbo.FlatTable2
GROUP BY RequestYear, RequestMonthNo, Category
ORDER BY RequestYear, RequestMonthNo, Category;

-- AP1 Q2: volume of guest requests on weekends versus weekdays in the current month.
SELECT WorkingRequestDay, COUNT(*) AS Requests
FROM dbo.FlatTable2
WHERE RequestDate BETWEEN '2025-02-01' AND '2025-02-28'
GROUP BY WorkingRequestDay;

-- AP1 Q3: ratio of requests requiring Head Manager intervention across apartment types.
SELECT ApartmentType, SUM(ManagerInterventionCount) AS ManagerInterventions, COUNT(*) AS Requests,
       100.0 * SUM(ManagerInterventionCount) / NULLIF(SUM(RequestCount), 0) AS ManagerInterventionRatio
FROM dbo.FlatTable2
GROUP BY ApartmentType
ORDER BY ManagerInterventionRatio DESC;

-- AP1 Q4: response times across hotel branches against the opening year in the current and previous month.
SELECT BranchOpeningCategory, YearOpened, BranchName, RequestYear, RequestMonthNo,
       AVG(CAST(ResponseTimeMinutes AS DECIMAL(12,2))) AS AvgResponseTimeMinutes
FROM dbo.FlatTable2
WHERE RequestDate BETWEEN '2025-01-01' AND '2025-02-28'
GROUP BY BranchOpeningCategory, YearOpened, BranchName, RequestYear, RequestMonthNo
ORDER BY YearOpened, RequestYear, RequestMonthNo;

-- AP1 Q5: average resolution time across request categories in relation to the employee's experience.
SELECT Category, WorkExperience, AVG(CAST(ResponseTimeMinutes AS DECIMAL(12,2))) AS AvgResponseTimeMinutes, COUNT(*) AS Requests
FROM dbo.FlatTable2
GROUP BY Category, WorkExperience
ORDER BY Category, WorkExperience;
GO

-- ===================== Analytical problem 2: What influences the fluctuation of guest satisfaction scores? =====================

-- AP2 Q1: average overall rating of Standard, Deluxe and Superior rooms in the current month (by check-out date).
SELECT ApartmentType, AVG(CAST(OverallRating AS DECIMAL(10,2))) AS AvgOverallRating, COUNT(*) AS Stays
FROM dbo.FlatTable
WHERE CheckoutDate BETWEEN '2025-02-01' AND '2025-02-28'
GROUP BY ApartmentType;

-- AP2 Q2: satisfaction scores of stays with requests versus stays without any requests.
SELECT StayRequestVolumeCategory,
       AVG(CAST(OverallRating AS DECIMAL(10,2)))  AS AvgOverallRating,
       AVG(CAST(StaffRating AS DECIMAL(10,2)))    AS AvgStaffRating,
       AVG(CAST(ResponseRating AS DECIMAL(10,2))) AS AvgResponseRating,
       COUNT(*) AS Stays
FROM dbo.FlatTable
GROUP BY StayRequestVolumeCategory;

-- AP2 Q3: effect of the chosen meal offer on the overall stay rating.
SELECT MealOffer, AVG(CAST(OverallRating AS DECIMAL(10,2))) AS AvgOverallRating, COUNT(*) AS Stays
FROM dbo.FlatTable
GROUP BY MealOffer
ORDER BY AvgOverallRating DESC;

-- AP2 Q4: average staff rating grouped by the roles of the staff handling the requests.
-- Fanout-safe version: each stay is counted once per role (DISTINCT stay x role pairs), which is what Cube does.
SELECT pairs.[Role], AVG(CAST(s.StaffRating AS DECIMAL(10,2))) AS AvgStaffRating, COUNT(*) AS Stays
FROM (SELECT DISTINCT StayID, [Role] FROM dbo.FlatTable2) AS pairs
JOIN dbo.FlatTable AS s ON s.StayID = pairs.StayID
GROUP BY pairs.[Role]
ORDER BY pairs.[Role];

-- AP2 Q5: average overall satisfaction score across hotel cities.
SELECT City, AVG(CAST(OverallRating AS DECIMAL(10,2))) AS AvgOverallRating, COUNT(*) AS Stays
FROM dbo.FlatTable
GROUP BY City
ORDER BY AvgOverallRating DESC;

-- AP2 Q6: percentage of complaints across hotel branches in regard to the opening year.
SELECT BranchOpeningCategory, YearOpened, BranchName,
       100.0 * SUM(TotalComplaintsCount) / NULLIF(SUM(TotalRequestsCount), 0) AS ComplaintPercentage,
       SUM(TotalComplaintsCount) AS Complaints, SUM(TotalRequestsCount) AS Requests
FROM dbo.FlatTable
GROUP BY BranchOpeningCategory, YearOpened, BranchName
ORDER BY YearOpened;
GO

-- ===================== Business objectives =====================

-- KPI 1: OverallSatisfactionDeltaMoM (target: at least +0.1 per month), by check-out month.
WITH m AS (
    SELECT DATEFROMPARTS(CheckoutYear, CheckoutMonthNo, 1) AS MonthStart, AVG(CAST(OverallRating AS DECIMAL(10,2))) AS AvgOverall
    FROM dbo.FlatTable
    GROUP BY CheckoutYear, CheckoutMonthNo
)
SELECT cur.MonthStart, cur.AvgOverall, prev.AvgOverall AS PrevMonthAvgOverall,
       cur.AvgOverall - prev.AvgOverall AS OverallSatisfactionDeltaMoM,
       CASE WHEN prev.AvgOverall IS NULL THEN NULL WHEN cur.AvgOverall - prev.AvgOverall >= 0.1 THEN 1 ELSE 0 END AS TargetMet
FROM m AS cur
LEFT JOIN m AS prev ON prev.MonthStart = DATEADD(MONTH, -1, cur.MonthStart)
ORDER BY cur.MonthStart;

-- KPI 2: ResponseTimeImprovementMoM (target: at least 2% faster than the previous month), by request month.
WITH m AS (
    SELECT DATEFROMPARTS(RequestYear, RequestMonthNo, 1) AS MonthStart, AVG(CAST(ResponseTimeMinutes AS DECIMAL(12,2))) AS AvgResponse
    FROM dbo.FlatTable2
    GROUP BY RequestYear, RequestMonthNo
)
SELECT cur.MonthStart, cur.AvgResponse, prev.AvgResponse AS PrevMonthAvgResponse,
       100.0 * (prev.AvgResponse - cur.AvgResponse) / NULLIF(prev.AvgResponse, 0) AS ResponseTimeImprovementMoM,
       CASE WHEN prev.AvgResponse IS NULL THEN NULL
            WHEN 100.0 * (prev.AvgResponse - cur.AvgResponse) / NULLIF(prev.AvgResponse, 0) >= 2 THEN 1 ELSE 0 END AS TargetMet
FROM m AS cur
LEFT JOIN m AS prev ON prev.MonthStart = DATEADD(MONTH, -1, cur.MonthStart)
ORDER BY cur.MonthStart;
GO

-- ===================== Typical questions (requirements specification 1b) =====================

-- TQ1: average response time on weekends versus weekdays.
SELECT WorkingRequestDay, AVG(CAST(ResponseTimeMinutes AS DECIMAL(12,2))) AS AvgResponseTimeMinutes, COUNT(*) AS Requests
FROM dbo.FlatTable2 GROUP BY WorkingRequestDay;

-- TQ2: most frequent requests or complaints this month.
SELECT Category, COUNT(*) AS Requests
FROM dbo.FlatTable2 WHERE RequestDate BETWEEN '2025-02-01' AND '2025-02-28'
GROUP BY Category ORDER BY Requests DESC, Category;

-- TQ3: branches by average time to resolve a complaint.
SELECT BranchName, AVG(CAST(ResponseTimeMinutes AS DECIMAL(12,2))) AS AvgResponseTimeMinutes, COUNT(*) AS Complaints
FROM dbo.FlatTable2
WHERE Category IN ('equipment issue', 'loud neighbor complaint', 'bad service complaint', 'other complaint')
GROUP BY BranchName ORDER BY AvgResponseTimeMinutes DESC;

-- TQ4: staff members who handled the most requests this quarter.
SELECT TOP (5) EmployeeID, NameAndSurname, [Role], COUNT(*) AS Requests
FROM dbo.FlatTable2 WHERE RequestDate BETWEEN '2025-01-01' AND '2025-03-31'
GROUP BY EmployeeID, NameAndSurname, [Role] ORDER BY Requests DESC, EmployeeID;

-- TQ5: room service deliveries fulfilled during holiday periods.
SELECT COUNT(*) AS RoomServiceDeliveries
FROM dbo.FlatTable2
WHERE Category IN ('ordering room service', 'ordering a meal to a specific room')
  AND (VacationRequestDay <> 'non-holiday' OR HolidayRequestDay <> 'None');

-- TQ6: request volume by room category.
SELECT ApartmentType, SUM(TotalRequestsCount) AS Requests, AVG(CAST(TotalRequestsCount AS DECIMAL(10,2))) AS AvgRequestsPerStay, COUNT(*) AS Stays
FROM dbo.FlatTable GROUP BY ApartmentType ORDER BY AvgRequestsPerStay DESC;

-- TQ7: complaints that required a Head Manager intervention.
SELECT SUM(ManagerInterventionCount) AS ComplaintsWithIntervention, COUNT(*) AS Complaints
FROM dbo.FlatTable2
WHERE Category IN ('equipment issue', 'loud neighbor complaint', 'bad service complaint', 'other complaint');

-- TQ8: staff helpfulness score by the staff member who handled the guest's requests (fanout-safe).
SELECT pairs.EmployeeID, pairs.NameAndSurname, AVG(CAST(s.StaffRating AS DECIMAL(10,2))) AS AvgStaffRating, COUNT(*) AS Stays
FROM (SELECT DISTINCT StayID, EmployeeID, NameAndSurname FROM dbo.FlatTable2) AS pairs
JOIN dbo.FlatTable AS s ON s.StayID = pairs.StayID
GROUP BY pairs.EmployeeID, pairs.NameAndSurname ORDER BY AvgStaffRating DESC, pairs.EmployeeID;

-- TQ9: branch with the highest overall stay rating this month compared to the last.
SELECT BranchName,
       AVG(CASE WHEN CheckoutDate BETWEEN '2025-02-01' AND '2025-02-28' THEN CAST(OverallRating AS DECIMAL(10,2)) END) AS AvgOverallThisMonth,
       AVG(CASE WHEN CheckoutDate BETWEEN '2025-01-01' AND '2025-01-31' THEN CAST(OverallRating AS DECIMAL(10,2)) END) AS AvgOverallLastMonth
FROM dbo.FlatTable GROUP BY BranchName ORDER BY AvgOverallThisMonth DESC;

-- TQ10: average response time satisfaction of guests who submitted more than 3 requests during their stay.
SELECT AVG(CAST(ResponseRating AS DECIMAL(10,2))) AS AvgResponseRating, COUNT(*) AS Stays
FROM dbo.FlatTable WHERE TotalRequestsCount > 3;
GO

-- ===================== Recursive hierarchy (bridge) =====================

-- Requests handled in each manager's whole subtree (all depths below the manager).
SELECT m.EmployeeID AS ManagerID, m.NameAndSurname AS ManagerName, m.[Role] AS ManagerRole, COUNT(*) AS Requests
FROM dbo.GUEST_REQUEST AS gr
JOIN dbo.BRIDGE_EMPLOYEE_HIERARCHY AS b ON b.Id_Employee = gr.Id_Employee AND b.DepthDistance > 0
JOIN dbo.EMPLOYEE AS m ON m.Id_Employee = b.Id_Manager
GROUP BY m.EmployeeID, m.NameAndSurname, m.[Role]
ORDER BY Requests DESC, ManagerID;
GO

-- ===================== Fanout demonstration =====================

-- STAY0000005 has 3 requests (2 by receptionists, 1 by a technician), StaffRating 9.
-- Correct (one row per stay): 1 stay, 3 requests.
SELECT COUNT(*) AS Stays, SUM(TotalRequestsCount) AS TotalRequests, AVG(CAST(StaffRating AS DECIMAL(10,2))) AS AvgStaffRating
FROM dbo.FlatTable WHERE StayID = 'STAY0000005';

-- Naive join (the fanout problem): the stay is repeated once per request -> 3 "stays" and 9 requests.
SELECT COUNT(*) AS Stays, SUM(s.TotalRequestsCount) AS TotalRequests, AVG(CAST(s.StaffRating AS DECIMAL(10,2))) AS AvgStaffRating
FROM dbo.FlatTable AS s
JOIN dbo.FlatTable2 AS r ON r.StayID = s.StayID
WHERE s.StayID = 'STAY0000005' AND r.[Role] IN ('Receptionist', 'Technician');

-- Fanout-safe join (what Cube generates for multiplied measures): aggregate over distinct stay keys -> 1 stay, 3 requests.
SELECT COUNT(*) AS Stays, SUM(s.TotalRequestsCount) AS TotalRequests, AVG(CAST(s.StaffRating AS DECIMAL(10,2))) AS AvgStaffRating
FROM dbo.FlatTable AS s
WHERE s.StayID = 'STAY0000005'
  AND EXISTS (SELECT 1 FROM dbo.FlatTable2 AS r WHERE r.StayID = s.StayID AND r.[Role] IN ('Receptionist', 'Technician'));
GO
