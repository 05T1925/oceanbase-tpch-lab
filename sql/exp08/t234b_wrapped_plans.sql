SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 2.3.4 补充：计时组 T8341 中 E（IN）73 ms、F（JOIN）7.3 ms 相差 10 倍，而 t234 中两条原句的计划相同。
-- 计时用的是包装写法（COUNT(*), COUNT(DISTINCT p_name)），这里 EXPLAIN 包装后的语句，核对包装是否改变了计划（方法论 5）。
SET ob_query_timeout = 600000000;
EXPLAIN SELECT COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
EXPLAIN SELECT COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
-- 不带 COUNT(DISTINCT) 的包装
EXPLAIN SELECT COUNT(*) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
EXPLAIN SELECT COUNT(*) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
-- 计时组 A～C、G、H 的包装写法
EXPLAIN SELECT COUNT(*), SUM(o_totalprice) FROM orders WHERE o_custkey IN (SELECT c_custkey FROM customer WHERE c_custkey = 10);
EXPLAIN SELECT COUNT(*), SUM(c_custkey) FROM customer WHERE c_custkey IN (SELECT o_custkey FROM orders WHERE o_totalprice > 350000);
EXPLAIN SELECT COUNT(*), SUM(c_custkey) FROM (SELECT DISTINCT c.c_custkey, c.c_name FROM customer c, orders o WHERE o.o_custkey = c.c_custkey AND o.o_totalprice > 350000) t;
SELECT NOW() AS t234b_end;
