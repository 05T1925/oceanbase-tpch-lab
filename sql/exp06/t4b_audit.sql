SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T4 ② 在 GV$OB_SQL_AUDIT 中找到 t4a 的错误 SQL（test 租户）：bash scripts/run_sql.sh sql/exp06/t4b_audit.sql
--   指导书在 sys 租户查（select * … \G）；这里列出关键字段，REQUEST_TIME 换算成会话时区（北京时间）与 UTC 并排。
--   可见范围：test 租户只能看到本租户（tenant_id 1002）的记录；sys 租户的对照见 t4b_audit_sys.sql。
--   环形队列：ob_sql_audit_percentage = 3，满后成批淘汰最旧记录（E21⑦）→ 记录当前最早一条的时间与条数。
-- ============================================================================
SELECT svr_ip, svr_port, request_id, trace_id, sid, client_ip, tenant_id, tenant_name, user_name, db_name,
       query_sql, ret_code, plan_id, is_hit_plan, elapsed_time, queue_time, get_plan_time, execute_time
  FROM oceanbase.GV$OB_SQL_AUDIT
 WHERE query_sql LIKE 'select timestamp%'
 ORDER BY request_time;
SELECT trace_id, request_time,
       USEC_TO_TIME(request_time) AS request_time_session_tz,
       CONVERT_TZ(USEC_TO_TIME(request_time), @@time_zone, '+00:00') AS request_time_utc,
       @@time_zone AS session_tz, @@system_time_zone AS system_tz
  FROM oceanbase.GV$OB_SQL_AUDIT
 WHERE query_sql LIKE 'select timestamp%'
 ORDER BY request_time;
-- 可见范围与容量
SELECT tenant_id, COUNT(*) AS audit_rows, USEC_TO_TIME(MIN(request_time)) AS oldest, USEC_TO_TIME(MAX(request_time)) AS newest
  FROM oceanbase.GV$OB_SQL_AUDIT GROUP BY tenant_id;
SELECT @@ob_sql_audit_percentage AS audit_pct;
