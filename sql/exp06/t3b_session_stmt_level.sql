SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T3 ②③ 会话级与语句级日志级别（test 租户；系统级已恢复 WDIAG）
--   bash scripts/run_sql.sh sql/exp06/t3b_session_stmt_level.sql，之后 bash sql/exp06/t3_grep.sh t3b_grep logs/exp06/t3b_session_stmt_level.log
--   同一条查询（列别名区分；USE_PLAN_CACHE(NONE) 保证每次硬解析）：
--     t3b_ctrl          ：对照，什么都不设（系统级 WDIAG）
--     t3b_sess          ：会话级 SET @@ob_log_level = 'sql.*:debug'
--     t3b_sess_stmt_err ：会话级 debug + 语句级 log_level('sql.*:error') → 语句级优先
--     t3b_stmt          ：会话恢复 DEFAULT 后，语句级 Hint log_level('sql.*:debug')
--     t3b_after         ：紧随其后、不带 Hint 的同一查询 → 不受影响
--   另记 @@SESSION / @@GLOBAL 的 ob_log_level，说明会话级只改本会话。
--   run_sql.sh 带 -c；P7 已实测经管道输入时不带 -c 也保留 Hint（E25⑪），故此处不再做"不带 -c"对照。
-- ============================================================================
SELECT @@SESSION.ob_log_level AS s_level, @@GLOBAL.ob_log_level AS g_level;
SELECT /*+ USE_PLAN_CACHE(NONE) */ n_regionkey, COUNT(*) AS t3b_ctrl FROM nation GROUP BY n_regionkey;
SELECT LAST_TRACE_ID() AS tid_t3b_ctrl;

SET @@ob_log_level = 'sql.*:debug';
SELECT @@SESSION.ob_log_level AS s_level, @@GLOBAL.ob_log_level AS g_level;
SELECT /*+ USE_PLAN_CACHE(NONE) */ n_regionkey, COUNT(*) AS t3b_sess FROM nation GROUP BY n_regionkey;
SELECT LAST_TRACE_ID() AS tid_t3b_sess;
SELECT /*+ USE_PLAN_CACHE(NONE) log_level('sql.*:error') */ n_regionkey, COUNT(*) AS t3b_sess_stmt_err FROM nation GROUP BY n_regionkey;
SELECT LAST_TRACE_ID() AS tid_t3b_sess_stmt_err;
SET @@ob_log_level = DEFAULT;
SELECT @@SESSION.ob_log_level AS s_level, @@GLOBAL.ob_log_level AS g_level;

SELECT /*+ USE_PLAN_CACHE(NONE) log_level('sql.*:debug') */ n_regionkey, COUNT(*) AS t3b_stmt FROM nation GROUP BY n_regionkey;
SELECT LAST_TRACE_ID() AS tid_t3b_stmt;
SELECT /*+ USE_PLAN_CACHE(NONE) */ n_regionkey, COUNT(*) AS t3b_after FROM nation GROUP BY n_regionkey;
SELECT LAST_TRACE_ID() AS tid_t3b_after;

-- 交叉核对：审计里这些查询的 trace_id（应与上面 LAST_TRACE_ID() 的结果逐个相同）
SELECT trace_id, ret_code, elapsed_time, SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, ' AS ', -1), ' FROM', 1) AS marker
  FROM oceanbase.GV$OB_SQL_AUDIT
 WHERE query_sql LIKE 'SELECT /*+ USE_PLAN_CACHE(NONE)%AS t3%'
 ORDER BY request_time;
