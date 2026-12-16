-- Level 6 Batch 2 (T2, 2025-01-01 .. 2025-02-15):
--   * SUR0000003 arrives for cross-year STAY0000003 (checked out 2025-01-03)
--   * STAY0000004 with 4 requests ("More than 3 Requests" lower boundary, 3 complaints):
--       REQ00000005: EMP0003 after EMP0002's promotion -> HotelManager must flip to Bob Lead
--       REQ00000006: EMP0002 as Head Manager, bad service complaint, ManagerIntervention = 1
--       REQ00000007: EMP0004 on exact 5th work anniversary (2025-02-10, hired 2020-02-10)
--       REQ00000008: EMP0005, other complaint
USE MarbleGuestRequest;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRANSACTION;

INSERT dbo.SURVEY (SurveyID, FK_StayID, OverallRating, StaffRating, ResponseRating) VALUES
    ('SUR0000003', 'STAY0000003', 8, 8, 8);

INSERT dbo.STAY (StayID, FK_GuestID, FK_RoomID, CheckinDate, CheckOutDate, MealOffer) VALUES
    ('STAY0000004', 1, 'R00001', '2025-02-10T14:00:00', '2025-02-15T11:00:00', 'Supper Only');

INSERT dbo.SURVEY (SurveyID, FK_StayID, OverallRating, StaffRating, ResponseRating) VALUES
    ('SUR0000004', 'STAY0000004', 5, 6, 4);

INSERT dbo.REQUEST (RequestID, FK_StayID, FK_EmployeeID, Category, RequestTime, ResolutionTime, ManagerIntervention) VALUES
    ('REQ00000005', 'STAY0000004', 'EMP0003', 'ordering room service',   '2025-02-10T18:00:00', '2025-02-10T18:25:00', 0),
    ('REQ00000006', 'STAY0000004', 'EMP0002', 'bad service complaint',   '2025-02-10T19:00:00', '2025-02-10T19:45:00', 1),
    ('REQ00000007', 'STAY0000004', 'EMP0004', 'loud neighbor complaint', '2025-02-10T20:00:00', '2025-02-10T20:40:00', 0),
    ('REQ00000008', 'STAY0000004', 'EMP0005', 'other complaint',         '2025-02-11T10:00:00', '2025-02-11T10:15:00', 0);

COMMIT TRANSACTION;
GO
