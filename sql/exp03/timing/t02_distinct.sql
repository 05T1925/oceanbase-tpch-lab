-- 第 3 章 · 计时组 t02_distinct：查询 2：DISTINCT 去重 vs 不去重（数量 [10,50]、退货标志 N、价格 >= 10000，按价格降序）
-- 由 sql/exp03/timing/gen_timing_sql.py 生成；运行：bash sql/exp03/timing/run_timing.sh sql/exp03/timing/t02_distinct.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
SELECT CONNECTION_ID() AS session_id;

SELECT /* T02-A r0 distinct */ DISTINCT l_orderkey, l_suppkey, l_extendedprice FROM lineitem WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000 ORDER BY l_extendedprice DESC;
SELECT /* T02-B r0 no_distinct */ l_orderkey, l_suppkey, l_extendedprice FROM lineitem WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000 ORDER BY l_extendedprice DESC;
SELECT /* T02-A r1 distinct */ DISTINCT l_orderkey, l_suppkey, l_extendedprice FROM lineitem WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000 ORDER BY l_extendedprice DESC;
SELECT /* T02-B r1 no_distinct */ l_orderkey, l_suppkey, l_extendedprice FROM lineitem WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000 ORDER BY l_extendedprice DESC;
SELECT /* T02-A r2 distinct */ DISTINCT l_orderkey, l_suppkey, l_extendedprice FROM lineitem WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000 ORDER BY l_extendedprice DESC;
SELECT /* T02-B r2 no_distinct */ l_orderkey, l_suppkey, l_extendedprice FROM lineitem WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000 ORDER BY l_extendedprice DESC;
SELECT /* T02-A r3 distinct */ DISTINCT l_orderkey, l_suppkey, l_extendedprice FROM lineitem WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000 ORDER BY l_extendedprice DESC;
SELECT /* T02-B r3 no_distinct */ l_orderkey, l_suppkey, l_extendedprice FROM lineitem WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000 ORDER BY l_extendedprice DESC;
SELECT /* T02-A r4 distinct */ DISTINCT l_orderkey, l_suppkey, l_extendedprice FROM lineitem WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000 ORDER BY l_extendedprice DESC;
SELECT /* T02-B r4 no_distinct */ l_orderkey, l_suppkey, l_extendedprice FROM lineitem WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000 ORDER BY l_extendedprice DESC;
SELECT /* T02-A r5 distinct */ DISTINCT l_orderkey, l_suppkey, l_extendedprice FROM lineitem WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000 ORDER BY l_extendedprice DESC;
SELECT /* T02-B r5 no_distinct */ l_orderkey, l_suppkey, l_extendedprice FROM lineitem WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000 ORDER BY l_extendedprice DESC;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       elapsed_time, execute_time, return_rows, plan_type, is_hit_plan
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T02', '-%')
  ORDER BY request_time;
