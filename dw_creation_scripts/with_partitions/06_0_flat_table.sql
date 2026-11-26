USE MarbleGuestRequestDW;
GO

-- Materialized Partitioned Physical Flat Tables
IF OBJECT_ID(N'dbo.FLAT_TABLE_STAY', N'U') IS NOT NULL
    DROP TABLE dbo.FLAT_TABLE_STAY;

SELECT *
INTO dbo.FLAT_TABLE_STAY
FROM dbo.FlatTableStay;

-- SELECT INTO creates a non-partitioned heap: first move it onto the partition scheme with a clustered rowstore index,
-- then convert that index to a partition-aligned clustered columnstore index (DROP_EXISTING).
CREATE CLUSTERED INDEX CCI_FLAT_TABLE_STAY
    ON dbo.FLAT_TABLE_STAY (Id_CheckoutDate)
    ON ps_DateKeyMonthly (Id_CheckoutDate);

CREATE CLUSTERED COLUMNSTORE INDEX CCI_FLAT_TABLE_STAY
    ON dbo.FLAT_TABLE_STAY
    WITH (DROP_EXISTING = ON)
    ON ps_DateKeyMonthly (Id_CheckoutDate);
GO

IF OBJECT_ID(N'dbo.FLAT_TABLE_REQUEST', N'U') IS NOT NULL
    DROP TABLE dbo.FLAT_TABLE_REQUEST;

SELECT *
INTO dbo.FLAT_TABLE_REQUEST
FROM dbo.FlatTableRequest;

-- SELECT INTO creates a non-partitioned heap: first move it onto the partition scheme with a clustered rowstore index,
-- then convert that index to a partition-aligned clustered columnstore index (DROP_EXISTING).
CREATE CLUSTERED INDEX CCI_FLAT_TABLE_REQUEST
    ON dbo.FLAT_TABLE_REQUEST (Id_RequestDate)
    ON ps_DateKeyMonthly (Id_RequestDate);

CREATE CLUSTERED COLUMNSTORE INDEX CCI_FLAT_TABLE_REQUEST
    ON dbo.FLAT_TABLE_REQUEST
    WITH (DROP_EXISTING = ON)
    ON ps_DateKeyMonthly (Id_RequestDate);
GO
