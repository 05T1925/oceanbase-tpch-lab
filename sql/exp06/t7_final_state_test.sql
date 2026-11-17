SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T7 收尾核对（test 租户，只读）：bash scripts/run_sql.sh sql/exp06/t7_final_state_test.sql
--   GLOBAL 变量与 T0 一致（本章只改过会话级 ob_log_level / ob_enable_show_trace / ob_query_timeout，未改 GLOBAL）；
--   e06_ 副本、触发器、视图为 0；金表统计信息仍为 P7 的 16:48:54～59（全量合并不改统计信息）。
-- ============================================================================
SELECT @@GLOBAL.transaction_isolation AS g_iso, @@GLOBAL.autocommit AS g_autocommit,
       @@GLOBAL.ob_query_timeout AS g_query_timeout, @@GLOBAL.ob_trx_lock_timeout AS g_lock_timeout,
       @@GLOBAL.ob_log_level AS g_ob_log_level, @@GLOBAL.ob_sql_audit_percentage AS g_audit_pct, @@GLOBAL.time_zone AS g_time_zone;
SELECT @@SESSION.ob_log_level AS s_ob_log_level, @@SESSION.ob_enable_show_trace AS s_show_trace;
SELECT COUNT(*) AS enn_tables FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name REGEXP '^e[0-9][0-9]_';
SELECT COUNT(*) AS triggers FROM information_schema.TRIGGERS WHERE trigger_schema = DATABASE();
SELECT COUNT(*) AS views FROM information_schema.VIEWS WHERE table_schema = DATABASE();
SELECT GROUP_CONCAT(table_name ORDER BY table_name) AS tables_in_db FROM information_schema.TABLES WHERE table_schema = DATABASE();
SELECT table_name, num_rows, last_analyzed, stale_stats
  FROM oceanbase.DBA_TAB_STATISTICS
 WHERE owner = DATABASE()
   AND table_name IN ('region', 'nation', 'supplier', 'part', 'partsupp', 'customer', 'orders', 'lineitem')
 ORDER BY last_analyzed;
SELECT window_name, next_run_date, last_start_date FROM oceanbase.DBA_SCHEDULER_WINDOWS WHERE window_name = 'TUESDAY_WINDOW';
