SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 2.3.5 第二组：OR 两侧都有索引（给 l_discount 也建索引）。
-- ① 同一条件 l_tax = 0.06 AND (l_quantity = 36 OR l_discount = 0.09)：两支分别命中 24286 / 109570 行（2.0% / 9.1%），
--    两侧都有索引后，优化器是否展开、走哪条路径。
-- ② 加做：两侧都是高选择度的 OR —— l_suppkey = 10 OR l_partkey = 928（591 + 24 行），对应索引 idx_e08_l_suppkey / idx_e08_l_partkey：
--    看优化器是否自动做 OR 展开（两次索引范围扫描再合并），对照 NO_EXPAND（只能全表扫描）。
-- 计时：sql/exp08/timing/t8352_or_two_indexes.sql。
SET ob_query_timeout = 600000000;

SHOW INDEX FROM e08_lineitem;
CREATE INDEX idx_e08_l_discount ON e08_lineitem (l_discount);
CREATE INDEX idx_e08_l_suppkey ON e08_lineitem (l_suppkey);
CREATE INDEX idx_e08_l_partkey ON e08_lineitem (l_partkey);
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e08_lineitem', cascade => TRUE);
SHOW INDEX FROM e08_lineitem;

-- ① 同一条件
EXPLAIN SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND (l_quantity = 36 OR l_discount = 0.09);
EXPLAIN EXTENDED SELECT /*+ USE_CONCAT */ * FROM e08_lineitem WHERE l_tax = 0.06 AND (l_quantity = 36 OR l_discount = 0.09);
EXPLAIN EXTENDED SELECT /*+ USE_CONCAT INDEX(e08_lineitem idx_e08_l_quantity) INDEX(e08_lineitem idx_e08_l_discount) */ *
  FROM e08_lineitem WHERE l_tax = 0.06 AND (l_quantity = 36 OR l_discount = 0.09);
EXPLAIN (SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND l_quantity = 36)
  UNION (SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND l_discount = 0.09);
EXPLAIN (SELECT /*+ INDEX(e08_lineitem idx_e08_l_quantity) */ * FROM e08_lineitem WHERE l_tax = 0.06 AND l_quantity = 36)
  UNION (SELECT /*+ INDEX(e08_lineitem idx_e08_l_discount) */ * FROM e08_lineitem WHERE l_tax = 0.06 AND l_discount = 0.09);

-- ② 两侧都高选择度
SELECT SUM(l_suppkey = 10) AS supp10, SUM(l_partkey = 928) AS part928, SUM(l_suppkey = 10 AND l_partkey = 928) AS both_, SUM(l_suppkey = 10 OR l_partkey = 928) AS or_result
  FROM e08_lineitem;
EXPLAIN SELECT * FROM e08_lineitem WHERE l_suppkey = 10 OR l_partkey = 928;
EXPLAIN EXTENDED SELECT /*+ NO_EXPAND */ * FROM e08_lineitem WHERE l_suppkey = 10 OR l_partkey = 928;
EXPLAIN (SELECT * FROM e08_lineitem WHERE l_suppkey = 10) UNION (SELECT * FROM e08_lineitem WHERE l_partkey = 928);
-- 金表 lineitem（这两列都无索引）上的同一条件
EXPLAIN SELECT * FROM lineitem WHERE l_suppkey = 10 OR l_partkey = 928;
SELECT 'or_e08' AS w, COUNT(*) AS n, SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax,
       l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) AS crc
  FROM e08_lineitem WHERE l_suppkey = 10 OR l_partkey = 928
UNION ALL
SELECT 'or_gold', COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax,
       l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment)))
  FROM lineitem WHERE l_suppkey = 10 OR l_partkey = 928;
SELECT NOW() AS t235b_end;
