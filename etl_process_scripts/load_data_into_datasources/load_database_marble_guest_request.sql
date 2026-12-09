-- Loads one dump of the hotel's operational system (a file from data_sources, e.g. 1.MarbleGuestRequest.sql) into the EXISTING
-- database MarbleGuestRequest. The dump is executed as it is: the INSERTs of BRANCH, EMPLOYEE, GUEST, ROOM (first dump only) and
-- of the stays, requests and surveys.
--
-- The many single-row statements of a dump run in ONE transaction (a plain dump commits every row separately and takes minutes).
-- If any statement fails the script stops (:on error exit) and the transaction is rolled back, so MarbleGuestRequest is left as
-- it was - e.g. when the same file is loaded twice (duplicate keys).
--
-- sqlcmd variable:  SourceFile   full path of the dump as seen by the container (e.g. /dw_data/sources/1.MarbleGuestRequest.sql)
-- Run with sqlcmd -I (QUOTED_IDENTIFIER ON): the dumps use "double quoted" column names.
:on error exit
USE MarbleGuestRequest;
GO

SET IMPLICIT_TRANSACTIONS ON;
GO
:r $(SourceFile)
GO
COMMIT TRANSACTION;
GO
SET IMPLICIT_TRANSACTIONS OFF;
GO

SELECT 'BRANCH' AS [Table], COUNT(*) AS [Rows] FROM dbo.BRANCH
UNION ALL SELECT 'EMPLOYEE', COUNT(*) FROM dbo.EMPLOYEE
UNION ALL SELECT 'GUEST', COUNT(*) FROM dbo.GUEST
UNION ALL SELECT 'ROOM', COUNT(*) FROM dbo.ROOM
UNION ALL SELECT 'STAY', COUNT(*) FROM dbo.STAY
UNION ALL SELECT 'REQUEST', COUNT(*) FROM dbo.REQUEST
UNION ALL SELECT 'SURVEY', COUNT(*) FROM dbo.SURVEY;
GO
