SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T3 ① 系统级 syslog_level = 'sql.*:debug, common.*:error' 生效期间（test 租户）
--   同一条查询三次（列别名不同以便在审计里区分；USE_PLAN_CACHE(NONE) 让每次都硬解析，条件可比）：
--     t3a_sys       ：只有系统级 debug
--     t3a_sess_err  ：会话级 ob_log_level = 'sql.*:error' 覆盖系统级
--     t3a_stmt_err  ：语句级 Hint log_level('sql.*:error') 覆盖系统级
--   每条之后 SELECT LAST_TRACE_ID()（返回上一条语句的 trace_id），之后到 observer.log 里 grep。
-- ============================================================================
SELECT SLEEP(1) AS wait_config_refresh;
SELECT /*+ USE_PLAN_CACHE(NONE) */ n_regionkey, COUNT(*) AS t3a_sys FROM nation GROUP BY n_regionkey;
SELECT LAST_TRACE_ID() AS tid_t3a_sys;
SET @@ob_log_level = 'sql.*:error';
SELECT /*+ USE_PLAN_CACHE(NONE) */ n_regionkey, COUNT(*) AS t3a_sess_err FROM nation GROUP BY n_regionkey;
SELECT LAST_TRACE_ID() AS tid_t3a_sess_err;
SET @@ob_log_level = DEFAULT;
SELECT /*+ USE_PLAN_CACHE(NONE) log_level('sql.*:error') */ n_regionkey, COUNT(*) AS t3a_stmt_err FROM nation GROUP BY n_regionkey;
SELECT LAST_TRACE_ID() AS tid_t3a_stmt_err;
SELECT @@SESSION.ob_log_level AS s_level_end;
