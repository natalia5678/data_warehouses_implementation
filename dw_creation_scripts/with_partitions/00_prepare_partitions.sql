-- Partition Function & Partition Scheme by YYYYMMDD Date Surrogate Key
IF DB_ID(N'MarbleGuestRequestDW') IS NULL
BEGIN
    CREATE DATABASE MarbleGuestRequestDW;
END;
GO

USE MarbleGuestRequestDW;
GO

-- Clean up dependent tables/views before recreating partition objects
IF OBJECT_ID(N'dbo.FlatTableStay', N'V') IS NOT NULL DROP VIEW dbo.FlatTableStay;
IF OBJECT_ID(N'dbo.FlatTableRequest', N'V') IS NOT NULL DROP VIEW dbo.FlatTableRequest;
IF OBJECT_ID(N'dbo.FLAT_TABLE_STAY', N'U') IS NOT NULL DROP TABLE dbo.FLAT_TABLE_STAY;
IF OBJECT_ID(N'dbo.FLAT_TABLE_REQUEST', N'U') IS NOT NULL DROP TABLE dbo.FLAT_TABLE_REQUEST;
IF OBJECT_ID(N'dbo.GUEST_REQUEST', N'U') IS NOT NULL DROP TABLE dbo.GUEST_REQUEST;
IF OBJECT_ID(N'dbo.STAY_FACT', N'U') IS NOT NULL DROP TABLE dbo.STAY_FACT;
GO

IF EXISTS (SELECT * FROM sys.partition_schemes WHERE name = N'ps_DateKeyMonthly')
    DROP PARTITION SCHEME ps_DateKeyMonthly;
GO

IF EXISTS (SELECT * FROM sys.partition_functions WHERE name = N'pf_DateKeyMonthly')
    DROP PARTITION FUNCTION pf_DateKeyMonthly;
GO

-- Monthly range boundaries on YYYYMMDD integer date surrogate keys (Id_CheckoutDate / Id_RequestDate)
CREATE PARTITION FUNCTION pf_DateKeyMonthly (INT)
AS RANGE RIGHT FOR VALUES (
    20250101, 20250701,
    20260101, 20260201, 20260301, 20260401, 20260501, 20260601,
    20260701, 20260801, 20260901, 20261001, 20261101, 20261201,
    20270101
);
GO

CREATE PARTITION SCHEME ps_DateKeyMonthly
AS PARTITION pf_DateKeyMonthly
ALL TO ([PRIMARY]);
GO
