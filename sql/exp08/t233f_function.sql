SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 2.3.3' 查询条件中的函数对索引的影响。
-- Part 1 指导书要求 (1)：与"价格 16473.51、折扣 0.04"的明细数量差在 20 以内的明细的订单 key。
--   预期（基线 §3）：A 侧 1 行（数量 17）；B 侧 |Δqty| < 20 即数量 1～36，863635 行（72%）——
--   无论写不写函数，B 侧都要读 72% 的行，"改写后用上索引更快"基本不可能复现；这里如实测量。
--   指导书的索引：lineitem_index1 (l_discount)、lineitem_index2 (l_quantity)（本章 idx_e08_l_discount / idx_e08_l_quantity）。
-- Part 2 补充高选择度例子（e08_orders，2019 年 3 月的订单，四档）：
--   ① YEAR()=… AND MONTH()=…（函数包住列）；② 改写成日期区间；③ 函数索引 ((YEAR(o_orderdate)))；④ 生成列 + 普通索引。
-- 计时：sql/exp08/timing/t838_func_guide.sql、t839_func_four_tiers.sql。
SET ob_query_timeout = 600000000;

-- ===== Part 1 =====
-- 上一节（2.3.2）的索引收尾，建本节索引
SHOW INDEX FROM e08_lineitem;
DROP INDEX idx_e08_l_suppkey ON e08_lineitem;
DROP INDEX idx_e08_l_partkey ON e08_lineitem;
CREATE INDEX idx_e08_l_discount ON e08_lineitem (l_discount);
CREATE INDEX idx_e08_l_quantity ON e08_lineitem (l_quantity);
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e08_lineitem', cascade => TRUE);
SHOW INDEX FROM e08_lineitem;
-- A 侧与 B 侧的规模（两个要求都算）
SELECT l_orderkey, l_linenumber, l_quantity, l_extendedprice, l_discount FROM e08_lineitem WHERE l_extendedprice = 16473.51 AND l_discount = 0.04;
SELECT l_orderkey, l_linenumber, l_quantity, l_extendedprice, l_discount FROM e08_lineitem WHERE l_extendedprice = 79238.70 AND l_discount = 0.02;
SELECT SUM(l_quantity > 17 - 20 AND l_quantity < 17 + 20) AS b_side_req1, COUNT(*) AS total,
       ROUND(SUM(l_quantity > 17 - 20 AND l_quantity < 17 + 20) / COUNT(*) * 100, 1) AS pct
  FROM e08_lineitem;
-- 指导书两条语句（DISTINCT 结果太大，包成行数 + 校验和；EXPLAIN 用原句）
EXPLAIN SELECT DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B
 WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND ABS(A.l_quantity - B.l_quantity) < 20;
EXPLAIN SELECT DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B
 WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND B.l_quantity > A.l_quantity - 20 AND B.l_quantity < A.l_quantity + 20;
-- 强制 B 侧走 l_quantity 索引（指导书声称第二条"使用了 l_quantity 上的索引"）
EXPLAIN EXTENDED SELECT /*+ LEADING(A B) USE_NL(B) INDEX(B idx_e08_l_quantity) */ DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B
 WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND B.l_quantity > A.l_quantity - 20 AND B.l_quantity < A.l_quantity + 20;
SELECT 'func' AS w, COUNT(*) AS n, SUM(l_orderkey) AS s FROM (SELECT DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B
 WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND ABS(A.l_quantity - B.l_quantity) < 20) t
UNION ALL
SELECT 'rewrite', COUNT(*), SUM(l_orderkey) FROM (SELECT DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B
 WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND B.l_quantity > A.l_quantity - 20 AND B.l_quantity < A.l_quantity + 20) t;

-- ===== Part 2：e08_orders 上 2019 年 3 月 =====
SHOW INDEX FROM e08_orders;
SELECT COUNT(*) AS mar2019, SUM(o_totalprice) AS s, ROUND(COUNT(*) / 300000 * 100, 2) AS pct FROM orders WHERE o_orderdate >= '2019-03-01' AND o_orderdate < '2019-04-01';
-- 第 0 档：只有主键
EXPLAIN SELECT COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
EXPLAIN SELECT COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= '2019-03-01' AND o_orderdate < '2019-04-01';
-- ①② 建日期列上的普通索引：函数写法用不上，区间写法用得上
CREATE INDEX idx_e08_o_orderdate ON e08_orders (o_orderdate);
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e08_orders', cascade => TRUE);
EXPLAIN SELECT COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
EXPLAIN SELECT COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= '2019-03-01' AND o_orderdate < '2019-04-01';
EXPLAIN EXTENDED SELECT /*+ INDEX(e08_orders idx_e08_o_orderdate) */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
-- ③ 函数索引 ((YEAR(o_orderdate)))：优化器是否自动选（预探结论 7：可能不选）；Hint 强制
CREATE INDEX idx_e08_o_year ON e08_orders ((YEAR(o_orderdate)));
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e08_orders', cascade => TRUE);
SHOW INDEX FROM e08_orders;
EXPLAIN SELECT COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
EXPLAIN EXTENDED SELECT /*+ INDEX(e08_orders idx_e08_o_year) */ COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
-- 只按年过滤时（15% 选择度，与 P6 的 T734 同条件）
EXPLAIN SELECT COUNT(*) FROM e08_orders WHERE YEAR(o_orderdate) = 2019;
EXPLAIN SELECT /*+ INDEX(e08_orders idx_e08_o_year) */ COUNT(*) FROM e08_orders WHERE YEAR(o_orderdate) = 2019;
-- ④ 生成列 + 普通索引
ALTER TABLE e08_orders ADD COLUMN o_year INT AS (YEAR(o_orderdate)) VIRTUAL, ADD COLUMN o_month INT AS (MONTH(o_orderdate)) VIRTUAL;
CREATE INDEX idx_e08_o_ym_gen ON e08_orders (o_year, o_month);
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e08_orders', cascade => TRUE);
SHOW INDEX FROM e08_orders;
EXPLAIN SELECT COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_year = 2019 AND o_month = 3;
-- 原函数写法能否自动匹配到生成列的索引（P6：不能）
EXPLAIN SELECT COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3;
-- 索引统计
SELECT index_name, num_rows, distinct_keys, last_analyzed FROM oceanbase.DBA_IND_STATISTICS
 WHERE table_owner = DATABASE() AND table_name = 'e08_orders' ORDER BY index_name;
SELECT column_name, num_distinct, histogram FROM oceanbase.DBA_TAB_COL_STATISTICS
 WHERE owner = DATABASE() AND table_name = 'e08_orders' ORDER BY column_name;
-- 结果等价（四种写法）
SELECT 'func' AS w, COUNT(*) AS n, SUM(o_totalprice) AS s FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3
UNION ALL SELECT 'range', COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= '2019-03-01' AND o_orderdate < '2019-04-01'
UNION ALL SELECT 'gen_col', COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_year = 2019 AND o_month = 3;
SELECT NOW() AS t233f_end;
