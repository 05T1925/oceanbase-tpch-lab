SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T0 开工检查（test 租户，只读）：bash scripts/run_sql.sh sql/exp06/t0_state_test.sql
--   ① GLOBAL / SESSION 变量（本章结束时应与此一致）
--   ② test 租户自己能看到的日志流 LSN 与 memstore
--   ③ 统计信息：金表 last_analyzed 是否仍为 P7 的 16:48:54～59；自动收集窗口（今晚 22:00）是否已运行
--   ④ 副本 / 触发器 / 视图残留（应全为 0）
-- ============================================================================

-- ① 变量（ob_enable_show_trace 只有会话级：首跑时写 @@GLOBAL.ob_enable_show_trace 报 1238 "is a SESSION variable"，已改为只查会话值）
SELECT @@GLOBAL.transaction_isolation AS g_iso, @@GLOBAL.autocommit AS g_autocommit,
       @@GLOBAL.ob_query_timeout AS g_query_timeout, @@GLOBAL.ob_trx_lock_timeout AS g_lock_timeout,
       @@GLOBAL.ob_log_level AS g_ob_log_level,
       @@GLOBAL.ob_sql_audit_percentage AS g_audit_pct, @@GLOBAL.time_zone AS g_time_zone;
SELECT @@SESSION.ob_log_level AS s_ob_log_level, @@SESSION.ob_enable_show_trace AS s_show_trace,
       @@SESSION.time_zone AS s_time_zone, @@system_time_zone AS system_time_zone, @@SESSION.ob_query_timeout AS s_query_timeout;

-- ② 本租户视角
SELECT tenant_id, ls_id, role, begin_lsn, end_lsn, end_lsn - begin_lsn AS retained_bytes, begin_scn, end_scn
  FROM oceanbase.GV$OB_LOG_STAT ORDER BY ls_id;
SELECT tenant_id, ROUND(active_span / 1024 / 1024) AS active_mb, ROUND(memstore_used / 1024 / 1024) AS used_mb,
       ROUND(freeze_trigger / 1024 / 1024) AS freeze_trigger_mb, ROUND(memstore_limit / 1024 / 1024) AS limit_mb, freeze_cnt
  FROM oceanbase.GV$OB_MEMSTORE;
SELECT ls_id, status, create_scn, sync_scn, readable_scn FROM oceanbase.DBA_OB_LS ORDER BY ls_id;

-- ③ 统计信息
SELECT table_name, num_rows, last_analyzed, stale_stats
  FROM oceanbase.DBA_TAB_STATISTICS
 WHERE owner = DATABASE()
   AND table_name IN ('region', 'nation', 'supplier', 'part', 'partsupp', 'customer', 'orders', 'lineitem')
 ORDER BY last_analyzed;
SELECT window_name, next_run_date, last_start_date, enabled, active
  FROM oceanbase.DBA_SCHEDULER_WINDOWS ORDER BY next_run_date;
SELECT task_id, type, status, table_count, failed_count, start_time, end_time
  FROM oceanbase.DBA_OB_TASK_OPT_STAT_GATHER_HISTORY ORDER BY start_time DESC LIMIT 5;
SELECT owner, table_name, status, start_time, end_time
  FROM oceanbase.DBA_OB_TABLE_OPT_STAT_GATHER_HISTORY
 WHERE owner = DATABASE() ORDER BY start_time DESC LIMIT 10;

-- ④ 残留检查
SELECT COUNT(*) AS enn_tables FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name REGEXP '^e[0-9][0-9]_';
SELECT COUNT(*) AS triggers FROM information_schema.TRIGGERS WHERE trigger_schema = DATABASE();
SELECT COUNT(*) AS views FROM information_schema.VIEWS WHERE table_schema = DATABASE();
SELECT GROUP_CONCAT(table_name ORDER BY table_name) AS tables_in_db FROM information_schema.TABLES WHERE table_schema = DATABASE();
