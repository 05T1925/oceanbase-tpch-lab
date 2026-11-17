SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 2.3.6 聚集运算中的索引设计：按供应商分组的平均价格（要求 (1)，预期 2000 组）。
-- 指导书：lineitem_new 上分别建 l_extendedprice、l_suppkey 两个单列索引，原表 vs 副本——预期两个单列索引都用不上；
-- 本章加一档复合覆盖索引 (l_suppkey, l_extendedprice)：按分组列有序、含聚集列，可以只扫索引并按序分组（MERGE GROUP BY）；
-- 再用 USE_HASH_AGGREGATION / NO_USE_HASH_AGGREGATION 比较 HASH GROUP BY 与 MERGE GROUP BY。
-- 计时：sql/exp08/timing/t8361_groupby.sql（2000 行结果包成 COUNT + SUM，包装后的计划见下方 ⑤）。
SET ob_query_timeout = 600000000;

SHOW INDEX FROM e08_lineitem;
-- 上一节（2.3.5）的索引收尾：保留 idx_e08_l_suppkey（= 指导书 lineitem_index2），删除其余
DROP INDEX idx_e08_l_quantity ON e08_lineitem;
DROP INDEX idx_e08_l_discount ON e08_lineitem;
DROP INDEX idx_e08_l_partkey ON e08_lineitem;
CREATE INDEX idx_e08_l_extendedprice ON e08_lineitem (l_extendedprice);
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e08_lineitem', cascade => TRUE);
SHOW INDEX FROM e08_lineitem;

-- ① 指导书的两条：无索引的 lineitem / 有两个单列索引的 lineitem_new
EXPLAIN SELECT l_suppkey, AVG(l_extendedprice) AS avg_extendedprice FROM lineitem GROUP BY l_suppkey;
EXPLAIN SELECT l_suppkey, AVG(l_extendedprice) AS avg_extendedprice FROM e08_lineitem GROUP BY l_suppkey;
-- 强制用单列索引时的样子
EXPLAIN EXTENDED SELECT /*+ INDEX(e08_lineitem idx_e08_l_suppkey) */ l_suppkey, AVG(l_extendedprice) AS avg_extendedprice FROM e08_lineitem GROUP BY l_suppkey;
EXPLAIN EXTENDED SELECT /*+ INDEX(e08_lineitem idx_e08_l_extendedprice) */ l_suppkey, AVG(l_extendedprice) AS avg_extendedprice FROM e08_lineitem GROUP BY l_suppkey;

-- ② 复合覆盖索引
CREATE INDEX idx_e08_l_supp_price ON e08_lineitem (l_suppkey, l_extendedprice);
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e08_lineitem', cascade => TRUE);
SHOW INDEX FROM e08_lineitem;
EXPLAIN SELECT l_suppkey, AVG(l_extendedprice) AS avg_extendedprice FROM e08_lineitem GROUP BY l_suppkey;
-- ③ HASH vs MERGE：同一输入上强制两种分组算法
EXPLAIN EXTENDED SELECT /*+ INDEX(e08_lineitem idx_e08_l_supp_price) USE_HASH_AGGREGATION */ l_suppkey, AVG(l_extendedprice) FROM e08_lineitem GROUP BY l_suppkey;
EXPLAIN EXTENDED SELECT /*+ FULL(e08_lineitem) NO_USE_HASH_AGGREGATION */ l_suppkey, AVG(l_extendedprice) FROM e08_lineitem GROUP BY l_suppkey;
EXPLAIN EXTENDED SELECT /*+ FULL(e08_lineitem) */ l_suppkey, AVG(l_extendedprice) FROM e08_lineitem GROUP BY l_suppkey;

-- ④ 结果等价（2000 组；整组结果的校验和）
SELECT 'gold' AS w, COUNT(*) AS groups_, SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) AS crc
  FROM (SELECT l_suppkey, AVG(l_extendedprice) AS avg_ep FROM lineitem GROUP BY l_suppkey) t
UNION ALL
SELECT 'e08_composite', COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep)))
  FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_supp_price) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
SELECT l_suppkey, AVG(l_extendedprice) AS avg_extendedprice FROM lineitem GROUP BY l_suppkey ORDER BY l_suppkey LIMIT 5;
-- ⑤ 计时用的包装写法：内层分组的计划不变
EXPLAIN SELECT COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t;
EXPLAIN SELECT COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT l_suppkey, AVG(l_extendedprice) AS avg_ep FROM lineitem GROUP BY l_suppkey) t;
SELECT NOW() AS t236_end;
