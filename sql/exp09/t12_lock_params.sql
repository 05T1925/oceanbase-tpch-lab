SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- ============================================================================
-- T12 锁管理参数（指导书 08 §1.2.5.8、§2.3.2）—— test 租户，只读
-- 系统变量（会话 / 全局）：ob_trx_lock_timeout、ob_trx_timeout、ob_trx_idle_timeout、ob_query_timeout
-- 配置项（参数）：enable_early_lock_release、trx_try_wait_lock_timeout（V3.1 起弃用）、死锁检测相关
-- ============================================================================
SELECT @@session.ob_trx_lock_timeout AS s_lock, @@global.ob_trx_lock_timeout AS g_lock,
       @@session.ob_query_timeout AS s_query, @@global.ob_query_timeout AS g_query,
       @@session.ob_trx_timeout AS s_trx, @@global.ob_trx_timeout AS g_trx,
       @@session.ob_trx_idle_timeout AS s_idle, @@global.ob_trx_idle_timeout AS g_idle;
SHOW VARIABLES LIKE 'ob_trx%';
SHOW VARIABLES LIKE 'ob_query_timeout';
SELECT variable_name, variable_value FROM information_schema.SESSION_VARIABLES WHERE variable_name IN ('ob_trx_lock_timeout', 'ob_trx_timeout', 'ob_trx_idle_timeout', 'ob_query_timeout', 'innodb_lock_wait_timeout', 'lock_wait_timeout');

SHOW PARAMETERS LIKE 'enable_early_lock_release';
SHOW PARAMETERS LIKE 'trx_try_wait_lock_timeout';
SHOW PARAMETERS LIKE '%deadlock%';
SELECT name, value, scope, edit_level, info FROM oceanbase.GV$OB_PARAMETERS
 WHERE name IN ('enable_early_lock_release', 'trx_try_wait_lock_timeout', '_lcl_op_interval', 'trx_2pc_retry_interval')
    OR name LIKE '%deadlock%' OR name LIKE '%lock_wait%' ORDER BY name;
-- 事务调度视图中的 CAN_EARLY_LOCK_RELEASE 列（与 enable_early_lock_release 对应）
START TRANSACTION;
UPDATE e09_supplier SET s_acctbal = s_acctbal WHERE s_suppkey = 1;
SELECT tx_id, state, can_early_lock_release FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = CONNECTION_ID();
ROLLBACK;
