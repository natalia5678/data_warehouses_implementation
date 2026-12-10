-- Verification: BRIDGE_EMPLOYEE_HIERARCHY (closure of the boss relations between the EMPLOYEE versions, rebuilt by every run).
--   * every EMPLOYEE version has its depth-0 row (manager = employee) and the bridge refers only to existing versions
--   * IsTopFlag = the manager has no boss, IsBottomFlag = the employee has no subordinates, on every row
--   * only Head Manager versions are tops; a Head Manager version has no boss
--   * every version reaches a top manager (a Head Manager)
--   * one reporting line per version: its direct bosses are versions of one person in one position, and its top managers are
--     versions of one person (a change of the line starts a new version of the subordinates - load_employee_dimension.sql)
--   the size, the depth and the subordinates of the versions of EMP0101 are listed
-- Output: PASS / FAIL / INFO lines.
:on error exit
USE MarbleGuestRequestDW;
GO

SET NOCOUNT ON;
DECLARE @R TABLE (Ord INT IDENTITY(1,1), [Check] NVARCHAR(300) NOT NULL, Expected NVARCHAR(100) NULL, Actual NVARCHAR(300) NULL);

INSERT @R ([Check], Expected, Actual)
SELECT N'bridge rows / maximal depth / top (Head Manager) versions', NULL,
       CONCAT((SELECT COUNT(*) FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY), ' / ', (SELECT MAX(DepthDistance) FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY), ' / ',
              (SELECT COUNT(DISTINCT Id_Manager) FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY WHERE IsTopFlag = 1))
UNION ALL SELECT N'EMPLOYEE versions without their depth-0 row', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.EMPLOYEE AS e WHERE NOT EXISTS (SELECT 1 FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY AS b WHERE b.Id_Manager = e.Id_Employee AND b.Id_Employee = e.Id_Employee AND b.DepthDistance = 0)
UNION ALL SELECT N'bridge rows referring to a missing EMPLOYEE version', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY AS b
WHERE NOT EXISTS (SELECT 1 FROM dbo.EMPLOYEE AS e WHERE e.Id_Employee = b.Id_Manager) OR NOT EXISTS (SELECT 1 FROM dbo.EMPLOYEE AS e WHERE e.Id_Employee = b.Id_Employee)
UNION ALL SELECT N'rows with a wrong IsTopFlag (1 <=> the manager has no boss)', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY AS b
CROSS APPLY (SELECT CASE WHEN EXISTS (SELECT 1 FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY AS x WHERE x.Id_Employee = b.Id_Manager AND x.DepthDistance > 0) THEN 0 ELSE 1 END AS Top_) AS t
WHERE b.IsTopFlag <> t.Top_
UNION ALL SELECT N'rows with a wrong IsBottomFlag (1 <=> the employee has no subordinates)', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY AS b
CROSS APPLY (SELECT CASE WHEN EXISTS (SELECT 1 FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY AS x WHERE x.Id_Manager = b.Id_Employee AND x.DepthDistance > 0) THEN 0 ELSE 1 END AS Bottom_) AS t
WHERE b.IsBottomFlag <> t.Bottom_
UNION ALL SELECT N'top managers that are not Head Manager versions', N'0', CAST(COUNT(DISTINCT b.Id_Manager) AS NVARCHAR(100))
FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY AS b JOIN dbo.EMPLOYEE AS e ON e.Id_Employee = b.Id_Manager WHERE b.IsTopFlag = 1 AND e.[Role] <> 'Head Manager'
UNION ALL SELECT N'Head Manager versions that have a boss', N'0', CAST(COUNT(DISTINCT b.Id_Employee) AS NVARCHAR(100))
FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY AS b JOIN dbo.EMPLOYEE AS e ON e.Id_Employee = b.Id_Employee WHERE b.DepthDistance > 0 AND e.[Role] = 'Head Manager'
UNION ALL SELECT N'EMPLOYEE versions that reach no top manager', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM dbo.EMPLOYEE AS e WHERE NOT EXISTS (SELECT 1 FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY AS b WHERE b.Id_Employee = e.Id_Employee AND b.IsTopFlag = 1)
UNION ALL SELECT N'EMPLOYEE versions whose direct bosses are more than one person or position', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM (SELECT b.Id_Employee FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY AS b JOIN dbo.EMPLOYEE AS m ON m.Id_Employee = b.Id_Manager
      WHERE b.DepthDistance = 1 GROUP BY b.Id_Employee HAVING COUNT(DISTINCT m.EmployeeID + '|' + m.[Role]) > 1) AS x
UNION ALL SELECT N'EMPLOYEE versions whose top managers are more than one person', N'0', CAST(COUNT(*) AS NVARCHAR(100))
FROM (SELECT b.Id_Employee FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY AS b JOIN dbo.EMPLOYEE AS m ON m.Id_Employee = b.Id_Manager
      WHERE b.IsTopFlag = 1 GROUP BY b.Id_Employee HAVING COUNT(DISTINCT m.EmployeeID) > 1) AS x;

INSERT @R ([Check], Actual)
SELECT N'EMP0101 version Id_Employee ' + CAST(e.Id_Employee AS NVARCHAR(10)) + N' (' + e.[Role] + N', valid ' + CONVERT(NVARCHAR(10), e.ValidFrom, 23) + N' .. ' + CONVERT(NVARCHAR(10), e.ValidTo, 23) + N')',
       CONCAT('direct subordinate versions ', (SELECT COUNT(*) FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY AS b WHERE b.Id_Manager = e.Id_Employee AND b.DepthDistance = 1),
              ', boss versions ', (SELECT COUNT(*) FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY AS b WHERE b.Id_Employee = e.Id_Employee AND b.DepthDistance > 0),
              ', top ', CASE WHEN EXISTS (SELECT 1 FROM dbo.BRIDGE_EMPLOYEE_HIERARCHY AS b WHERE b.Id_Manager = e.Id_Employee AND b.IsTopFlag = 1) THEN 'yes' ELSE 'no' END)
FROM dbo.EMPLOYEE AS e WHERE e.EmployeeID = 'EMP0101' ORDER BY e.ValidFrom;

SELECT CASE WHEN Expected IS NULL THEN 'INFO' WHEN Expected = Actual THEN 'PASS' ELSE 'FAIL' END + '  ' + [Check] + ': ' + ISNULL(Actual, '')
       + CASE WHEN Expected IS NULL OR Expected = Actual THEN '' ELSE ' (expected ' + Expected + ')' END AS Result
FROM @R ORDER BY Ord;
GO
