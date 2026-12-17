-- ETL: connection from the data warehouse instance (mssql-db) to the operational source database MarbleGuestRequest
-- (instance mssql-source-db). It is a LINKED SERVER named MARBLESRC; the load scripts read the source through it
-- (MARBLESRC.MarbleGuestRequest.dbo.<table> or OPENQUERY(MARBLESRC, '...')), exactly as they would read a remote production system.
-- Idempotent: an existing link is dropped and created again. The link is an instance setting, not a table, so it is not removed by
-- delete_temporary_tables.sql.
--
-- sqlcmd variables:  SourceHost / SourceUser / SourcePassword   the instance with MarbleGuestRequest (docker service name)
:on error exit
USE master;
GO

IF EXISTS (SELECT 1 FROM sys.servers WHERE name = N'MARBLESRC')
    EXEC sp_dropserver @server = N'MARBLESRC', @droplogins = N'droplogins';
EXEC sp_addlinkedserver @server = N'MARBLESRC', @srvproduct = N'', @provider = N'MSOLEDBSQL', @datasrc = N'$(SourceHost)',
                        @provstr = N'TrustServerCertificate=yes;Encrypt=optional';
EXEC sp_addlinkedsrvlogin @rmtsrvname = N'MARBLESRC', @useself = N'False', @locallogin = NULL,
                          @rmtuser = N'$(SourceUser)', @rmtpassword = N'$(SourcePassword)';
GO

-- the link must reach the source database and see its data
SELECT (SELECT COUNT(*) FROM MARBLESRC.MarbleGuestRequest.dbo.STAY)    AS StaysInSource,
       (SELECT COUNT(*) FROM MARBLESRC.MarbleGuestRequest.dbo.REQUEST) AS RequestsInSource;
GO
