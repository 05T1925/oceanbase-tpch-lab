SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 2.3.4 嵌套查询 vs 连接查询（金表，有统计信息）。
-- 要求 (2)：客户 key 为 10 的订单的订单总价（预期 22 单；客户 10 不是 3 的倍数，有订单）——任务卡推荐；
-- 要求 (1)：供应商 1002 供应的零件名（预期 80 件；p_name 全表单值，A1，结果只能看行数）。
-- 讨论一对多：IN 子查询在"多"的一侧时，改写成连接要 DISTINCT（否则重复）；用"有大额订单（> 350000）的客户"演示。
-- 现成证据（E4）：CASE 中的相关子查询走 SUBPLAN FILTER 63.5 s，改写为 LEFT JOIN 后 0.038 s（logs/exp01/01b_c7_correlated_variant.log）。
-- 计时：sql/exp08/timing/t8341_nested_join.sql。
SET ob_query_timeout = 600000000;

-- ===== (2) custkey = 10 =====
SELECT o_orderkey, o_totalprice FROM orders WHERE o_custkey IN (SELECT c_custkey FROM customer WHERE c_custkey = 10) ORDER BY o_orderkey;
SELECT 'in' AS w, COUNT(*) AS n, SUM(o_totalprice) AS s FROM orders WHERE o_custkey IN (SELECT c_custkey FROM customer WHERE c_custkey = 10)
UNION ALL SELECT 'join', COUNT(*), SUM(o.o_totalprice) FROM orders o, customer c WHERE c.c_custkey = 10 AND o.o_custkey = c.c_custkey
UNION ALL SELECT 'exists', COUNT(*), SUM(o.o_totalprice) FROM orders o WHERE EXISTS (SELECT 1 FROM customer c WHERE c.c_custkey = 10 AND c.c_custkey = o.o_custkey);
EXPLAIN SELECT o_totalprice FROM orders WHERE o_custkey IN (SELECT c_custkey FROM customer WHERE c_custkey = 10);
EXPLAIN SELECT o.o_totalprice FROM orders o, customer c WHERE c.c_custkey = 10 AND o.o_custkey = c.c_custkey;
EXPLAIN SELECT o.o_totalprice FROM orders o WHERE EXISTS (SELECT 1 FROM customer c WHERE c.c_custkey = 10 AND c.c_custkey = o.o_custkey);
-- 改写过程看 Outline Data（子查询提升、等值传递）
EXPLAIN OUTLINE SELECT o_totalprice FROM orders WHERE o_custkey IN (SELECT c_custkey FROM customer WHERE c_custkey = 10);
-- 不允许提升时（NO_UNNEST 写在子查询里）：子查询按 SUBPLAN FILTER 执行
EXPLAIN SELECT o_totalprice FROM orders WHERE o_custkey IN (SELECT /*+ NO_UNNEST */ c_custkey FROM customer WHERE c_custkey = 10);
-- 子查询里不带常量、条件在外层时（客户名）：
EXPLAIN SELECT o_totalprice FROM orders WHERE o_custkey IN (SELECT c_custkey FROM customer WHERE c_name = 'Customer#000000010');
EXPLAIN SELECT o.o_totalprice FROM orders o, customer c WHERE c.c_name = 'Customer#000000010' AND o.o_custkey = c.c_custkey;

-- ===== (1) suppkey = 1002 =====
SELECT 'in' AS w, COUNT(*) AS n, COUNT(DISTINCT A.p_partkey) AS parts, COUNT(DISTINCT A.p_name) AS names
  FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002)
UNION ALL
SELECT 'join', COUNT(*), COUNT(DISTINCT A.p_partkey), COUNT(DISTINCT A.p_name)
  FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
EXPLAIN SELECT A.p_name FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
EXPLAIN SELECT A.p_name FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;

-- ===== 一对多：有 > 350000 大额订单的客户 =====
SELECT 'in' AS w, COUNT(*) AS n FROM customer WHERE c_custkey IN (SELECT o_custkey FROM orders WHERE o_totalprice > 350000)
UNION ALL SELECT 'join', COUNT(*) FROM customer c, orders o WHERE o.o_custkey = c.c_custkey AND o.o_totalprice > 350000
UNION ALL SELECT 'join_distinct', COUNT(*) FROM (SELECT DISTINCT c.c_custkey, c.c_name FROM customer c, orders o WHERE o.o_custkey = c.c_custkey AND o.o_totalprice > 350000) t;
EXPLAIN SELECT c_custkey, c_name FROM customer WHERE c_custkey IN (SELECT o_custkey FROM orders WHERE o_totalprice > 350000);
EXPLAIN SELECT DISTINCT c.c_custkey, c.c_name FROM customer c, orders o WHERE o.o_custkey = c.c_custkey AND o.o_totalprice > 350000;
SELECT NOW() AS t234_end;
