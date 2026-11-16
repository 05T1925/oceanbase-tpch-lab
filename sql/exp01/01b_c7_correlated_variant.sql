-- 第 1 章 · C7 的另一种写法（留作对照）：在 CASE 里用相关 EXISTS 子查询统计"有订单的客户"
-- 结果应与 01_cardinality.sql 中的 LEFT JOIN 写法完全相同（10000/0、10000/10000、10000/9999），
-- 但 OB 会对 30000 个客户逐行执行子查询，耗时显著更长（首次运行约 69 s）。本文件只为留下耗时证据。
-- 只读查询。运行：bash scripts/run_sql.sh sql/exp01/01b_c7_correlated_variant.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- 写法 1：CASE + 相关 EXISTS（慢）
SELECT c.c_custkey % 3 AS custkey_mod3, COUNT(*) AS customers,
       SUM(CASE WHEN EXISTS (SELECT 1 FROM orders o WHERE o.o_custkey = c.c_custkey) THEN 1 ELSE 0 END) AS with_orders
  FROM customer c GROUP BY c.c_custkey % 3 ORDER BY custkey_mod3;

-- 写法 2：LEFT JOIN 去重后的下单客户（快，01_cardinality.sql 采用）
SELECT c.c_custkey % 3 AS custkey_mod3, COUNT(*) AS customers, COUNT(d.o_custkey) AS with_orders
  FROM customer c LEFT JOIN (SELECT DISTINCT o_custkey FROM orders) d ON d.o_custkey = c.c_custkey
 GROUP BY c.c_custkey % 3 ORDER BY custkey_mod3;

-- 两种写法的执行计划
EXPLAIN SELECT c.c_custkey % 3 AS custkey_mod3, COUNT(*) AS customers,
       SUM(CASE WHEN EXISTS (SELECT 1 FROM orders o WHERE o.o_custkey = c.c_custkey) THEN 1 ELSE 0 END) AS with_orders
  FROM customer c GROUP BY c.c_custkey % 3 ORDER BY custkey_mod3;
EXPLAIN SELECT c.c_custkey % 3 AS custkey_mod3, COUNT(*) AS customers, COUNT(d.o_custkey) AS with_orders
  FROM customer c LEFT JOIN (SELECT DISTINCT o_custkey FROM orders) d ON d.o_custkey = c.c_custkey
 GROUP BY c.c_custkey % 3 ORDER BY custkey_mod3;
