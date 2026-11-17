-- 第 3 章 · 增删改准备：建副本 e03_orders / e03_partsupp / e03_lineitem（金表一律不动）
--   方法：CREATE TABLE e03_x LIKE x; INSERT INTO e03_x SELECT * FROM x;
--   记录：① LIKE 是否复制主键/外键；② 三条 INSERT 的耗时；③ 副本行数与整表 CRC 与金表一致；memstore 前后
-- 运行：bash scripts/run_sql.sh sql/exp03/dml_00_copies.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- 幂等：若上次中断留下副本，先删（子表在前）
DROP TABLE IF EXISTS e03_lineitem;
DROP TABLE IF EXISTS e03_partsupp;
DROP TABLE IF EXISTS e03_orders;

SELECT ROUND(memstore_used/1048576) AS memstore_used_mb_before, ROUND(freeze_trigger/1048576) AS freeze_trigger_mb,
       ROUND(memstore_limit/1048576) AS memstore_limit_mb, freeze_cnt
  FROM oceanbase.GV$OB_MEMSTORE WHERE tenant_id = 1002;

CREATE TABLE e03_orders   LIKE orders;
CREATE TABLE e03_partsupp LIKE partsupp;
CREATE TABLE e03_lineitem LIKE lineitem;

-- ① LIKE 复制了什么：看建表语句与约束清单（对照金表 orders/partsupp/lineitem 各有 1 个 PK 与 1～2 个 FK）
SHOW CREATE TABLE e03_orders;
SHOW CREATE TABLE e03_partsupp;
SHOW CREATE TABLE e03_lineitem;
SELECT table_name, constraint_type, COUNT(*) AS n
  FROM information_schema.TABLE_CONSTRAINTS
 WHERE table_schema = DATABASE() AND table_name IN ('orders', 'partsupp', 'lineitem', 'e03_orders', 'e03_partsupp', 'e03_lineitem')
 GROUP BY table_name, constraint_type ORDER BY table_name, constraint_type;

-- ② 复制数据（每条 INSERT 是一个百万行级的单事务；耗时见回显）
INSERT INTO e03_orders   SELECT * FROM orders;
INSERT INTO e03_partsupp SELECT * FROM partsupp;
INSERT INTO e03_lineitem SELECT * FROM lineitem;

SELECT ROUND(memstore_used/1048576) AS memstore_used_mb_after, freeze_cnt
  FROM oceanbase.GV$OB_MEMSTORE WHERE tenant_id = 1002;

-- ③ 副本与金表一致：行数 + 整行 CRC（口径同 sql/exp02/verify_tpch.sql）
SELECT 'orders' AS t,
       (SELECT COUNT(*) FROM orders) AS gold_rows, (SELECT COUNT(*) FROM e03_orders) AS copy_rows,
       (SELECT SUM(CRC32(CONCAT_WS('|', o_orderkey, o_custkey, o_orderstatus, o_totalprice, o_orderdate, o_orderpriority, o_clerk, o_shippriority, o_comment))) FROM orders) AS gold_crc,
       (SELECT SUM(CRC32(CONCAT_WS('|', o_orderkey, o_custkey, o_orderstatus, o_totalprice, o_orderdate, o_orderpriority, o_clerk, o_shippriority, o_comment))) FROM e03_orders) AS copy_crc
UNION ALL
SELECT 'partsupp',
       (SELECT COUNT(*) FROM partsupp), (SELECT COUNT(*) FROM e03_partsupp),
       (SELECT SUM(CRC32(CONCAT_WS('|', ps_partkey, ps_suppkey, ps_availqty, ps_supplycost, ps_comment))) FROM partsupp),
       (SELECT SUM(CRC32(CONCAT_WS('|', ps_partkey, ps_suppkey, ps_availqty, ps_supplycost, ps_comment))) FROM e03_partsupp)
UNION ALL
SELECT 'lineitem',
       (SELECT COUNT(*) FROM lineitem), (SELECT COUNT(*) FROM e03_lineitem),
       (SELECT SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax,
                                   l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM lineitem),
       (SELECT SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax,
                                   l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e03_lineitem);
