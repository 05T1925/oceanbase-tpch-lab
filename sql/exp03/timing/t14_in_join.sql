-- 第 3 章 · 计时组 t14_in_join：查询 14：IN 子查询 vs 多表连接 + DISTINCT（明细折扣 < 0.01 的订单 key 与客户名）
-- 由 sql/exp03/timing/gen_timing_sql.py 生成；运行：bash sql/exp03/timing/run_timing.sh sql/exp03/timing/t14_in_join.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
SELECT CONNECTION_ID() AS session_id;

SELECT /* T14-A r0 in_subquery */ o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey WHERE o.o_orderkey IN (SELECT l_orderkey FROM lineitem WHERE l_discount < 0.01);
SELECT /* T14-B r0 join_distinct */ DISTINCT o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey JOIN lineitem l ON l.l_orderkey = o.o_orderkey WHERE l.l_discount < 0.01;
SELECT /* T14-A r1 in_subquery */ o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey WHERE o.o_orderkey IN (SELECT l_orderkey FROM lineitem WHERE l_discount < 0.01);
SELECT /* T14-B r1 join_distinct */ DISTINCT o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey JOIN lineitem l ON l.l_orderkey = o.o_orderkey WHERE l.l_discount < 0.01;
SELECT /* T14-A r2 in_subquery */ o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey WHERE o.o_orderkey IN (SELECT l_orderkey FROM lineitem WHERE l_discount < 0.01);
SELECT /* T14-B r2 join_distinct */ DISTINCT o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey JOIN lineitem l ON l.l_orderkey = o.o_orderkey WHERE l.l_discount < 0.01;
SELECT /* T14-A r3 in_subquery */ o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey WHERE o.o_orderkey IN (SELECT l_orderkey FROM lineitem WHERE l_discount < 0.01);
SELECT /* T14-B r3 join_distinct */ DISTINCT o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey JOIN lineitem l ON l.l_orderkey = o.o_orderkey WHERE l.l_discount < 0.01;
SELECT /* T14-A r4 in_subquery */ o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey WHERE o.o_orderkey IN (SELECT l_orderkey FROM lineitem WHERE l_discount < 0.01);
SELECT /* T14-B r4 join_distinct */ DISTINCT o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey JOIN lineitem l ON l.l_orderkey = o.o_orderkey WHERE l.l_discount < 0.01;
SELECT /* T14-A r5 in_subquery */ o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey WHERE o.o_orderkey IN (SELECT l_orderkey FROM lineitem WHERE l_discount < 0.01);
SELECT /* T14-B r5 join_distinct */ DISTINCT o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey JOIN lineitem l ON l.l_orderkey = o.o_orderkey WHERE l.l_discount < 0.01;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       elapsed_time, execute_time, return_rows, plan_type, is_hit_plan
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T14', '-%')
  ORDER BY request_time;
