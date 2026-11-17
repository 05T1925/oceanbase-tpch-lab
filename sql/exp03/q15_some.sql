-- 第 3 章 · 查询 15-1 / 15-2：集合比较运算符 SOME —— 指导书 03 §2.3.6
-- 运行：bash scripts/run_sql.sh sql/exp03/q15_some.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- ===================== 查询 15-1 =====================
-- 题意：明细数量 > "发货日期在 [?,?] 之间的部分（至少一个）明细的数量"，列出流水号、订单 key、税
-- 参数：发货日期 [2015-01-02, 2015-01-03]——数据中最早的两个发货日（共 10 条明细），子查询集合小、可全部列出，
--       且其最小数量为 5，使 "> SOME" 的门槛不是平凡的 1（任何稍长的区间最小数量都是 1）
-- ① 子查询集合本身
SELECT l_orderkey, l_linenumber, l_shipdate, l_quantity FROM lineitem
 WHERE l_shipdate BETWEEN '2015-01-02' AND '2015-01-03' ORDER BY l_quantity, l_orderkey;

-- ② 主答案：行数 + 前 20 行
SELECT COUNT(*) AS some_rows FROM lineitem
 WHERE l_quantity > SOME (SELECT l_quantity FROM lineitem WHERE l_shipdate BETWEEN '2015-01-02' AND '2015-01-03');
SELECT l_linenumber, l_orderkey, l_tax, l_quantity FROM lineitem
 WHERE l_quantity > SOME (SELECT l_quantity FROM lineitem WHERE l_shipdate BETWEEN '2015-01-02' AND '2015-01-03')
 ORDER BY l_orderkey, l_linenumber LIMIT 20;

-- ③ 等价性："> SOME (集合)" ≡ "> MIN(集合)"（集合非空时）——行数 + 校验和
SELECT 'gt_some' AS w, COUNT(*) AS n, SUM(CRC32(CONCAT_WS('|', l_orderkey, l_linenumber, l_tax))) AS crc FROM lineitem
 WHERE l_quantity > SOME (SELECT l_quantity FROM lineitem WHERE l_shipdate BETWEEN '2015-01-02' AND '2015-01-03')
UNION ALL
SELECT 'gt_min', COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_linenumber, l_tax))) FROM lineitem
 WHERE l_quantity > (SELECT MIN(l_quantity) FROM lineitem WHERE l_shipdate BETWEEN '2015-01-02' AND '2015-01-03')
UNION ALL
SELECT 'gt_any', COUNT(*), SUM(CRC32(CONCAT_WS('|', l_orderkey, l_linenumber, l_tax))) FROM lineitem
 WHERE l_quantity > ANY (SELECT l_quantity FROM lineitem WHERE l_shipdate BETWEEN '2015-01-02' AND '2015-01-03');

-- ④ 指导书参数 (2015-01-01, 2015-02-02) 开区间：子查询最小数量为 1 → 几乎所有明细（数量 > 1）都满足
SELECT (SELECT COUNT(*) FROM lineitem WHERE l_shipdate > '2015-01-01' AND l_shipdate < '2015-02-02') AS guide_range_rows,
       (SELECT MIN(l_quantity) FROM lineitem WHERE l_shipdate > '2015-01-01' AND l_shipdate < '2015-02-02') AS guide_range_min_qty,
       (SELECT COUNT(*) FROM lineitem
         WHERE l_quantity > SOME (SELECT l_quantity FROM lineitem WHERE l_shipdate > '2015-01-01' AND l_shipdate < '2015-02-02')) AS guide_rows,
       (SELECT COUNT(*) FROM lineitem) AS total_rows;

-- ⑤ 执行计划：> SOME 如何执行
EXPLAIN SELECT l_linenumber, l_orderkey, l_tax FROM lineitem
 WHERE l_quantity > SOME (SELECT l_quantity FROM lineitem WHERE l_shipdate BETWEEN '2015-01-02' AND '2015-01-03');

-- ===================== 查询 15-2 =====================
-- 题意：订单状态为 'O'（外层条件），总价 > 部分 "2020 年之后下单" 的订单的总价；列出订单 key、客户 key、收银员
-- 口径："2020 年之后" 取 o_orderdate >= '2020-01-01'（含 2020 年，与指导书答案的日期一致）
-- ⑥ 主答案：行数（预期 146319）+ 前 20 行
SELECT COUNT(*) AS q15_2_rows FROM orders
 WHERE o_orderstatus = 'O'
   AND o_totalprice > SOME (SELECT o_totalprice FROM orders WHERE o_orderdate >= '2020-01-01');
SELECT o_orderkey, o_custkey, o_clerk, o_totalprice FROM orders
 WHERE o_orderstatus = 'O'
   AND o_totalprice > SOME (SELECT o_totalprice FROM orders WHERE o_orderdate >= '2020-01-01')
 ORDER BY o_orderkey LIMIT 20;

-- ⑦ 指导书写法：'O' 放进了子查询，外层不限状态（预期 299995 行）
SELECT COUNT(*) AS guide_rows FROM orders
 WHERE o_totalprice > SOME (SELECT o_totalprice FROM orders WHERE o_orderstatus = 'O' AND o_orderdate >= '2020-01-01');

-- ⑧ 口径对照：子查询集合的最小值；若 "2020 年之后" 理解为 >= 2021-01-01 的结果
SELECT (SELECT MIN(o_totalprice) FROM orders WHERE o_orderdate >= '2020-01-01') AS min_price_2020_on,
       (SELECT MIN(o_totalprice) FROM orders WHERE o_orderstatus = 'O' AND o_orderdate >= '2020-01-01') AS min_price_guide_set,
       (SELECT COUNT(*) FROM orders WHERE o_orderstatus = 'O') AS status_o_orders,
       (SELECT COUNT(*) FROM orders WHERE o_orderstatus = 'O'
           AND o_totalprice > SOME (SELECT o_totalprice FROM orders WHERE o_orderdate >= '2021-01-01')) AS rows_if_2021_on;
