SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T0 开工检查（sys 租户，只读）：bash scripts/run_sql.sh -t sys sql/exp06/t0_state.sql
--   ① 时间与时区（容器 / 日志时间戳为 UTC，会话 time_zone 为 +08:00）
--   ② 三个租户的 log_mode（应全为 NOARCHIVELOG，通用约定 D7）与归档状态
--   ③ 本章要动或要引用的集群 / 租户参数原值（syslog_level 等，改之前先记下）
--   ④ 日志盘占用（GV$OB_UNITS / GV$OB_SERVERS）与各日志流 LSN（GV$OB_LOG_STAT）
--   ⑤ memstore 与合并状态
-- 对应 test 租户侧的检查见 t0_state_test.sql。
-- ============================================================================

-- ① 时间
SELECT NOW() AS now_session, UTC_TIMESTAMP() AS utc_now, @@time_zone AS time_zone, @@system_time_zone AS system_time_zone;

-- ② 租户与日志归档
SELECT tenant_id, tenant_name, tenant_type, status, log_mode FROM oceanbase.DBA_OB_TENANTS ORDER BY tenant_id;
SELECT tenant_id, dest_id, round_id, status, start_scn_display, checkpoint_scn_display FROM oceanbase.CDB_OB_ARCHIVELOG;

-- ③ 参数原值（集群级 + test 租户级；tenant_id 为 NULL 的是集群级）
SELECT scope, tenant_id, name, value, edit_level
  FROM oceanbase.GV$OB_PARAMETERS
 WHERE name IN ('syslog_level', 'enable_syslog_wf', 'enable_syslog_recycle', 'max_syslog_file_count',
                'syslog_io_bandwidth_limit', 'enable_async_syslog', 'diag_syslog_per_error_limit',
                'trace_log_slow_query_watermark', 'enable_sql_audit', 'enable_record_trace_log',
                'enable_perf_event', 'log_disk_size', 'log_disk_percentage', 'datafile_size', 'data_dir',
                'log_disk_utilization_threshold', 'log_disk_utilization_limit_threshold',
                'freeze_trigger_percentage', 'memstore_limit_percentage', 'minor_compact_trigger',
                'major_freeze_duty_time', 'ob_sql_audit_percentage')
   AND (tenant_id IS NULL OR tenant_id = 1002)
 ORDER BY name, tenant_id;
SHOW PARAMETERS LIKE 'syslog_level';

-- ④ 日志盘：租户 Unit 维度（已用 / 配额 / 百分比）与节点维度
SELECT tenant_id,
       ROUND(log_disk_size / 1024 / 1024) AS log_disk_mb,
       ROUND(log_disk_in_use / 1024 / 1024) AS log_disk_in_use_mb,
       ROUND(100 * log_disk_in_use / log_disk_size, 2) AS used_pct,
       ROUND(data_disk_in_use / 1024 / 1024) AS data_disk_in_use_mb,
       ROUND(memory_size / 1024 / 1024) AS memory_mb
  FROM oceanbase.GV$OB_UNITS ORDER BY tenant_id;
SELECT ROUND(log_disk_capacity / 1024 / 1024) AS log_disk_capacity_mb,
       ROUND(log_disk_assigned / 1024 / 1024) AS log_disk_assigned_mb,
       ROUND(log_disk_in_use / 1024 / 1024) AS log_disk_in_use_mb,
       ROUND(data_disk_capacity / 1024 / 1024) AS data_disk_capacity_mb,
       ROUND(data_disk_in_use / 1024 / 1024) AS data_disk_in_use_mb
  FROM oceanbase.GV$OB_SERVERS;
SELECT tenant_id, ls_id, role, begin_lsn, end_lsn, end_lsn - begin_lsn AS retained_bytes,
       ROUND((end_lsn - begin_lsn) / 1024 / 1024) AS retained_mb, base_lsn, begin_scn, end_scn
  FROM oceanbase.GV$OB_LOG_STAT ORDER BY tenant_id, ls_id;

-- ⑤ memstore 与合并
SELECT tenant_id, ROUND(active_span / 1024 / 1024) AS active_mb, ROUND(memstore_used / 1024 / 1024) AS used_mb,
       ROUND(freeze_trigger / 1024 / 1024) AS freeze_trigger_mb, ROUND(memstore_limit / 1024 / 1024) AS limit_mb, freeze_cnt
  FROM oceanbase.GV$OB_MEMSTORE ORDER BY tenant_id;
SELECT tenant_id, frozen_scn, frozen_time, global_broadcast_scn, last_scn, last_finish_time, start_time, status, is_error
  FROM oceanbase.CDB_OB_MAJOR_COMPACTION ORDER BY tenant_id;
