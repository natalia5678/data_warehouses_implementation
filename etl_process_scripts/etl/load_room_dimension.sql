-- ETL load: dimension ROOM (relational design §3). One row per room; only the missing rooms are inserted.
--   RoomID, RoomNumber, ApartmentType <- MarbleGuestRequest.dbo.ROOM, read through the linked server MARBLESRC.
-- Every room of the source is loaded (rooms are not tied to the --from/--to period). The design keeps no history of a room: a room
-- already in the warehouse is not changed; source rows that differ from it are only reported.
-- The branch of a room is not stored in ROOM; the facts get Id_Branch from ROOM.FK_BranchID in the source.
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
SET XACT_ABORT ON;

IF NOT EXISTS (SELECT 1 FROM sys.servers WHERE name = N'MARBLESRC')
    THROW 50020, 'The linked server MARBLESRC does not exist - run the step link_source (create_link_to_data_source.sql) first.', 1;

DROP TABLE IF EXISTS #Room;
SELECT CAST(RoomID AS VARCHAR(10)) COLLATE DATABASE_DEFAULT AS RoomID,
       CAST(RoomNumber AS VARCHAR(10)) COLLATE DATABASE_DEFAULT AS RoomNumber,
       CAST(ApartmentType AS VARCHAR(20)) COLLATE DATABASE_DEFAULT AS ApartmentType
INTO #Room
FROM MARBLESRC.MarbleGuestRequest.dbo.ROOM;

DECLARE @n INT;

BEGIN TRY
    BEGIN TRANSACTION;

    INSERT dbo.ROOM (RoomID, RoomNumber, ApartmentType)
    SELECT s.RoomID, s.RoomNumber, s.ApartmentType
    FROM #Room AS s
    WHERE NOT EXISTS (SELECT 1 FROM dbo.ROOM AS d WHERE d.RoomID = s.RoomID)
    ORDER BY s.RoomID;
    SET @n = @@ROWCOUNT;

    COMMIT TRANSACTION;
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    THROW;
END CATCH;

SELECT 'DIM ROOM: rows inserted' AS Step, @n AS RowsAffected
UNION ALL
SELECT 'DIM ROOM: source rows differing from the warehouse (not changed)', COUNT(*)
FROM #Room AS s
JOIN dbo.ROOM AS d ON d.RoomID = s.RoomID
WHERE d.RoomNumber <> s.RoomNumber OR d.ApartmentType <> s.ApartmentType
UNION ALL
SELECT 'DIM ROOM: rows in total', COUNT(*) FROM dbo.ROOM;
GO
