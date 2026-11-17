-- 第 8 章 · 计时组 t831_qty_prefix：2.3.1(1) 前缀条件 l_quantity = 24（24333 行，2.0%）：金表无索引 vs e08_lineitem 上 FULL / 复合索引 / 自选；覆盖查询
-- A～D 读全部列（行数 + 整行 CRC，等同 SELECT *，走索引须回表）；E、F 只读索引列（覆盖）。索引 idx_e08_l_qty_tax_price (l_quantity, l_tax, l_extendedprice)
-- 由 sql/exp08/timing/gen_timing.py 生成；运行：bash sql/exp08/timing/run_timing.sh sql/exp08/timing/t831_qty_prefix.sql
-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;
-- 先清空本租户计划缓存（E23⑦：同形语句只差常量时共享第一次生成的计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT CONNECTION_ID() AS session_id;

SELECT /* T831-A r0 gold_full */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM lineitem WHERE l_quantity = 24;
SELECT /*+ FULL(e08_lineitem) */ /* T831-B r0 e08_full */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /*+ INDEX(e08_lineitem idx_e08_l_qty_tax_price) */ /* T831-C r0 e08_index */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /* T831-D r0 e08_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /*+ FULL(e08_lineitem) */ /* T831-E r0 cover_full */ COUNT(*), SUM(l_tax), SUM(l_extendedprice) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /* T831-F r0 cover_auto */ COUNT(*), SUM(l_tax), SUM(l_extendedprice) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /* T831-A r1 gold_full */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM lineitem WHERE l_quantity = 24;
SELECT /*+ FULL(e08_lineitem) */ /* T831-B r1 e08_full */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /*+ INDEX(e08_lineitem idx_e08_l_qty_tax_price) */ /* T831-C r1 e08_index */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /* T831-D r1 e08_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /*+ FULL(e08_lineitem) */ /* T831-E r1 cover_full */ COUNT(*), SUM(l_tax), SUM(l_extendedprice) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /* T831-F r1 cover_auto */ COUNT(*), SUM(l_tax), SUM(l_extendedprice) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /* T831-A r2 gold_full */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM lineitem WHERE l_quantity = 24;
SELECT /*+ FULL(e08_lineitem) */ /* T831-B r2 e08_full */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /*+ INDEX(e08_lineitem idx_e08_l_qty_tax_price) */ /* T831-C r2 e08_index */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /* T831-D r2 e08_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /*+ FULL(e08_lineitem) */ /* T831-E r2 cover_full */ COUNT(*), SUM(l_tax), SUM(l_extendedprice) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /* T831-F r2 cover_auto */ COUNT(*), SUM(l_tax), SUM(l_extendedprice) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /* T831-A r3 gold_full */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM lineitem WHERE l_quantity = 24;
SELECT /*+ FULL(e08_lineitem) */ /* T831-B r3 e08_full */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /*+ INDEX(e08_lineitem idx_e08_l_qty_tax_price) */ /* T831-C r3 e08_index */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /* T831-D r3 e08_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /*+ FULL(e08_lineitem) */ /* T831-E r3 cover_full */ COUNT(*), SUM(l_tax), SUM(l_extendedprice) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /* T831-F r3 cover_auto */ COUNT(*), SUM(l_tax), SUM(l_extendedprice) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /* T831-A r4 gold_full */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM lineitem WHERE l_quantity = 24;
SELECT /*+ FULL(e08_lineitem) */ /* T831-B r4 e08_full */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /*+ INDEX(e08_lineitem idx_e08_l_qty_tax_price) */ /* T831-C r4 e08_index */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /* T831-D r4 e08_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /*+ FULL(e08_lineitem) */ /* T831-E r4 cover_full */ COUNT(*), SUM(l_tax), SUM(l_extendedprice) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /* T831-F r4 cover_auto */ COUNT(*), SUM(l_tax), SUM(l_extendedprice) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /* T831-A r5 gold_full */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM lineitem WHERE l_quantity = 24;
SELECT /*+ FULL(e08_lineitem) */ /* T831-B r5 e08_full */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /*+ INDEX(e08_lineitem idx_e08_l_qty_tax_price) */ /* T831-C r5 e08_index */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /* T831-D r5 e08_auto */ COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /*+ FULL(e08_lineitem) */ /* T831-E r5 cover_full */ COUNT(*), SUM(l_tax), SUM(l_extendedprice) FROM e08_lineitem WHERE l_quantity = 24;
SELECT /* T831-F r5 cover_auto */ COUNT(*), SUM(l_tax), SUM(l_extendedprice) FROM e08_lineitem WHERE l_quantity = 24;

-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒；plan_id 相同即同一个缓存计划，is_hit_plan=1 为命中缓存）
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,
       plan_id, is_hit_plan, elapsed_time, execute_time, return_rows, plan_type
  FROM oceanbase.GV$OB_SQL_AUDIT
  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* T831', '-%')
  ORDER BY request_time;
