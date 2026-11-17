SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T4 ② sys 租户视角（指导书做法）：bash scripts/run_sql.sh -t sys sql/exp06/t4b_audit_sys.sql
--   sys 租户的 GV$OB_SQL_AUDIT 能看到所有租户的记录（按 tenant_id 分组计数），因此能查到 test 租户里执行的错误 SQL。
-- ============================================================================
SELECT svr_ip, trace_id, tenant_id, tenant_name, user_name, query_sql, ret_code, elapsed_time, USEC_TO_TIME(request_time) AS request_time_bj
  FROM oceanbase.GV$OB_SQL_AUDIT
 WHERE query_sql LIKE 'select timestamp%'
 ORDER BY request_time;
SELECT tenant_id, tenant_name, COUNT(*) AS audit_rows, USEC_TO_TIME(MIN(request_time)) AS oldest, USEC_TO_TIME(MAX(request_time)) AS newest
  FROM oceanbase.GV$OB_SQL_AUDIT GROUP BY tenant_id, tenant_name ORDER BY tenant_id;
