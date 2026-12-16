-- Level 6 Batch 1 (T1, up to 2024-12-31):
--   * 3 branches testing Legacy (+15y), Modern (5-15y, exact =5 boundary) and New (<5y)
--   * 3 rooms (Standard, Deluxe, Superior)
--   * 6 employees (3-level hierarchy, exact 5y tenure candidate EMP0004, future-hire EMP0006)
--   * 2 guests (Guest 1 turns 30 on 2025-02-01; Guest 2 has NULL email/phone)
--   * 3 stays:
--       STAY0000001: 0 requests ("No Requests"), checked out 2024-12-13
--       STAY0000002: 3 requests (1 complaint, "1-3 Requests" upper boundary), checked out 2024-12-22
--       STAY0000003: cross-year stay (check-in 2024-12-30, check-out 2025-01-03; survey arrives in Batch 2)
--                    with 1 request logged 2024-12-31 23:45 and resolved 2025-01-01 00:15
USE MarbleGuestRequest;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;

BEGIN TRANSACTION;

SET IDENTITY_INSERT dbo.BRANCH ON;
INSERT dbo.BRANCH (BranchID, Name) VALUES
    (1, 'Marble Legacy'),
    (2, 'Marble Modern'),
    (3, 'Marble New');
SET IDENTITY_INSERT dbo.BRANCH OFF;

INSERT dbo.ROOM (RoomID, FK_BranchID, RoomNumber, ApartmentType) VALUES
    ('R00001', 1, '101', 'Standard'),
    ('R00002', 2, '201', 'Deluxe'),
    ('R00003', 3, '301', 'Superior');

INSERT dbo.EMPLOYEE (EmployeeID, Name, Surname) VALUES
    ('EMP0001', 'Alice', 'Boss'),
    ('EMP0002', 'Bob',   'Lead'),
    ('EMP0003', 'Clara', 'Desk'),
    ('EMP0004', 'David', 'Tech'),
    ('EMP0005', 'Eva',   'North'),
    ('EMP0006', 'Frank', 'New');

SET IDENTITY_INSERT dbo.GUEST ON;
INSERT dbo.GUEST (GuestID, FirstName, LastName, DateOfBirth, Email, PhoneNumber) VALUES
    (1, 'Anna',  'Nowak', '1995-02-01', 'anna@test.local', '48111222333'),
    (2, 'Piotr', 'Kowal', '2012-05-10', NULL,              NULL);
SET IDENTITY_INSERT dbo.GUEST OFF;

INSERT dbo.STAY (StayID, FK_GuestID, FK_RoomID, CheckinDate, CheckOutDate, MealOffer) VALUES
    ('STAY0000001', 1, 'R00001', '2024-12-10T14:00:00', '2024-12-13T11:00:00', 'Breakfast Only'),
    ('STAY0000002', 2, 'R00002', '2024-12-20T15:00:00', '2024-12-22T10:00:00', 'Breakfast and Supper'),
    ('STAY0000003', 1, 'R00003', '2024-12-30T15:00:00', '2025-01-03T10:00:00', 'None');

INSERT dbo.SURVEY (SurveyID, FK_StayID, OverallRating, StaffRating, ResponseRating) VALUES
    ('SUR0000001', 'STAY0000001', 9, 8, 9),
    ('SUR0000002', 'STAY0000002', 7, 8, 6);

INSERT dbo.REQUEST (RequestID, FK_StayID, FK_EmployeeID, Category, RequestTime, ResolutionTime, ManagerIntervention) VALUES
    ('REQ00000001', 'STAY0000002', 'EMP0003', 'extra pillows',   '2024-12-21T09:15:00', '2024-12-21T09:30:00', 0),
    ('REQ00000002', 'STAY0000002', 'EMP0004', 'equipment issue', '2024-12-21T22:00:00', '2024-12-21T23:30:00', 1),
    ('REQ00000003', 'STAY0000002', 'EMP0006', 'towel exchange',  '2024-12-21T13:00:00', '2024-12-21T13:20:00', 0),
    ('REQ00000004', 'STAY0000003', 'EMP0003', 'wake-up call',    '2024-12-31T23:45:00', '2025-01-01T00:15:00', 0);

COMMIT TRANSACTION;
GO
