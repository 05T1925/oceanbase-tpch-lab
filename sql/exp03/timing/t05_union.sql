-- 第 3 章 · 计时组 t05_union：查询 5：UNION ALL vs UNION（发货日期 < 2016-01-01 或 数量 > 100）
-- 由 sql/exp03/timing/gen_timing_sql.py 生成；运行：bash sql/exp03/timing/run_timing.sh sql/exp03/timing/t05_union.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
SELECT CONNECTION_ID() AS session_id;

SELECT /* T05-A r0 union_all */ l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION ALL SELECT l_orderkey FROM lineitem WHERE l_quantity > 100;
SELECT /* T05-B r0 union */ l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION SELECT l_orderkey FROM lineitem WHERE l_quantity > 100;
SELECT /* T05-C r0 count_union_all */ COUNT(*) FROM (SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION ALL SELECT l_orderkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-D r0 count_union */ COUNT(*) FROM (SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION SELECT l_orderkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-E r0 count_union_all_suppkey */ COUNT(*) FROM (SELECT l_suppkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION ALL SELECT l_suppkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-F r0 count_union_suppkey */ COUNT(*) FROM (SELECT l_suppkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION SELECT l_suppkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-A r1 union_all */ l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION ALL SELECT l_orderkey FROM lineitem WHERE l_quantity > 100;
SELECT /* T05-B r1 union */ l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION SELECT l_orderkey FROM lineitem WHERE l_quantity > 100;
SELECT /* T05-C r1 count_union_all */ COUNT(*) FROM (SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION ALL SELECT l_orderkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-D r1 count_union */ COUNT(*) FROM (SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION SELECT l_orderkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-E r1 count_union_all_suppkey */ COUNT(*) FROM (SELECT l_suppkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION ALL SELECT l_suppkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-F r1 count_union_suppkey */ COUNT(*) FROM (SELECT l_suppkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION SELECT l_suppkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-A r2 union_all */ l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION ALL SELECT l_orderkey FROM lineitem WHERE l_quantity > 100;
SELECT /* T05-B r2 union */ l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION SELECT l_orderkey FROM lineitem WHERE l_quantity > 100;
SELECT /* T05-C r2 count_union_all */ COUNT(*) FROM (SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION ALL SELECT l_orderkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-D r2 count_union */ COUNT(*) FROM (SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION SELECT l_orderkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-E r2 count_union_all_suppkey */ COUNT(*) FROM (SELECT l_suppkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION ALL SELECT l_suppkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-F r2 count_union_suppkey */ COUNT(*) FROM (SELECT l_suppkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION SELECT l_suppkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-A r3 union_all */ l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION ALL SELECT l_orderkey FROM lineitem WHERE l_quantity > 100;
SELECT /* T05-B r3 union */ l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION SELECT l_orderkey FROM lineitem WHERE l_quantity > 100;
SELECT /* T05-C r3 count_union_all */ COUNT(*) FROM (SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION ALL SELECT l_orderkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-D r3 count_union */ COUNT(*) FROM (SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION SELECT l_orderkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-E r3 count_union_all_suppkey */ COUNT(*) FROM (SELECT l_suppkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION ALL SELECT l_suppkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-F r3 count_union_suppkey */ COUNT(*) FROM (SELECT l_suppkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION SELECT l_suppkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-A r4 union_all */ l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION ALL SELECT l_orderkey FROM lineitem WHERE l_quantity > 100;
SELECT /* T05-B r4 union */ l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION SELECT l_orderkey FROM lineitem WHERE l_quantity > 100;
SELECT /* T05-C r4 count_union_all */ COUNT(*) FROM (SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION ALL SELECT l_orderkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-D r4 count_union */ COUNT(*) FROM (SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION SELECT l_orderkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-E r4 count_union_all_suppkey */ COUNT(*) FROM (SELECT l_suppkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION ALL SELECT l_suppkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-F r4 count_union_suppkey */ COUNT(*) FROM (SELECT l_suppkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION SELECT l_suppkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-A r5 union_all */ l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION ALL SELECT l_orderkey FROM lineitem WHERE l_quantity > 100;
SELECT /* T05-B r5 union */ l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION SELECT l_orderkey FROM lineitem WHERE l_quantity > 100;
SELECT /* T05-C r5 count_union_all */ COUNT(*) FROM (SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION ALL SELECT l_orderkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-D r5 count_union */ COUNT(*) FROM (SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION SELECT l_orderkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-E r5 count_union_all_suppkey */ COUNT(*) FROM (SELECT l_suppkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION ALL SELECT l_suppkey FROM lineitem WHERE l_quantity > 100) t;
SELECT /* T05-F r5 count_union_suppkey */ COUNT(*) FROM (SELECT l_suppkey FROM lineitem WHERE l_shipdate < '2016-01-01' UNION SELECT l_suppkey FROM lineitem WHERE l_quantity > 100) t;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       elapsed_time, execute_time, return_rows, plan_type, is_hit_plan
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T05', '-%')
  ORDER BY request_time;
