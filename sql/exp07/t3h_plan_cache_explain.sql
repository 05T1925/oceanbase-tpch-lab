SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T3.1 补充（接 t3g_plan_cache）：t3g 里把 GV$OB_PLAN_CACHE_PLAN_EXPLAIN 与 PLAN_STAT 做 JOIN 查不到行（Empty set）——
-- 该虚拟表要求在 WHERE 中直接给出 tenant_id / svr_ip / svr_port / plan_id。这里先把 plan_id 取到变量，再查缓存中计划的算子。
SET ob_query_timeout = 600000000;

-- 顺序 A：先 > 400000 → 缓存索引计划；> 10000 沿用它
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT /* PCX-A1 */ COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 400000;
SELECT /* PCX-A2 */ COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 10000;
SELECT plan_id, executions, hit_count, table_scan INTO @pid, @exe, @hit, @ts FROM oceanbase.GV$OB_PLAN_CACHE_PLAN_STAT
 WHERE statement LIKE '%COUNT(o_comment) FROM e07_orders WHERE o_totalprice >%' LIMIT 1;
SELECT @pid AS plan_id, @exe AS executions, @hit AS hit_count, @ts AS table_scan;
SELECT plan_line_id, operator, name, rows, cost FROM oceanbase.GV$OB_PLAN_CACHE_PLAN_EXPLAIN
 WHERE tenant_id = EFFECTIVE_TENANT_ID() AND svr_ip = '127.0.0.1' AND svr_port = 2882 AND plan_id = @pid ORDER BY plan_line_id;

-- 顺序 B：先 > 10000 → 缓存全表扫描计划；> 400000 沿用它
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT /* PCX-B1 */ COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 10000;
SELECT /* PCX-B2 */ COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 400000;
SELECT plan_id, executions, hit_count, table_scan INTO @pid, @exe, @hit, @ts FROM oceanbase.GV$OB_PLAN_CACHE_PLAN_STAT
 WHERE statement LIKE '%COUNT(o_comment) FROM e07_orders WHERE o_totalprice >%' LIMIT 1;
SELECT @pid AS plan_id, @exe AS executions, @hit AS hit_count, @ts AS table_scan;
SELECT plan_line_id, operator, name, rows, cost FROM oceanbase.GV$OB_PLAN_CACHE_PLAN_EXPLAIN
 WHERE tenant_id = EFFECTIVE_TENANT_ID() AND svr_ip = '127.0.0.1' AND svr_port = 2882 AND plan_id = @pid ORDER BY plan_line_id;
SELECT plan_id, is_hit_plan, ROUND(elapsed_time / 1000, 2) AS elapsed_ms, SUBSTR(query_sql, 1, 80) AS query_sql
  FROM oceanbase.GV$OB_SQL_AUDIT WHERE sid = CONNECTION_ID() AND query_sql LIKE 'SELECT /* PCX-%' ORDER BY request_time;
ALTER SYSTEM FLUSH PLAN CACHE;
