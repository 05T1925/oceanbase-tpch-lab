SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T6-① 日志盘参数与 LSN ↔ 日志块换算（sys 租户，只读）
--   bash scripts/run_sql.sh -t sys sql/exp06/t6a_log_disk_params_sys.sql
--   指导书 §1.8.6：log_disk_utilization_limit_threshold = 95（硬上限）、log_disk_utilization_threshold = 80（复用下限）。
--   每个日志块文件 67108864 字节（64 MiB），其中 4 KiB 为块头，可写日志 67104768 字节 → LSN / 67104768 = 块号
--   （依据：BASE_LSN 总是 67104768 的整数倍，官方文档示例亦然）。
-- ============================================================================
SHOW PARAMETERS LIKE '%log_disk%';
SELECT scope, tenant_id, name, value FROM oceanbase.GV$OB_PARAMETERS
 WHERE name LIKE '%log_disk%' OR name IN ('log_storage_warning_tolerance_time', 'clog_sync_time_warn_threshold')
 ORDER BY name, tenant_id;
SELECT tenant_id, log_disk_size, log_disk_in_use, ROUND(100 * log_disk_in_use / log_disk_size, 2) AS used_pct,
       ROUND(log_disk_in_use / 67108864, 3) AS in_use_div_64mib,
       ROUND(log_disk_size * 0.80 / 1024 / 1024, 1) AS mb_at_80, ROUND(log_disk_size * 0.90 / 1024 / 1024, 1) AS mb_at_90,
       ROUND(log_disk_size * 0.95 / 1024 / 1024, 1) AS mb_at_95
  FROM oceanbase.GV$OB_UNITS ORDER BY tenant_id;
SELECT tenant_id, ls_id, begin_lsn, base_lsn, end_lsn,
       FLOOR(begin_lsn / 67104768) AS begin_block, base_lsn / 67104768 AS base_block, FLOOR(end_lsn / 67104768) AS end_block,
       FLOOR(end_lsn / 67104768) - FLOOR(begin_lsn / 67104768) + 1 AS blocks_on_disk,
       (FLOOR(end_lsn / 67104768) + 1) * 67104768 - end_lsn AS bytes_to_next_block
  FROM oceanbase.GV$OB_LOG_STAT ORDER BY tenant_id, ls_id;
