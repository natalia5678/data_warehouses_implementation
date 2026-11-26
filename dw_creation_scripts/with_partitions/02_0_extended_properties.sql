USE MarbleGuestRequestDW;
GO

-- Extended properties documenting business metadata on tables and key columns
EXEC sys.sp_addextendedproperty
    @name = N'MS_Description', @value = N'Fact table capturing completed hotel stays, request aggregates, and post-stay survey scores.',
    @level0type = N'SCHEMA', @level0name = N'dbo', @level1type = N'TABLE', @level1name = N'STAY_FACT';

EXEC sys.sp_addextendedproperty
    @name = N'MS_Description', @value = N'Fact table at atomic grain of a single guest request, order, or complaint.',
    @level0type = N'SCHEMA', @level0name = N'dbo', @level1type = N'TABLE', @level1name = N'GUEST_REQUEST';

EXEC sys.sp_addextendedproperty
    @name = N'MS_Description', @value = N'Transitive closure bridge table encoding multi-level employee reporting hierarchy built via recursive CTE.',
    @level0type = N'SCHEMA', @level0name = N'dbo', @level1type = N'TABLE', @level1name = N'BRIDGE_EMPLOYEE_HIERARCHY';

EXEC sys.sp_addextendedproperty
    @name = N'MS_Description', @value = N'SCD Type 2 dimension of hotel employees with role, education, experience, and validity dates.',
    @level0type = N'SCHEMA', @level0name = N'dbo', @level1type = N'TABLE', @level1name = N'EMPLOYEE';

EXEC sys.sp_addextendedproperty
    @name = N'MS_Description', @value = N'SCD Type 2 dimension of registered hotel guests.',
    @level0type = N'SCHEMA', @level0name = N'dbo', @level1type = N'TABLE', @level1name = N'GUEST';
GO
