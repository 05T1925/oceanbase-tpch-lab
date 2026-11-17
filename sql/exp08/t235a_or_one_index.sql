SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 2.3.5 where 条件中 OR 对索引的影响（第一组：只有 OR 的一侧有索引）。
-- 指导书：删去上一节的索引，只建 lineitem_index (l_quantity)；
--   l_tax = 0.06 AND (l_quantity = 36 OR l_discount = 0.09)（预期 14791 行）vs 拆成两条 SELECT 的 UNION。
-- 对照：优化器自选 / USE_CONCAT（强制 OR 展开为 UNION ALL）/ NO_EXPAND（禁止展开）/ 手写 UNION / 手写 UNION ALL。
-- 第二组（两侧都有索引）见 t235b_or_two_indexes.sql。计时：sql/exp08/timing/t8351_or_one_index.sql。
SET ob_query_timeout = 600000000;

SHOW INDEX FROM e08_lineitem;
DROP INDEX idx_e08_l_discount ON e08_lineitem;
SHOW INDEX FROM e08_lineitem;
-- 各条件的行数（选择度）
SELECT SUM(l_tax = 0.06) AS tax006, SUM(l_quantity = 36) AS qty36, SUM(l_discount = 0.09) AS disc009,
       SUM(l_tax = 0.06 AND l_quantity = 36) AS tax_qty, SUM(l_tax = 0.06 AND l_discount = 0.09) AS tax_disc,
       SUM(l_tax = 0.06 AND l_quantity = 36 AND l_discount = 0.09) AS both_branches,
       SUM(l_tax = 0.06 AND (l_quantity = 36 OR l_discount = 0.09)) AS or_result
  FROM e08_lineitem;

-- 计划
EXPLAIN SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND (l_quantity = 36 OR l_discount = 0.09);
EXPLAIN EXTENDED SELECT /*+ USE_CONCAT */ * FROM e08_lineitem WHERE l_tax = 0.06 AND (l_quantity = 36 OR l_discount = 0.09);
EXPLAIN EXTENDED SELECT /*+ NO_EXPAND */ * FROM e08_lineitem WHERE l_tax = 0.06 AND (l_quantity = 36 OR l_discount = 0.09);
EXPLAIN (SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND l_quantity = 36)
  UNION (SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND l_discount = 0.09);
EXPLAIN (SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND l_quantity = 36)
  UNION ALL (SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND l_discount = 0.09);

-- 等价性：行数 + 整行 CRC 和
SELECT 'or' AS w, COUNT(*) AS n, SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax,
       l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment))) AS crc
  FROM e08_lineitem WHERE l_tax = 0.06 AND (l_quantity = 36 OR l_discount = 0.09)
UNION ALL
SELECT 'union', COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax,
       l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment)))
  FROM ((SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND l_quantity = 36) UNION (SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND l_discount = 0.09)) u
UNION ALL
SELECT 'union_all', COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax,
       l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment)))
  FROM ((SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND l_quantity = 36) UNION ALL (SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND l_discount = 0.09)) u;
-- UNION 与 OR 等价的前提：表里没有完全相同的两行（否则 UNION 会把它们合并，OR 不会）
SELECT COUNT(*) AS rows_, COUNT(DISTINCT l_orderkey, l_linenumber) AS distinct_keys FROM e08_lineitem;
-- 包装后的计划（计时用）：与原句的访问路径一致
EXPLAIN SELECT COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax,
       l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment)))
  FROM ((SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND l_quantity = 36) UNION (SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND l_discount = 0.09)) u;
SELECT NOW() AS t235a_end;
