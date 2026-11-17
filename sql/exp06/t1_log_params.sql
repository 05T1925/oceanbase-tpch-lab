SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T1 系统日志参数（sys 租户，只读）：bash scripts/run_sql.sh -t sys sql/exp06/t1_log_params.sql
--   指导书 §1.4 / §1.6：syslog_level、enable_syslog_wf、enable_syslog_recycle、max_syslog_file_count，
--   另加 syslog_io_bandwidth_limit、enable_async_syslog、trace_log_slow_query_watermark 等。
--   info 列是参数的内置说明（4.2.1.7 的级别列表在这里）。
-- ============================================================================
SHOW PARAMETERS LIKE 'syslog_level';
SHOW PARAMETERS LIKE '%syslog%';
SELECT name, value, data_type, scope, edit_level, info
  FROM oceanbase.GV$OB_PARAMETERS
 WHERE name IN ('syslog_level', 'enable_syslog_wf', 'enable_syslog_recycle', 'max_syslog_file_count',
                'syslog_io_bandwidth_limit', 'enable_async_syslog', 'diag_syslog_per_error_limit',
                'trace_log_slow_query_watermark', 'enable_record_trace_log', 'enable_sql_audit')
 ORDER BY name;
-- 按实测参数估算最大占用（MB，单文件 256 MB）：
--   guide_formula      指导书公式 max_syslog_file_count * 256M * 3 * (enable_syslog_wf ? 2 : 1)（3 类：observer/rootservice/election）
--   per_type_4types    若每类各保留 N 个历史文件：(N + 1) * 256 * 4 类（含 trace.log）
--   shared_4types      若 N 个历史文件是各类共用的名额：(N + 4 个当前文件) * 256
SELECT n AS max_syslog_file_count, wf AS enable_syslog_wf,
       n * 256 * 3 * IF(wf = 'True', 2, 1) AS guide_formula_mb,
       (n + 1) * 256 * 4 AS per_type_4types_mb,
       (n + 4) * 256 AS shared_4types_mb
  FROM (SELECT CAST(MAX(CASE WHEN name = 'max_syslog_file_count' THEN value END) AS SIGNED) AS n,
               MAX(CASE WHEN name = 'enable_syslog_wf' THEN value END) AS wf
          FROM oceanbase.GV$OB_PARAMETERS WHERE name IN ('max_syslog_file_count', 'enable_syslog_wf')) p;
