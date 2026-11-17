SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T3.1 补充 · 计划缓存与选择度：同一条 SQL 只是常量不同，执行时却沿用了第一次的计划。
-- 起因：计时组 t733 中"优化器自选"的 o_totalprice > 400000（308 行）跑了 80～107 ms，与全表扫描一样慢，
--   而 EXPLAIN（t3b）显示它应走 idx_e07_totalprice（约 1 ms）。审计显示它的 plan_id 与 t731 中 o_totalprice > 10000 的
--   全表扫描计划相同，且第一次执行就 is_hit_plan = 1。本文件先取证，再做可复现的正反两个顺序的演示。
-- 只影响本租户的计划缓存（ALTER SYSTEM FLUSH PLAN CACHE 在 test 租户执行，只清本租户），不改任何参数。
SET ob_query_timeout = 600000000;

-- ① 取证：两组计时里"自选"写法的审计记录（同一参数化文本 → 同一 plan_id）
SELECT plan_id, is_hit_plan, ROUND(elapsed_time / 1000, 2) AS elapsed_ms, SUBSTR(query_sql, 1, 96) AS query_sql
  FROM oceanbase.GV$OB_SQL_AUDIT
 WHERE query_sql LIKE 'SELECT /* T731-C r%' OR query_sql LIKE 'SELECT /* T733-C r%'
 ORDER BY request_time;
-- 计划缓存里的那条计划：参数化后的语句（常量变成 ?）、命中次数、是否全表扫描、是否"绑定变量敏感"
SELECT plan_id, statement, executions, hit_count, table_scan, is_bind_sensitive, is_bind_aware, ROUND(avg_exe_usec / 1000, 2) AS avg_ms
  FROM oceanbase.GV$OB_PLAN_CACHE_PLAN_STAT
 WHERE statement LIKE '%COUNT(o_comment) FROM e07_orders WHERE o_totalprice >%';

-- ② 演示 A：先执行 > 400000（选择度 0.10%）→ 缓存的是索引计划；再执行 > 10000（97.9%）→ 沿用索引计划，大量回表
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT /* PC-A1 */ COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 400000;
SELECT /* PC-A2 */ COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 10000;
SELECT /* PC-A2 */ COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 10000;
SELECT plan_id, is_hit_plan, ROUND(elapsed_time / 1000, 2) AS elapsed_ms, SUBSTR(query_sql, 1, 80) AS query_sql
  FROM oceanbase.GV$OB_SQL_AUDIT WHERE sid = CONNECTION_ID() AND query_sql LIKE 'SELECT /* PC-A%' ORDER BY request_time;
SELECT plan_id, statement, executions, table_scan FROM oceanbase.GV$OB_PLAN_CACHE_PLAN_STAT
 WHERE statement LIKE '%COUNT(o_comment) FROM e07_orders WHERE o_totalprice >%';
-- 缓存中这条计划的算子（实际执行的计划，不是 EXPLAIN 现场重新优化的计划）
SELECT e.plan_line_id, e.operator, e.name, e.rows, e.cost
  FROM oceanbase.GV$OB_PLAN_CACHE_PLAN_EXPLAIN e
  JOIN oceanbase.GV$OB_PLAN_CACHE_PLAN_STAT s ON s.tenant_id = e.tenant_id AND s.svr_ip = e.svr_ip AND s.svr_port = e.svr_port AND s.plan_id = e.plan_id
 WHERE s.statement LIKE '%COUNT(o_comment) FROM e07_orders WHERE o_totalprice >%' ORDER BY e.plan_line_id;

-- ③ 演示 B：顺序反过来——先 > 10000 → 缓存全表扫描计划；再 > 400000 → 沿用全表扫描
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT /* PC-B1 */ COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 10000;
SELECT /* PC-B2 */ COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 400000;
SELECT /* PC-B2 */ COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 400000;
SELECT plan_id, is_hit_plan, ROUND(elapsed_time / 1000, 2) AS elapsed_ms, SUBSTR(query_sql, 1, 80) AS query_sql
  FROM oceanbase.GV$OB_SQL_AUDIT WHERE sid = CONNECTION_ID() AND query_sql LIKE 'SELECT /* PC-B%' ORDER BY request_time;
SELECT e.plan_line_id, e.operator, e.name, e.rows, e.cost
  FROM oceanbase.GV$OB_PLAN_CACHE_PLAN_EXPLAIN e
  JOIN oceanbase.GV$OB_PLAN_CACHE_PLAN_STAT s ON s.tenant_id = e.tenant_id AND s.svr_ip = e.svr_ip AND s.svr_port = e.svr_port AND s.plan_id = e.plan_id
 WHERE s.statement LIKE '%COUNT(o_comment) FROM e07_orders WHERE o_totalprice >%' ORDER BY e.plan_line_id;

-- ④ 对策之一：对选择度差异大的语句不用缓存计划（每次按实际常量重新优化）
SELECT /*+ USE_PLAN_CACHE(NONE) */ /* PC-C1 */ COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 400000;
SELECT /*+ USE_PLAN_CACHE(NONE) */ /* PC-C2 */ COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 10000;
SELECT plan_id, is_hit_plan, ROUND(elapsed_time / 1000, 2) AS elapsed_ms, SUBSTR(query_sql, 1, 100) AS query_sql
  FROM oceanbase.GV$OB_SQL_AUDIT WHERE sid = CONNECTION_ID() AND query_sql LIKE '%/* PC-C%' AND query_sql NOT LIKE '%GV$OB_SQL_AUDIT%' ORDER BY request_time;
-- 收尾：清空本租户计划缓存，避免本演示留下的计划影响后续计时
ALTER SYSTEM FLUSH PLAN CACHE;
