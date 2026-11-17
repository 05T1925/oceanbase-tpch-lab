SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T4 ① 指导书 §2.4 的错误 SQL（预期报错，-f 运行）：bash scripts/run_sql.sh -f sql/exp06/t4a_err_sql_err.sql
--   指导书写 ERROR 1525 (HY000): Incorrect DATETIME value: '0001-01-33'，审计 RET_CODE -5241。
--   报错后用 LAST_TRACE_ID() 取它的 trace_id（返回上一条语句的 trace_id，T3 已核对）。
-- ============================================================================
select timestamp'0001-01-33';
SELECT LAST_TRACE_ID() AS tid_t4_err;
SELECT NOW(6) AS beijing_now, UTC_TIMESTAMP(6) AS utc_now;
