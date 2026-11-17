SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T4 ② 补：test 租户的 GV$OB_SQL_AUDIT 里为什么有 tenant_id = 1 的行（t4b_audit.log 中 16784 行）
--   bash scripts/run_sql.sh sql/exp06/t4d_audit_visibility.sql
--   按 tenant_id / effective_tenant_id / is_inner_sql / user_name 分组，并抽样看 tenant_id = 1 的语句。
-- ============================================================================
SELECT tenant_id, tenant_name, effective_tenant_id, is_inner_sql, user_name, COUNT(*) AS n
  FROM oceanbase.GV$OB_SQL_AUDIT
 GROUP BY tenant_id, tenant_name, effective_tenant_id, is_inner_sql, user_name
 ORDER BY n DESC;
SELECT tenant_id, effective_tenant_id, is_inner_sql, user_name, db_name, LEFT(query_sql, 120) AS query_sql_head
  FROM oceanbase.GV$OB_SQL_AUDIT
 WHERE tenant_id = 1
 ORDER BY request_time DESC
 LIMIT 8;
