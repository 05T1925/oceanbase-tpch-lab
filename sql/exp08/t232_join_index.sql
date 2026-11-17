SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 2.3.2 在连接属性上建索引（lineitem ⋈ supplier / part）。
-- 指导书两个要求都做：(1) l_suppkey = 10 → 供应商电话 s_phone（预期 591 条明细，结果 1 行）；
--                    (2) l_partkey = 928 → 零件名 p_name（预期 24 条明细，结果 1 行；p_name 全表只有 1 个值，A1，无区分度）。
-- 背景（E2）：金表外键列上没有索引，lineitem 上 l_suppkey / l_partkey 都无索引，对照是干净的。
-- 加做：连接条件之外不给 lineitem 常量条件（按供应商名找），这时 l_suppkey 上的索引才真正用于"连接"：
--       NESTED-LOOP JOIN 每取一个外表行就按连接键查一次索引（nl_params），对照 HASH JOIN + 全表扫描（USE_NL / USE_HASH 固定连接方式）。
-- 计时：sql/exp08/timing/t833_join_suppkey.sql、t834_join_by_name.sql、t835_join_partkey.sql。
SET ob_query_timeout = 600000000;

-- 上一节（2.3.1）的索引收尾，再建本节的两个索引（指导书原样：lineitem_index1 (l_suppkey)、lineitem_index2 (l_partkey)）
SHOW INDEX FROM e08_lineitem;
DROP INDEX idx_e08_l_qty_tax_price ON e08_lineitem;
CREATE INDEX idx_e08_l_suppkey ON e08_lineitem (l_suppkey);
CREATE INDEX idx_e08_l_partkey ON e08_lineitem (l_partkey);
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e08_lineitem', cascade => TRUE);
SHOW INDEX FROM e08_lineitem;
SELECT (SELECT COUNT(*) FROM lineitem WHERE l_suppkey = 10) AS supp10_lines, (SELECT COUNT(*) FROM lineitem WHERE l_partkey = 928) AS part928_lines;

-- ===== (1) l_suppkey = 10 =====
SELECT DISTINCT l_suppkey, s_phone FROM lineitem, supplier WHERE l_suppkey = 10 AND l_suppkey = supplier.s_suppkey;
SELECT DISTINCT l_suppkey, s_phone FROM e08_lineitem, supplier WHERE l_suppkey = 10 AND l_suppkey = supplier.s_suppkey;
EXPLAIN SELECT DISTINCT l_suppkey, s_phone FROM lineitem, supplier WHERE l_suppkey = 10 AND l_suppkey = supplier.s_suppkey;
EXPLAIN SELECT DISTINCT l_suppkey, s_phone FROM e08_lineitem, supplier WHERE l_suppkey = 10 AND l_suppkey = supplier.s_suppkey;
EXPLAIN EXTENDED SELECT /*+ LEADING(supplier e08_lineitem) USE_HASH(e08_lineitem) FULL(e08_lineitem) */ DISTINCT l_suppkey, s_phone
  FROM e08_lineitem, supplier WHERE l_suppkey = 10 AND l_suppkey = supplier.s_suppkey;
EXPLAIN EXTENDED SELECT /*+ LEADING(supplier e08_lineitem) USE_NL(e08_lineitem) INDEX(e08_lineitem idx_e08_l_suppkey) */ DISTINCT l_suppkey, s_phone
  FROM e08_lineitem, supplier WHERE l_suppkey = 10 AND l_suppkey = supplier.s_suppkey;

-- ===== 加做：只有连接条件（供应商名 → 明细），索引用于连接 =====
SELECT DISTINCT l.l_suppkey, s.s_phone FROM lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
SELECT DISTINCT l.l_suppkey, s.s_phone FROM e08_lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
EXPLAIN SELECT DISTINCT l.l_suppkey, s.s_phone FROM lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
EXPLAIN EXTENDED SELECT DISTINCT l.l_suppkey, s.s_phone FROM e08_lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
EXPLAIN EXTENDED SELECT /*+ LEADING(s l) USE_HASH(l) FULL(l) */ DISTINCT l.l_suppkey, s.s_phone
  FROM e08_lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey;
-- 外表变大时：日本的全部供应商（约 80 家，约 4.8 万条明细）——NL + 索引查找 vs HASH JOIN + 全表扫描，优化器自选哪个
SELECT COUNT(*) AS n, SUM(l.l_extendedprice) AS s FROM e08_lineitem l, supplier s, nation n
 WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
EXPLAIN SELECT COUNT(*), SUM(l.l_extendedprice) FROM e08_lineitem l, supplier s, nation n
 WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;
EXPLAIN SELECT COUNT(*), SUM(l.l_extendedprice) FROM lineitem l, supplier s, nation n
 WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey;

-- ===== (2) l_partkey = 928 =====
SELECT DISTINCT l_partkey, p_name FROM lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT DISTINCT l_partkey, p_name FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
EXPLAIN SELECT DISTINCT l_partkey, p_name FROM lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
EXPLAIN SELECT DISTINCT l_partkey, p_name FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey;
SELECT COUNT(DISTINCT p_name) AS p_name_values FROM part;
SELECT NOW() AS t232_end;
