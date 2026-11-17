SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T7 收尾核对（sys 租户，只读）：bash scripts/run_sql.sh -t sys sql/exp06/t7_final_state_sys.sql
--   ① syslog_level 已恢复 WDIAG（参数视图与 SHOW PARAMETERS 两处）；其他日志参数未动
--   ② 三个租户 NOARCHIVELOG，归档 STOP；P4 的备份目的地配置保留
--   ③ 日志盘与 LSN 终值（与 t0_state.log 对照：LS 1001 begin_lsn 0 → 67104768，base_lsn 第 40 → 41 块）
--   ④ 合并状态（本章做过一次全量合并）
-- ============================================================================
SHOW PARAMETERS LIKE 'syslog_level';
SELECT scope, tenant_id, name, value FROM oceanbase.GV$OB_PARAMETERS
 WHERE name IN ('syslog_level', 'enable_syslog_wf', 'enable_syslog_recycle', 'max_syslog_file_count', 'syslog_io_bandwidth_limit',
                'trace_log_slow_query_watermark', 'enable_sql_audit', 'enable_record_trace_log',
                'log_disk_utilization_threshold', 'log_disk_utilization_limit_threshold', 'log_disk_throttling_percentage')
   AND (tenant_id IS NULL OR tenant_id = 1002)
 ORDER BY name;
SELECT tenant_id, tenant_name, log_mode FROM oceanbase.DBA_OB_TENANTS ORDER BY tenant_id;
SELECT tenant_id, dest_id, round_id, status FROM oceanbase.CDB_OB_ARCHIVELOG;
SELECT tenant_id, dest_no, name, value FROM oceanbase.CDB_OB_ARCHIVE_DEST ORDER BY tenant_id, dest_no, name;
SELECT tenant_id, name, value FROM oceanbase.CDB_OB_BACKUP_PARAMETER ORDER BY tenant_id, name;
SELECT tenant_id, ROUND(log_disk_size / 1048576) AS log_disk_mb, ROUND(log_disk_in_use / 1048576) AS log_disk_in_use_mb,
       ROUND(100 * log_disk_in_use / log_disk_size, 2) AS used_pct, ROUND(data_disk_in_use / 1048576) AS data_disk_in_use_mb
  FROM oceanbase.GV$OB_UNITS ORDER BY tenant_id;
SELECT tenant_id, ls_id, begin_lsn, base_lsn, end_lsn, FLOOR(begin_lsn / 67104768) AS begin_block,
       base_lsn / 67104768 AS base_block, FLOOR(end_lsn / 67104768) AS end_block
  FROM oceanbase.GV$OB_LOG_STAT ORDER BY tenant_id, ls_id;
SELECT tenant_id, frozen_scn, last_scn, last_finish_time, status, is_error FROM oceanbase.CDB_OB_MAJOR_COMPACTION ORDER BY tenant_id;
