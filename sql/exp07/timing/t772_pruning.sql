-- 第 7 章 · 计时组 t772_pruning：T2.4 分区裁剪：2019 年订单总额（预期 6474394098.79）——按年分区表 vs 非分区副本
-- A/B/D 读 e07_orders_y（A 只读 p2019；B 的半开区间写法计划为 p2019+p2020；D 用 PARTITION 子句），C 读非分区 e07_orders（整表）
-- 由 sql/exp07/timing/gen_timing.py 生成；运行：bash sql/exp07/timing/run_timing.sh sql/exp07/timing/t772_pruning.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存：计划缓存按参数化文本（常量换成 ?、注释去掉）共享计划，否则"优化器自选"的写法会沿用
-- 别的组里同形语句按另一个常量生成的计划（t3g_plan_cache.log：t733 首轮因此沿用了 t731 的全表扫描计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT /* T772-A r0 y_between */ SUM(o_totalprice) FROM e07_orders_y WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31';
SELECT /* T772-B r0 y_halfopen */ SUM(o_totalprice) FROM e07_orders_y WHERE o_orderdate >= '2019-01-01' AND o_orderdate < '2020-01-01';
SELECT /* T772-C r0 nopart_between */ SUM(o_totalprice) FROM e07_orders WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31';
SELECT /* T772-D r0 y_partition_clause */ SUM(o_totalprice) FROM e07_orders_y PARTITION (p2019);
SELECT /* T772-A r1 y_between */ SUM(o_totalprice) FROM e07_orders_y WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31';
SELECT /* T772-B r1 y_halfopen */ SUM(o_totalprice) FROM e07_orders_y WHERE o_orderdate >= '2019-01-01' AND o_orderdate < '2020-01-01';
SELECT /* T772-C r1 nopart_between */ SUM(o_totalprice) FROM e07_orders WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31';
SELECT /* T772-D r1 y_partition_clause */ SUM(o_totalprice) FROM e07_orders_y PARTITION (p2019);
SELECT /* T772-A r2 y_between */ SUM(o_totalprice) FROM e07_orders_y WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31';
SELECT /* T772-B r2 y_halfopen */ SUM(o_totalprice) FROM e07_orders_y WHERE o_orderdate >= '2019-01-01' AND o_orderdate < '2020-01-01';
SELECT /* T772-C r2 nopart_between */ SUM(o_totalprice) FROM e07_orders WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31';
SELECT /* T772-D r2 y_partition_clause */ SUM(o_totalprice) FROM e07_orders_y PARTITION (p2019);
SELECT /* T772-A r3 y_between */ SUM(o_totalprice) FROM e07_orders_y WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31';
SELECT /* T772-B r3 y_halfopen */ SUM(o_totalprice) FROM e07_orders_y WHERE o_orderdate >= '2019-01-01' AND o_orderdate < '2020-01-01';
SELECT /* T772-C r3 nopart_between */ SUM(o_totalprice) FROM e07_orders WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31';
SELECT /* T772-D r3 y_partition_clause */ SUM(o_totalprice) FROM e07_orders_y PARTITION (p2019);
SELECT /* T772-A r4 y_between */ SUM(o_totalprice) FROM e07_orders_y WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31';
SELECT /* T772-B r4 y_halfopen */ SUM(o_totalprice) FROM e07_orders_y WHERE o_orderdate >= '2019-01-01' AND o_orderdate < '2020-01-01';
SELECT /* T772-C r4 nopart_between */ SUM(o_totalprice) FROM e07_orders WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31';
SELECT /* T772-D r4 y_partition_clause */ SUM(o_totalprice) FROM e07_orders_y PARTITION (p2019);
SELECT /* T772-A r5 y_between */ SUM(o_totalprice) FROM e07_orders_y WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31';
SELECT /* T772-B r5 y_halfopen */ SUM(o_totalprice) FROM e07_orders_y WHERE o_orderdate >= '2019-01-01' AND o_orderdate < '2020-01-01';
SELECT /* T772-C r5 nopart_between */ SUM(o_totalprice) FROM e07_orders WHERE o_orderdate BETWEEN '2019-01-01' AND '2019-12-31';
SELECT /* T772-D r5 y_partition_clause */ SUM(o_totalprice) FROM e07_orders_y PARTITION (p2019);

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       elapsed_time, execute_time, return_rows, plan_type, is_hit_plan
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T772', '-%')
  ORDER BY request_time;
