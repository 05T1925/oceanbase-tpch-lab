SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T3 ① 系统级日志级别：临时打开（sys 租户）。由 sql/exp06/t3a_run.sh 编排，紧接着跑
--   t3a_sys_level_query.sql（test）→ t3a_syslog_restore_sys.sql（立即恢复 WDIAG）。
-- 安全约束 1：原值 WDIAG（t0_state.log 已记录，这里再记一次）；DEBUG 只开几秒。
-- ============================================================================
SHOW PARAMETERS LIKE 'syslog_level';
ALTER SYSTEM SET syslog_level = 'sql.*:debug, common.*:error';
SHOW PARAMETERS LIKE 'syslog_level';
