# Saved Cube queries (requirements specification, analytical problems 1 and 2)

Each `qNN_*.json` is a Cube query. Open Cube Playground at http://localhost:4000 → *Playground*, switch to the JSON query
editor, paste the file content, then click *Run*. Save the result or a screenshot for the presentation.

The sample data covers May and June 2026, so "current month" is **2026-06** and "previous month" is **2026-05**. These are
fixed date ranges in the queries. To use another month, change the `dateRange` values.

| File | Requirement | Measures | Dimensions / hierarchy |
|---|---|---|---|
| q01 | Avg response time by category, analysed month vs previous months | GuestRequest.averageResponseTimeMinutes | category, Request Date Hierarchy (month) |
| q02 | Request volume on weekends vs weekdays, current month | GuestRequest.requestCount | workingRequestDay (Request Working Date Hierarchy) |
| q03 | Ratio of Head Manager interventions per apartment type | managerInterventionRatio, managerInterventionsCount, requestCount | apartmentType (Room Hierarchy) |
| q04 | Response time per branch vs opening year, current and previous month | averageResponseTimeMinutes | Branch Age + Localization hierarchies, Request Date (month) |
| q05 | Resolution time per category vs employee experience | averageResponseTimeMinutes | category, Employee Role Hierarchy (role, work experience) |
| q06 | Avg overall rating per apartment type, current month | StayFact.averageOverallRating | apartmentType, Check-Out Date (2026-06) |
| q07 | Satisfaction of stays with requests vs without | averageOverallRating, averageStaffRating, averageResponseRating | stayRequestVolumeCategory |
| q08 | Meal offer vs overall rating | averageOverallRating | mealOffer (Stay Profile Hierarchy) |
| q09 | Staff rating per role handling the requests (multi-fact, **fan-out**) | StayFact.averageStaffRating | GuestRequest.employeeRole |
| q10 | Overall satisfaction per city | averageOverallRating | branchCity, branchName (Branch Localization Hierarchy) |
| q11 | Complaint percentage per branch vs opening year | complaintPercentage, totalComplaintsCount, totalRequestsCount | Branch Age + Localization hierarchies |
| q12 | KPI 2: average response time −2 % MoM | responseTimeImprovementMoM, responseTimeTargetMet | Request Date (month) |
| q13 | KPI 1: overall satisfaction +0.1 MoM | overallSatisfactionDeltaMoM, overallSatisfactionTargetMet | Check-Out Date (month) |

Run all queries against the running warehouse and save the results to `results/`:
```powershell
python cube/queries/run_queries.py
```

## Fan-out (q09)
STAY_FACT has one row per stay. GUEST_REQUEST has one row per request, linked to the stay through STAY_PROFILE. A plain SQL join
repeats a stay once per request, so a stay rating is counted several times. Cube avoids this: every cube has a
`primary_key`, so a StayFact measure is computed over **distinct stays** even when it is grouped by a GuestRequest
dimension.

Check on the sample data (role *Receptionist*):

| Method | Stays counted | Avg staff rating |
|---|---|---|
| Naive SQL join STAY_FACT ⋈ GUEST_REQUEST | 3 (one stay counted twice) | 8.0 (wrong) |
| De-duplicated SQL (`queries/00_queries.sql`, Q9) | 2 | 7.5 |
| Cube q09 | 2 | **7.5** |
