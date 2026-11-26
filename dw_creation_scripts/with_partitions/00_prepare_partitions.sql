-- Partitioned variant: defines monthly partitions used by both fact tables (STAY_FACT on CheckoutDate,
-- GUEST_REQUEST on RequestDate) and by the physical flat tables; the without_partitions setup has none.
IF DB_ID(N'MarbleGuestRequestDW') IS NULL
    CREATE DATABASE MarbleGuestRequestDW;
GO

USE MarbleGuestRequestDW;
GO

-- Why monthly: both business objectives (satisfaction +0.1 per month, response time -2% month over month) and most
-- analytical questions compare the current month with the previous one, so a month filter touches one or two
-- partitions (partition elimination) and the ordered CCI skips rowgroups inside them (segment elimination).
-- RANGE RIGHT: each boundary is the first day of a month and belongs to the partition on its right.
-- The range covers the MarbleGuestRequest generator data (2023-01-01 .. 2025-03-31) with spare months; the first
-- partition holds everything before 2023 and the last one everything from 2026 on (add boundaries with SPLIT RANGE).
CREATE PARTITION FUNCTION PF_MONTHLY_DATE (DATE)
AS RANGE RIGHT FOR VALUES (
    '2023-01-01', '2023-02-01', '2023-03-01', '2023-04-01', '2023-05-01', '2023-06-01',
    '2023-07-01', '2023-08-01', '2023-09-01', '2023-10-01', '2023-11-01', '2023-12-01',
    '2024-01-01', '2024-02-01', '2024-03-01', '2024-04-01', '2024-05-01', '2024-06-01',
    '2024-07-01', '2024-08-01', '2024-09-01', '2024-10-01', '2024-11-01', '2024-12-01',
    '2025-01-01', '2025-02-01', '2025-03-01', '2025-04-01', '2025-05-01', '2025-06-01',
    '2025-07-01', '2025-08-01', '2025-09-01', '2025-10-01', '2025-11-01', '2025-12-01',
    '2026-01-01'
);
GO

CREATE PARTITION SCHEME PS_MONTHLY_DATE
AS PARTITION PF_MONTHLY_DATE ALL TO ([PRIMARY]);
GO

-- ALL TO ([PRIMARY]) maps every partition to the PRIMARY filegroup: partitions stay logically separate (elimination,
-- SWITCH, per-partition rebuilds) without spreading data files over several storage devices.

-- Check: partition boundaries.
SELECT pf.name AS PartitionFunction, prv.boundary_id, prv.value AS Boundary
FROM sys.partition_functions AS pf
JOIN sys.partition_range_values AS prv ON prv.function_id = pf.function_id
WHERE pf.name = N'PF_MONTHLY_DATE'
ORDER BY prv.boundary_id;
GO
