-- 第 8 章 · 计时组 t8363_distinct：2.3.6' 有无 DISTINCT：(1) 订单 key（主键，29224 行）与对照 o_custkey（非唯一）；(2) 供应商 key（17 行）：主键表 vs 无主键副本
-- A/B 主键列有无 DISTINCT（计划相同）；C/D 非唯一列有无 DISTINCT（D 多一个 HASH DISTINCT）；E 供应商主键表 DISTINCT（被消除）；F 无主键副本 DISTINCT（保留去重）
-- 由 sql/exp08/timing/gen_timing.py 生成；运行：bash sql/exp08/timing/run_timing.sh sql/exp08/timing/t8363_distinct.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存（E23⑦：同形语句只差常量时共享第一次生成的计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT /* T8363-A r0 orderkey_plain */ COUNT(*), SUM(o_orderkey) FROM (SELECT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-B r0 orderkey_distinct */ COUNT(*), SUM(o_orderkey) FROM (SELECT DISTINCT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-C r0 custkey_plain */ COUNT(*), SUM(o_custkey) FROM (SELECT o_custkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-D r0 custkey_distinct */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT o_custkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-E r0 supp_pk_distinct */ COUNT(*), SUM(s_suppkey) FROM (SELECT DISTINCT s_suppkey FROM supplier WHERE s_nationkey = 1 AND s_acctbal < 1000) t;
SELECT /* T8363-F r0 supp_heap_distinct */ COUNT(*), SUM(s_suppkey) FROM (SELECT DISTINCT s_suppkey FROM e08_supplier WHERE s_nationkey = 1 AND s_acctbal < 1000) t;
SELECT /* T8363-A r1 orderkey_plain */ COUNT(*), SUM(o_orderkey) FROM (SELECT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-B r1 orderkey_distinct */ COUNT(*), SUM(o_orderkey) FROM (SELECT DISTINCT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-C r1 custkey_plain */ COUNT(*), SUM(o_custkey) FROM (SELECT o_custkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-D r1 custkey_distinct */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT o_custkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-E r1 supp_pk_distinct */ COUNT(*), SUM(s_suppkey) FROM (SELECT DISTINCT s_suppkey FROM supplier WHERE s_nationkey = 1 AND s_acctbal < 1000) t;
SELECT /* T8363-F r1 supp_heap_distinct */ COUNT(*), SUM(s_suppkey) FROM (SELECT DISTINCT s_suppkey FROM e08_supplier WHERE s_nationkey = 1 AND s_acctbal < 1000) t;
SELECT /* T8363-A r2 orderkey_plain */ COUNT(*), SUM(o_orderkey) FROM (SELECT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-B r2 orderkey_distinct */ COUNT(*), SUM(o_orderkey) FROM (SELECT DISTINCT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-C r2 custkey_plain */ COUNT(*), SUM(o_custkey) FROM (SELECT o_custkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-D r2 custkey_distinct */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT o_custkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-E r2 supp_pk_distinct */ COUNT(*), SUM(s_suppkey) FROM (SELECT DISTINCT s_suppkey FROM supplier WHERE s_nationkey = 1 AND s_acctbal < 1000) t;
SELECT /* T8363-F r2 supp_heap_distinct */ COUNT(*), SUM(s_suppkey) FROM (SELECT DISTINCT s_suppkey FROM e08_supplier WHERE s_nationkey = 1 AND s_acctbal < 1000) t;
SELECT /* T8363-A r3 orderkey_plain */ COUNT(*), SUM(o_orderkey) FROM (SELECT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-B r3 orderkey_distinct */ COUNT(*), SUM(o_orderkey) FROM (SELECT DISTINCT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-C r3 custkey_plain */ COUNT(*), SUM(o_custkey) FROM (SELECT o_custkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-D r3 custkey_distinct */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT o_custkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-E r3 supp_pk_distinct */ COUNT(*), SUM(s_suppkey) FROM (SELECT DISTINCT s_suppkey FROM supplier WHERE s_nationkey = 1 AND s_acctbal < 1000) t;
SELECT /* T8363-F r3 supp_heap_distinct */ COUNT(*), SUM(s_suppkey) FROM (SELECT DISTINCT s_suppkey FROM e08_supplier WHERE s_nationkey = 1 AND s_acctbal < 1000) t;
SELECT /* T8363-A r4 orderkey_plain */ COUNT(*), SUM(o_orderkey) FROM (SELECT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-B r4 orderkey_distinct */ COUNT(*), SUM(o_orderkey) FROM (SELECT DISTINCT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-C r4 custkey_plain */ COUNT(*), SUM(o_custkey) FROM (SELECT o_custkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-D r4 custkey_distinct */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT o_custkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-E r4 supp_pk_distinct */ COUNT(*), SUM(s_suppkey) FROM (SELECT DISTINCT s_suppkey FROM supplier WHERE s_nationkey = 1 AND s_acctbal < 1000) t;
SELECT /* T8363-F r4 supp_heap_distinct */ COUNT(*), SUM(s_suppkey) FROM (SELECT DISTINCT s_suppkey FROM e08_supplier WHERE s_nationkey = 1 AND s_acctbal < 1000) t;
SELECT /* T8363-A r5 orderkey_plain */ COUNT(*), SUM(o_orderkey) FROM (SELECT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-B r5 orderkey_distinct */ COUNT(*), SUM(o_orderkey) FROM (SELECT DISTINCT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-C r5 custkey_plain */ COUNT(*), SUM(o_custkey) FROM (SELECT o_custkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-D r5 custkey_distinct */ COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT o_custkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
SELECT /* T8363-E r5 supp_pk_distinct */ COUNT(*), SUM(s_suppkey) FROM (SELECT DISTINCT s_suppkey FROM supplier WHERE s_nationkey = 1 AND s_acctbal < 1000) t;
SELECT /* T8363-F r5 supp_heap_distinct */ COUNT(*), SUM(s_suppkey) FROM (SELECT DISTINCT s_suppkey FROM e08_supplier WHERE s_nationkey = 1 AND s_acctbal < 1000) t;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒；plan_id 相同即同一个缓存计划，is_hit_plan=1 为命中缓存）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       plan_id, is_hit_plan, elapsed_time, execute_time, return_rows, plan_type
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T8363', '-%')
  ORDER BY request_time;
