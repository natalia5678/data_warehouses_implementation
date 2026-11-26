USE MarbleGuestRequestDW;
GO

-- Clustered Columnstore Indexes (CCI) aligned with the partition scheme for two-level elimination
-- (Partition Pruning + Rowgroup Segment Elimination)
CREATE CLUSTERED COLUMNSTORE INDEX CCI_STAY_FACT
    ON dbo.STAY_FACT
    ON ps_DateKeyMonthly (Id_CheckoutDate);

CREATE CLUSTERED COLUMNSTORE INDEX CCI_GUEST_REQUEST
    ON dbo.GUEST_REQUEST
    ON ps_DateKeyMonthly (Id_RequestDate);
GO
