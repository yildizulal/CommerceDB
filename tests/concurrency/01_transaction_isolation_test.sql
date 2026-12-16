USE CommerceDB;
GO

SET NOCOUNT ON;

--------------------------------------------------
-- TEST 01: DATABASE ISOLATION CONFIGURATION
--------------------------------------------------

SELECT

    database_id AS DatabaseId,

    name AS DatabaseName,

    state_desc AS DatabaseState,

    recovery_model_desc AS RecoveryModel,

    compatibility_level AS CompatibilityLevel,

    snapshot_isolation_state_desc
        AS SnapshotIsolationState,

    is_read_committed_snapshot_on
        AS IsReadCommittedSnapshotEnabled,

    is_auto_close_on AS IsAutoCloseEnabled,

    is_auto_shrink_on AS IsAutoShrinkEnabled

FROM sys.databases

WHERE name = 'CommerceDB';

GO

--------------------------------------------------
-- TEST 02: SESSION ISOLATION LEVEL
--------------------------------------------------

SELECT

    session_id AS SessionId,

    login_name AS LoginName,

    host_name AS HostName,

    program_name AS ProgramName,

    transaction_isolation_level AS IsolationLevelId,

    CASE transaction_isolation_level

        WHEN 0 THEN 'UNSPECIFIED'

        WHEN 1 THEN 'READ UNCOMMITTED'

        WHEN 2 THEN 'READ COMMITTED'

        WHEN 3 THEN 'REPEATABLE READ'

        WHEN 4 THEN 'SERIALIZABLE'

        WHEN 5 THEN 'SNAPSHOT'

        ELSE 'UNKNOWN'

    END AS IsolationLevel,

    open_transaction_count AS OpenTransactions

FROM sys.dm_exec_sessions

WHERE session_id = @@SPID;

GO

--------------------------------------------------
-- PRE-CONCURRENCY DATA VALIDATION
--------------------------------------------------

SELECT

    COUNT_BIG(*) AS TotalInventoryRecords,

    SUM(CAST(StockQuantity AS BIGINT))
        AS TotalPhysicalStock,

    SUM(CAST(ReservedQuantity AS BIGINT))
        AS TotalReservedStock,

    SUM(CAST(AvailableQuantity AS BIGINT))
        AS TotalAvailableStock

FROM dbo.Inventory;

GO

SELECT COUNT_BIG(*) AS TotalInventoryMovements
FROM dbo.InventoryMovements;

GO

SELECT COUNT_BIG(*) AS TotalStockTransfers
FROM dbo.StockTransfers;

GO

SELECT COUNT_BIG(*) AS TotalStockTransferItems
FROM dbo.StockTransferItems;

GO