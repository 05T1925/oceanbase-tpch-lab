SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 2.3.1 复合索引的最左前缀（lineitem）。
-- 指导书：lineitem_new（无主键、无索引）上建 (l_quantity, l_tax, l_extendedprice)，
--   (1) 前缀条件 l_quantity = 24（预期 24333 行，2.0%）：无索引的 lineitem vs 有前缀索引的 lineitem_new；
--   (2) 非前缀条件 l_tax = 0.02（预期 133336 行，11.1%）：同上。
-- 本章：e08_lineitem = 指导书的 lineitem_new（t0_copies.sql：LIKE + INSERT + DROP PRIMARY KEY）。
-- 控制变量（方法论 2）：除"金表 vs 副本"外，再在同一张 e08_lineitem 上用 FULL / INDEX Hint 切换；
-- SELECT * 的结果太大，计时与等价性都用"行数 + 整行 CRC 和"包装（读全部列，回表行为与 SELECT * 相同，见下方 EXPLAIN 对照）；
-- 另做只取索引列的"覆盖"查询。计时：sql/exp08/timing/t831_qty_prefix.sql、t832_tax_nonprefix.sql。
SET ob_query_timeout = 600000000;

-- 小节开始前的索引（应为空：e08_lineitem 无主键、无二级索引）
SHOW INDEX FROM e08_lineitem;
SELECT (SELECT COUNT(*) FROM lineitem WHERE l_quantity = 24) AS qty24, (SELECT COUNT(*) FROM lineitem WHERE l_tax = 0.02) AS tax002,
       (SELECT COUNT(*) FROM lineitem) AS total;

CREATE INDEX idx_e08_l_qty_tax_price ON e08_lineitem (l_quantity, l_tax, l_extendedprice);
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e08_lineitem', cascade => TRUE);
SHOW INDEX FROM e08_lineitem;
SELECT index_name, num_rows, leaf_blocks, distinct_keys, last_analyzed FROM oceanbase.DBA_IND_STATISTICS
 WHERE table_owner = DATABASE() AND table_name = 'e08_lineitem';

-- ===== (1) 前缀条件 l_quantity = 24 =====
-- 指导书的两条：无索引的 lineitem / 有索引的 lineitem_new
EXPLAIN SELECT * FROM lineitem WHERE l_quantity = 24;
EXPLAIN SELECT * FROM e08_lineitem WHERE l_quantity = 24;
-- 同一张 e08_lineitem 上的 Hint 对照（EXTENDED 看 Used Hint、range、is_index_back）
EXPLAIN EXTENDED SELECT /*+ FULL(e08_lineitem) */ * FROM e08_lineitem WHERE l_quantity = 24;
EXPLAIN EXTENDED SELECT /*+ INDEX(e08_lineitem idx_e08_l_qty_tax_price) */ * FROM e08_lineitem WHERE l_quantity = 24;
-- 计时用的包装写法：与 SELECT * 的访问路径相同（同样读全部列）
EXPLAIN SELECT COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax,
        l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) FROM e08_lineitem WHERE l_quantity = 24;
-- 覆盖查询：只要索引列，不回表
EXPLAIN SELECT l_quantity, l_tax, l_extendedprice FROM e08_lineitem WHERE l_quantity = 24;
EXPLAIN SELECT /*+ FULL(e08_lineitem) */ COUNT(*), SUM(l_tax), SUM(l_extendedprice) FROM e08_lineitem WHERE l_quantity = 24;
EXPLAIN SELECT COUNT(*), SUM(l_tax), SUM(l_extendedprice) FROM e08_lineitem WHERE l_quantity = 24;
-- 结果等价：金表（无索引）、副本走索引、副本全表
SELECT 'gold' AS w, COUNT(*) AS n, SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax,
        l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) AS crc FROM lineitem WHERE l_quantity = 24;
SELECT /*+ INDEX(e08_lineitem idx_e08_l_qty_tax_price) */ 'e08_index' AS w, COUNT(*) AS n,
       SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax,
        l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) AS crc FROM e08_lineitem WHERE l_quantity = 24;
SELECT /*+ FULL(e08_lineitem) */ 'e08_full' AS w, COUNT(*) AS n,
       SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax,
        l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) AS crc FROM e08_lineitem WHERE l_quantity = 24;

-- ===== (2) 非前缀条件 l_tax = 0.02 =====
EXPLAIN SELECT * FROM lineitem WHERE l_tax = 0.02;
EXPLAIN SELECT * FROM e08_lineitem WHERE l_tax = 0.02;
EXPLAIN EXTENDED SELECT /*+ INDEX(e08_lineitem idx_e08_l_qty_tax_price) */ * FROM e08_lineitem WHERE l_tax = 0.02;
-- 跳跃扫描 Hint：是否被识别看 Used Hint 段；计划里是否出现 skip scan
EXPLAIN EXTENDED SELECT /*+ INDEX_SS(e08_lineitem idx_e08_l_qty_tax_price) */ * FROM e08_lineitem WHERE l_tax = 0.02;
EXPLAIN EXTENDED SELECT /*+ INDEX_SS(e08_lineitem idx_e08_l_qty_tax_price) */ COUNT(*), SUM(l_extendedprice) FROM e08_lineitem WHERE l_tax = 0.02;
-- 覆盖查询：索引里有 l_tax 与 l_extendedprice，可以只扫索引（索引比表窄）
EXPLAIN SELECT COUNT(*), SUM(l_extendedprice) FROM e08_lineitem WHERE l_tax = 0.02;
EXPLAIN SELECT /*+ FULL(e08_lineitem) */ COUNT(*), SUM(l_extendedprice) FROM e08_lineitem WHERE l_tax = 0.02;
SELECT /*+ FULL(e08_lineitem) */ 'e08_full' AS w, COUNT(*) AS n,
       SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax,
        l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) AS crc FROM e08_lineitem WHERE l_tax = 0.02;
SELECT 'gold' AS w, COUNT(*) AS n,
       SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax,
        l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) AS crc FROM lineitem WHERE l_tax = 0.02;
SELECT NOW() AS t231_end;
