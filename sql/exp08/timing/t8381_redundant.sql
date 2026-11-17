-- 第 8 章 · 计时组 t8381_redundant：2.3.8 FROM 中多余的表：lineitem ⋈ orders 的 DISTINCT o_custkey（19999）——无多余表 / + part / + partsupp（外键）/ 无外键副本 + partsupp / + partsupp 且 +0
-- 包成 COUNT + SUM；外键 fk_lineitem_partsupp 为 (l_partkey, l_suppkey) → partsupp，lineitem 到 part 无直接外键；F 为副本上不加多余表的基准（与 D 对照，首轮只有 A～E，已改名 superseded 保留）
-- 由 sql/exp08/timing/gen_timing.py 生成；运行：bash sql/exp08/timing/run_timing.sh sql/exp08/timing/t8381_redundant.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存（E23⑦：同形语句只差常量时共享第一次生成的计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT /* T8381-A r0 base */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders WHERE lineitem.l_orderkey = orders.o_orderkey) t;
SELECT /* T8381-B r0 plus_part */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, part WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = part.p_partkey) t;
SELECT /* T8381-C r0 plus_partsupp_fk */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = partsupp.ps_partkey AND lineitem.l_suppkey = partsupp.ps_suppkey) t;
SELECT /* T8381-D r0 e08_nofk_partsupp */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM e08_lineitem, orders, partsupp WHERE e08_lineitem.l_orderkey = orders.o_orderkey AND e08_lineitem.l_partkey = partsupp.ps_partkey AND e08_lineitem.l_suppkey = partsupp.ps_suppkey) t;
SELECT /* T8381-E r0 plus_partsupp_plus0 */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey + 0 = partsupp.ps_partkey AND lineitem.l_suppkey + 0 = partsupp.ps_suppkey) t;
SELECT /* T8381-F r0 e08_base */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM e08_lineitem, orders WHERE e08_lineitem.l_orderkey = orders.o_orderkey) t;
SELECT /* T8381-A r1 base */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders WHERE lineitem.l_orderkey = orders.o_orderkey) t;
SELECT /* T8381-B r1 plus_part */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, part WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = part.p_partkey) t;
SELECT /* T8381-C r1 plus_partsupp_fk */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = partsupp.ps_partkey AND lineitem.l_suppkey = partsupp.ps_suppkey) t;
SELECT /* T8381-D r1 e08_nofk_partsupp */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM e08_lineitem, orders, partsupp WHERE e08_lineitem.l_orderkey = orders.o_orderkey AND e08_lineitem.l_partkey = partsupp.ps_partkey AND e08_lineitem.l_suppkey = partsupp.ps_suppkey) t;
SELECT /* T8381-E r1 plus_partsupp_plus0 */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey + 0 = partsupp.ps_partkey AND lineitem.l_suppkey + 0 = partsupp.ps_suppkey) t;
SELECT /* T8381-F r1 e08_base */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM e08_lineitem, orders WHERE e08_lineitem.l_orderkey = orders.o_orderkey) t;
SELECT /* T8381-A r2 base */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders WHERE lineitem.l_orderkey = orders.o_orderkey) t;
SELECT /* T8381-B r2 plus_part */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, part WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = part.p_partkey) t;
SELECT /* T8381-C r2 plus_partsupp_fk */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = partsupp.ps_partkey AND lineitem.l_suppkey = partsupp.ps_suppkey) t;
SELECT /* T8381-D r2 e08_nofk_partsupp */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM e08_lineitem, orders, partsupp WHERE e08_lineitem.l_orderkey = orders.o_orderkey AND e08_lineitem.l_partkey = partsupp.ps_partkey AND e08_lineitem.l_suppkey = partsupp.ps_suppkey) t;
SELECT /* T8381-E r2 plus_partsupp_plus0 */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey + 0 = partsupp.ps_partkey AND lineitem.l_suppkey + 0 = partsupp.ps_suppkey) t;
SELECT /* T8381-F r2 e08_base */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM e08_lineitem, orders WHERE e08_lineitem.l_orderkey = orders.o_orderkey) t;
SELECT /* T8381-A r3 base */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders WHERE lineitem.l_orderkey = orders.o_orderkey) t;
SELECT /* T8381-B r3 plus_part */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, part WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = part.p_partkey) t;
SELECT /* T8381-C r3 plus_partsupp_fk */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = partsupp.ps_partkey AND lineitem.l_suppkey = partsupp.ps_suppkey) t;
SELECT /* T8381-D r3 e08_nofk_partsupp */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM e08_lineitem, orders, partsupp WHERE e08_lineitem.l_orderkey = orders.o_orderkey AND e08_lineitem.l_partkey = partsupp.ps_partkey AND e08_lineitem.l_suppkey = partsupp.ps_suppkey) t;
SELECT /* T8381-E r3 plus_partsupp_plus0 */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey + 0 = partsupp.ps_partkey AND lineitem.l_suppkey + 0 = partsupp.ps_suppkey) t;
SELECT /* T8381-F r3 e08_base */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM e08_lineitem, orders WHERE e08_lineitem.l_orderkey = orders.o_orderkey) t;
SELECT /* T8381-A r4 base */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders WHERE lineitem.l_orderkey = orders.o_orderkey) t;
SELECT /* T8381-B r4 plus_part */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, part WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = part.p_partkey) t;
SELECT /* T8381-C r4 plus_partsupp_fk */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = partsupp.ps_partkey AND lineitem.l_suppkey = partsupp.ps_suppkey) t;
SELECT /* T8381-D r4 e08_nofk_partsupp */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM e08_lineitem, orders, partsupp WHERE e08_lineitem.l_orderkey = orders.o_orderkey AND e08_lineitem.l_partkey = partsupp.ps_partkey AND e08_lineitem.l_suppkey = partsupp.ps_suppkey) t;
SELECT /* T8381-E r4 plus_partsupp_plus0 */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey + 0 = partsupp.ps_partkey AND lineitem.l_suppkey + 0 = partsupp.ps_suppkey) t;
SELECT /* T8381-F r4 e08_base */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM e08_lineitem, orders WHERE e08_lineitem.l_orderkey = orders.o_orderkey) t;
SELECT /* T8381-A r5 base */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders WHERE lineitem.l_orderkey = orders.o_orderkey) t;
SELECT /* T8381-B r5 plus_part */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, part WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = part.p_partkey) t;
SELECT /* T8381-C r5 plus_partsupp_fk */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = partsupp.ps_partkey AND lineitem.l_suppkey = partsupp.ps_suppkey) t;
SELECT /* T8381-D r5 e08_nofk_partsupp */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM e08_lineitem, orders, partsupp WHERE e08_lineitem.l_orderkey = orders.o_orderkey AND e08_lineitem.l_partkey = partsupp.ps_partkey AND e08_lineitem.l_suppkey = partsupp.ps_suppkey) t;
SELECT /* T8381-E r5 plus_partsupp_plus0 */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey + 0 = partsupp.ps_partkey AND lineitem.l_suppkey + 0 = partsupp.ps_suppkey) t;
SELECT /* T8381-F r5 e08_base */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM e08_lineitem, orders WHERE e08_lineitem.l_orderkey = orders.o_orderkey) t;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒；plan_id 相同即同一个缓存计划，is_hit_plan=1 为命中缓存）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       plan_id, is_hit_plan, elapsed_time, execute_time, return_rows, plan_type
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T8381', '-%')
  ORDER BY request_time;
