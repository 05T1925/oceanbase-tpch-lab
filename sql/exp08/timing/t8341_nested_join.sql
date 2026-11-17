-- 第 8 章 · 计时组 t8341_nested_join：2.3.4 嵌套 vs 连接：客户 10 的订单总价（22 单）、供应商 1002 的零件（80 件）、一对多（大额订单 > 350000 的客户 2224 个）
-- A IN / B JOIN / C EXISTS（三者计划相同）/ D IN + NO_UNNEST（SUBPLAN FILTER 逐行）；E、F 供应商 1002；G IN（半连接）/ H JOIN + DISTINCT
-- 由 sql/exp08/timing/gen_timing.py 生成；运行：bash sql/exp08/timing/run_timing.sh sql/exp08/timing/t8341_nested_join.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存（E23⑦：同形语句只差常量时共享第一次生成的计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT /* T8341-A r0 cust10_in */ COUNT(*), SUM(o_totalprice) FROM orders WHERE o_custkey IN (SELECT c_custkey FROM customer WHERE c_custkey = 10);
SELECT /* T8341-B r0 cust10_join */ COUNT(*), SUM(o.o_totalprice) FROM orders o, customer c WHERE c.c_custkey = 10 AND o.o_custkey = c.c_custkey;
SELECT /* T8341-C r0 cust10_exists */ COUNT(*), SUM(o.o_totalprice) FROM orders o WHERE EXISTS (SELECT 1 FROM customer c WHERE c.c_custkey = 10 AND c.c_custkey = o.o_custkey);
SELECT /* T8341-D r0 cust10_in_nounnest */ COUNT(*), SUM(o_totalprice) FROM orders WHERE o_custkey IN (SELECT /*+ NO_UNNEST */ c_custkey FROM customer WHERE c_custkey = 10);
SELECT /* T8341-E r0 supp1002_in */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
SELECT /* T8341-F r0 supp1002_join */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
SELECT /* T8341-G r0 onemany_in */ COUNT(*), SUM(c_custkey) FROM customer WHERE c_custkey IN (SELECT o_custkey FROM orders WHERE o_totalprice > 350000);
SELECT /* T8341-H r0 onemany_join_distinct */ COUNT(*), SUM(c_custkey) FROM (SELECT DISTINCT c.c_custkey, c.c_name FROM customer c, orders o WHERE o.o_custkey = c.c_custkey AND o.o_totalprice > 350000) t;
SELECT /* T8341-A r1 cust10_in */ COUNT(*), SUM(o_totalprice) FROM orders WHERE o_custkey IN (SELECT c_custkey FROM customer WHERE c_custkey = 10);
SELECT /* T8341-B r1 cust10_join */ COUNT(*), SUM(o.o_totalprice) FROM orders o, customer c WHERE c.c_custkey = 10 AND o.o_custkey = c.c_custkey;
SELECT /* T8341-C r1 cust10_exists */ COUNT(*), SUM(o.o_totalprice) FROM orders o WHERE EXISTS (SELECT 1 FROM customer c WHERE c.c_custkey = 10 AND c.c_custkey = o.o_custkey);
SELECT /* T8341-D r1 cust10_in_nounnest */ COUNT(*), SUM(o_totalprice) FROM orders WHERE o_custkey IN (SELECT /*+ NO_UNNEST */ c_custkey FROM customer WHERE c_custkey = 10);
SELECT /* T8341-E r1 supp1002_in */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
SELECT /* T8341-F r1 supp1002_join */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
SELECT /* T8341-G r1 onemany_in */ COUNT(*), SUM(c_custkey) FROM customer WHERE c_custkey IN (SELECT o_custkey FROM orders WHERE o_totalprice > 350000);
SELECT /* T8341-H r1 onemany_join_distinct */ COUNT(*), SUM(c_custkey) FROM (SELECT DISTINCT c.c_custkey, c.c_name FROM customer c, orders o WHERE o.o_custkey = c.c_custkey AND o.o_totalprice > 350000) t;
SELECT /* T8341-A r2 cust10_in */ COUNT(*), SUM(o_totalprice) FROM orders WHERE o_custkey IN (SELECT c_custkey FROM customer WHERE c_custkey = 10);
SELECT /* T8341-B r2 cust10_join */ COUNT(*), SUM(o.o_totalprice) FROM orders o, customer c WHERE c.c_custkey = 10 AND o.o_custkey = c.c_custkey;
SELECT /* T8341-C r2 cust10_exists */ COUNT(*), SUM(o.o_totalprice) FROM orders o WHERE EXISTS (SELECT 1 FROM customer c WHERE c.c_custkey = 10 AND c.c_custkey = o.o_custkey);
SELECT /* T8341-D r2 cust10_in_nounnest */ COUNT(*), SUM(o_totalprice) FROM orders WHERE o_custkey IN (SELECT /*+ NO_UNNEST */ c_custkey FROM customer WHERE c_custkey = 10);
SELECT /* T8341-E r2 supp1002_in */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
SELECT /* T8341-F r2 supp1002_join */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
SELECT /* T8341-G r2 onemany_in */ COUNT(*), SUM(c_custkey) FROM customer WHERE c_custkey IN (SELECT o_custkey FROM orders WHERE o_totalprice > 350000);
SELECT /* T8341-H r2 onemany_join_distinct */ COUNT(*), SUM(c_custkey) FROM (SELECT DISTINCT c.c_custkey, c.c_name FROM customer c, orders o WHERE o.o_custkey = c.c_custkey AND o.o_totalprice > 350000) t;
SELECT /* T8341-A r3 cust10_in */ COUNT(*), SUM(o_totalprice) FROM orders WHERE o_custkey IN (SELECT c_custkey FROM customer WHERE c_custkey = 10);
SELECT /* T8341-B r3 cust10_join */ COUNT(*), SUM(o.o_totalprice) FROM orders o, customer c WHERE c.c_custkey = 10 AND o.o_custkey = c.c_custkey;
SELECT /* T8341-C r3 cust10_exists */ COUNT(*), SUM(o.o_totalprice) FROM orders o WHERE EXISTS (SELECT 1 FROM customer c WHERE c.c_custkey = 10 AND c.c_custkey = o.o_custkey);
SELECT /* T8341-D r3 cust10_in_nounnest */ COUNT(*), SUM(o_totalprice) FROM orders WHERE o_custkey IN (SELECT /*+ NO_UNNEST */ c_custkey FROM customer WHERE c_custkey = 10);
SELECT /* T8341-E r3 supp1002_in */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
SELECT /* T8341-F r3 supp1002_join */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
SELECT /* T8341-G r3 onemany_in */ COUNT(*), SUM(c_custkey) FROM customer WHERE c_custkey IN (SELECT o_custkey FROM orders WHERE o_totalprice > 350000);
SELECT /* T8341-H r3 onemany_join_distinct */ COUNT(*), SUM(c_custkey) FROM (SELECT DISTINCT c.c_custkey, c.c_name FROM customer c, orders o WHERE o.o_custkey = c.c_custkey AND o.o_totalprice > 350000) t;
SELECT /* T8341-A r4 cust10_in */ COUNT(*), SUM(o_totalprice) FROM orders WHERE o_custkey IN (SELECT c_custkey FROM customer WHERE c_custkey = 10);
SELECT /* T8341-B r4 cust10_join */ COUNT(*), SUM(o.o_totalprice) FROM orders o, customer c WHERE c.c_custkey = 10 AND o.o_custkey = c.c_custkey;
SELECT /* T8341-C r4 cust10_exists */ COUNT(*), SUM(o.o_totalprice) FROM orders o WHERE EXISTS (SELECT 1 FROM customer c WHERE c.c_custkey = 10 AND c.c_custkey = o.o_custkey);
SELECT /* T8341-D r4 cust10_in_nounnest */ COUNT(*), SUM(o_totalprice) FROM orders WHERE o_custkey IN (SELECT /*+ NO_UNNEST */ c_custkey FROM customer WHERE c_custkey = 10);
SELECT /* T8341-E r4 supp1002_in */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
SELECT /* T8341-F r4 supp1002_join */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
SELECT /* T8341-G r4 onemany_in */ COUNT(*), SUM(c_custkey) FROM customer WHERE c_custkey IN (SELECT o_custkey FROM orders WHERE o_totalprice > 350000);
SELECT /* T8341-H r4 onemany_join_distinct */ COUNT(*), SUM(c_custkey) FROM (SELECT DISTINCT c.c_custkey, c.c_name FROM customer c, orders o WHERE o.o_custkey = c.c_custkey AND o.o_totalprice > 350000) t;
SELECT /* T8341-A r5 cust10_in */ COUNT(*), SUM(o_totalprice) FROM orders WHERE o_custkey IN (SELECT c_custkey FROM customer WHERE c_custkey = 10);
SELECT /* T8341-B r5 cust10_join */ COUNT(*), SUM(o.o_totalprice) FROM orders o, customer c WHERE c.c_custkey = 10 AND o.o_custkey = c.c_custkey;
SELECT /* T8341-C r5 cust10_exists */ COUNT(*), SUM(o.o_totalprice) FROM orders o WHERE EXISTS (SELECT 1 FROM customer c WHERE c.c_custkey = 10 AND c.c_custkey = o.o_custkey);
SELECT /* T8341-D r5 cust10_in_nounnest */ COUNT(*), SUM(o_totalprice) FROM orders WHERE o_custkey IN (SELECT /*+ NO_UNNEST */ c_custkey FROM customer WHERE c_custkey = 10);
SELECT /* T8341-E r5 supp1002_in */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002);
SELECT /* T8341-F r5 supp1002_join */ COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey;
SELECT /* T8341-G r5 onemany_in */ COUNT(*), SUM(c_custkey) FROM customer WHERE c_custkey IN (SELECT o_custkey FROM orders WHERE o_totalprice > 350000);
SELECT /* T8341-H r5 onemany_join_distinct */ COUNT(*), SUM(c_custkey) FROM (SELECT DISTINCT c.c_custkey, c.c_name FROM customer c, orders o WHERE o.o_custkey = c.c_custkey AND o.o_totalprice > 350000) t;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒；plan_id 相同即同一个缓存计划，is_hit_plan=1 为命中缓存）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       plan_id, is_hit_plan, elapsed_time, execute_time, return_rows, plan_type
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T8341', '-%')
  ORDER BY request_time;
