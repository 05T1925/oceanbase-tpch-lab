SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 2.3.4 补充：T8341 的 E（IN，plan_id 7433，73 ms）与 F（JOIN，plan_id 7435，7.3 ms）EXPLAIN 相同但实测差 10 倍。
-- 查计划缓存里实际执行的计划（GV$OB_PLAN_CACHE_PLAN_EXPLAIN 须在 WHERE 中直接给出 tenant_id / svr_ip / svr_port / plan_id，ENV §14），
-- 以及两条语句在缓存中的统计（执行次数、平均耗时、是否全表扫描）。
SELECT plan_id, executions, ROUND(elapsed_time / executions) AS avg_elapsed_us, table_scan, outline_id, SUBSTR(statement, 1, 100) AS stmt
  FROM oceanbase.GV$OB_PLAN_CACHE_PLAN_STAT WHERE tenant_id = 1002 AND plan_id IN (7433, 7435);
SELECT plan_id, plan_line_id, operator, name, rows, cost FROM oceanbase.GV$OB_PLAN_CACHE_PLAN_EXPLAIN
 WHERE tenant_id = 1002 AND svr_ip = '127.0.0.1' AND svr_port = 2882 AND plan_id = 7433 ORDER BY plan_line_id;
SELECT plan_id, plan_line_id, operator, name, rows, cost FROM oceanbase.GV$OB_PLAN_CACHE_PLAN_EXPLAIN
 WHERE tenant_id = 1002 AND svr_ip = '127.0.0.1' AND svr_port = 2882 AND plan_id = 7435 ORDER BY plan_line_id;
SELECT NOW() AS t234c_end;
