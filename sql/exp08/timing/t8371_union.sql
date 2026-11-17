-- 第 8 章 · 计时组 t8371_union：2.3.7 UNION vs UNION ALL：(1) part ∪ partsupp 的零件 key（40000 / 200000）；(2) customer ∪ orders 的客户 key（30000 / 330000）
-- 包成 COUNT + SUM：只比较去重本身的代价，不含把 20～33 万行传回客户端的开销
-- 由 sql/exp08/timing/gen_timing.py 生成；运行：bash sql/exp08/timing/run_timing.sh sql/exp08/timing/t8371_union.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存（E23⑦：同形语句只差常量时共享第一次生成的计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT /* T8371-A r0 part_union */ COUNT(*), SUM(k) FROM (SELECT p_partkey AS k FROM part UNION SELECT ps_partkey FROM partsupp) t;
SELECT /* T8371-B r0 part_union_all */ COUNT(*), SUM(k) FROM (SELECT p_partkey AS k FROM part UNION ALL SELECT ps_partkey FROM partsupp) t;
SELECT /* T8371-C r0 cust_union */ COUNT(*), SUM(k) FROM (SELECT c_custkey AS k FROM customer UNION SELECT o_custkey FROM orders) t;
SELECT /* T8371-D r0 cust_union_all */ COUNT(*), SUM(k) FROM (SELECT c_custkey AS k FROM customer UNION ALL SELECT o_custkey FROM orders) t;
SELECT /* T8371-A r1 part_union */ COUNT(*), SUM(k) FROM (SELECT p_partkey AS k FROM part UNION SELECT ps_partkey FROM partsupp) t;
SELECT /* T8371-B r1 part_union_all */ COUNT(*), SUM(k) FROM (SELECT p_partkey AS k FROM part UNION ALL SELECT ps_partkey FROM partsupp) t;
SELECT /* T8371-C r1 cust_union */ COUNT(*), SUM(k) FROM (SELECT c_custkey AS k FROM customer UNION SELECT o_custkey FROM orders) t;
SELECT /* T8371-D r1 cust_union_all */ COUNT(*), SUM(k) FROM (SELECT c_custkey AS k FROM customer UNION ALL SELECT o_custkey FROM orders) t;
SELECT /* T8371-A r2 part_union */ COUNT(*), SUM(k) FROM (SELECT p_partkey AS k FROM part UNION SELECT ps_partkey FROM partsupp) t;
SELECT /* T8371-B r2 part_union_all */ COUNT(*), SUM(k) FROM (SELECT p_partkey AS k FROM part UNION ALL SELECT ps_partkey FROM partsupp) t;
SELECT /* T8371-C r2 cust_union */ COUNT(*), SUM(k) FROM (SELECT c_custkey AS k FROM customer UNION SELECT o_custkey FROM orders) t;
SELECT /* T8371-D r2 cust_union_all */ COUNT(*), SUM(k) FROM (SELECT c_custkey AS k FROM customer UNION ALL SELECT o_custkey FROM orders) t;
SELECT /* T8371-A r3 part_union */ COUNT(*), SUM(k) FROM (SELECT p_partkey AS k FROM part UNION SELECT ps_partkey FROM partsupp) t;
SELECT /* T8371-B r3 part_union_all */ COUNT(*), SUM(k) FROM (SELECT p_partkey AS k FROM part UNION ALL SELECT ps_partkey FROM partsupp) t;
SELECT /* T8371-C r3 cust_union */ COUNT(*), SUM(k) FROM (SELECT c_custkey AS k FROM customer UNION SELECT o_custkey FROM orders) t;
SELECT /* T8371-D r3 cust_union_all */ COUNT(*), SUM(k) FROM (SELECT c_custkey AS k FROM customer UNION ALL SELECT o_custkey FROM orders) t;
SELECT /* T8371-A r4 part_union */ COUNT(*), SUM(k) FROM (SELECT p_partkey AS k FROM part UNION SELECT ps_partkey FROM partsupp) t;
SELECT /* T8371-B r4 part_union_all */ COUNT(*), SUM(k) FROM (SELECT p_partkey AS k FROM part UNION ALL SELECT ps_partkey FROM partsupp) t;
SELECT /* T8371-C r4 cust_union */ COUNT(*), SUM(k) FROM (SELECT c_custkey AS k FROM customer UNION SELECT o_custkey FROM orders) t;
SELECT /* T8371-D r4 cust_union_all */ COUNT(*), SUM(k) FROM (SELECT c_custkey AS k FROM customer UNION ALL SELECT o_custkey FROM orders) t;
SELECT /* T8371-A r5 part_union */ COUNT(*), SUM(k) FROM (SELECT p_partkey AS k FROM part UNION SELECT ps_partkey FROM partsupp) t;
SELECT /* T8371-B r5 part_union_all */ COUNT(*), SUM(k) FROM (SELECT p_partkey AS k FROM part UNION ALL SELECT ps_partkey FROM partsupp) t;
SELECT /* T8371-C r5 cust_union */ COUNT(*), SUM(k) FROM (SELECT c_custkey AS k FROM customer UNION SELECT o_custkey FROM orders) t;
SELECT /* T8371-D r5 cust_union_all */ COUNT(*), SUM(k) FROM (SELECT c_custkey AS k FROM customer UNION ALL SELECT o_custkey FROM orders) t;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒；plan_id 相同即同一个缓存计划，is_hit_plan=1 为命中缓存）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       plan_id, is_hit_plan, elapsed_time, execute_time, return_rows, plan_type
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T8371', '-%')
  ORDER BY request_time;
