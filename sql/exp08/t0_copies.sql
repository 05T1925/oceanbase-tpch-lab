SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · T0-2 建大副本（指导书的 lineitem_new / supplier_new，本章命名 e08_lineitem / e08_supplier），外加 2.3.3' 用的 e08_orders。
-- 同时存在的 e08_ 大副本：e08_lineitem（120 万行）、e08_orders（30 万行），不超过 3 张；e08_supplier 2000 行、
-- e08_customer / e08_nation 为小表（t0_stats_compare.sql 已建）。
-- 指导书做法：CREATE TABLE … LIKE → INSERT … SELECT → ALTER TABLE … DROP PRIMARY KEY（得到"无主键、无索引、无约束"的表）。
-- LIKE 复制主键、不复制外键（E14）；DROP PRIMARY KEY 是离线 DDL（D5 / E22⑥），按隐藏主键重写整张表。
SET ob_query_timeout = 600000000;

DROP TABLE IF EXISTS e08_lineitem;
DROP TABLE IF EXISTS e08_supplier;
DROP TABLE IF EXISTS e08_orders;

-- ① e08_lineitem
CREATE TABLE e08_lineitem LIKE lineitem;
INSERT INTO e08_lineitem SELECT * FROM lineitem;
SELECT COUNT(*) AS n,
       SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax,
                           l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) AS crc
  FROM e08_lineitem;
-- 金表基线：1199969 / 2578032286299839（ENV §6）
ALTER TABLE e08_lineitem DROP PRIMARY KEY;
SHOW CREATE TABLE e08_lineitem;
SHOW INDEX FROM e08_lineitem;
SELECT COUNT(*) AS n,
       SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax,
                           l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) AS crc
  FROM e08_lineitem;
-- 无主键表的计划：range_key 是隐藏主键 __pk_increment（堆表：按插入顺序编号）；金表 lineitem 的 range_key 是 (l_orderkey, l_linenumber)
EXPLAIN EXTENDED_NOADDR SELECT * FROM e08_lineitem WHERE l_orderkey = 1;
EXPLAIN EXTENDED_NOADDR SELECT * FROM lineitem WHERE l_orderkey = 1;
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e08_lineitem');

-- ② e08_supplier（2.3.3 小表）
CREATE TABLE e08_supplier LIKE supplier;
INSERT INTO e08_supplier SELECT * FROM supplier;
ALTER TABLE e08_supplier DROP PRIMARY KEY;
SHOW CREATE TABLE e08_supplier;
SELECT COUNT(*) AS n, SUM(CRC32(CONCAT_WS('|', s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment))) AS crc FROM e08_supplier;
-- 金表基线：2000 / 4264789146345
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e08_supplier');

-- ③ e08_orders（2.3.3' 四档对照；保留主键 o_orderkey，与金表结构相同，便于加索引 / 生成列而不动金表）
CREATE TABLE e08_orders LIKE orders;
INSERT INTO e08_orders SELECT * FROM orders;
SELECT COUNT(*) AS n,
       SUM(CRC32(CONCAT_WS('|', o_orderkey, o_custkey, o_orderstatus, o_totalprice, o_orderdate, o_orderpriority, o_clerk, o_shippriority, o_comment))) AS crc
  FROM e08_orders;
-- 金表基线：300000 / 643769946054224
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e08_orders');

SELECT table_name, num_rows, last_analyzed FROM oceanbase.DBA_TAB_STATISTICS
 WHERE owner = DATABASE() AND table_name LIKE 'e08%' ORDER BY table_name;
SELECT table_name, table_rows FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name LIKE 'e08%' ORDER BY table_name;
SELECT NOW() AS t0_copies_end;
