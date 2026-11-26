-- Partitioned variant: creates the fact CCIs on PS_MONTHLY_DATE before loading (the load then goes straight into
-- partition-aligned columnstore rowgroups); without_partitions creates unpartitioned CCIs after the load.
USE MarbleGuestRequestDW;
GO

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.STAY_FACT') AND name = N'CCI_STAY_FACT')
    CREATE CLUSTERED COLUMNSTORE INDEX CCI_STAY_FACT
        ON dbo.STAY_FACT
        ORDER (CheckoutDate)
        ON PS_MONTHLY_DATE (CheckoutDate);

IF NOT EXISTS (SELECT 1 FROM sys.indexes WHERE object_id = OBJECT_ID(N'dbo.GUEST_REQUEST') AND name = N'CCI_GUEST_REQUEST')
    CREATE CLUSTERED COLUMNSTORE INDEX CCI_GUEST_REQUEST
        ON dbo.GUEST_REQUEST
        ORDER (RequestDate)
        ON PS_MONTHLY_DATE (RequestDate);
GO
