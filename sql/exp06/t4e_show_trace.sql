SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T4 ④ SHOW TRACE：一条正常查询与一条慢查询的阶段耗时树（test 租户，只读金表）
--   bash scripts/run_sql.sh sql/exp06/t4e_show_trace.sql
--   会话级 ob_enable_show_trace = 1 后，SHOW TRACE 显示上一条语句的全链路 span（com_query_process → sql_compile → … ）。
--   run_sql.sh 已带 --default-character-set=utf8mb4（树形线条不再显示成 ???）。
--   慢查询：lineitem 全表按 l_suppkey 分组（2000 组）+ 排序，无可用索引。
-- ============================================================================
SET ob_query_timeout = 600000000;
SET ob_enable_show_trace = 1;
SELECT COUNT(*) AS t4e_normal, SUM(o_totalprice) AS total FROM orders WHERE o_orderkey BETWEEN 1 AND 1000;
SHOW TRACE;
SELECT l_suppkey, COUNT(*) AS t4e_slow, SUM(l_extendedprice * (1 - l_discount)) AS revenue
  FROM lineitem GROUP BY l_suppkey ORDER BY revenue DESC LIMIT 5;
SHOW TRACE;
SET ob_enable_show_trace = 0;
