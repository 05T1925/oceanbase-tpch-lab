-- 第 3 章 · 查询 1：单表查询（复合条件 + 排序 + 重命名）—— 指导书 03 §2.3.1
-- 只读。运行：bash scripts/run_sql.sh sql/exp03/q01_single_table.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 基线：只按收银员过滤（预期 304 行，基线 §3 03-Q1）
SELECT COUNT(*) AS clerk951_orders FROM orders WHERE o_clerk = 'Clerk#000000951';

-- ② 选参数用的分布：该收银员每年的订单数、总价范围、总价落在 [100000,200000] 的单数
SELECT YEAR(o_orderdate) AS y, COUNT(*) AS orders, MIN(o_totalprice) AS min_price, MAX(o_totalprice) AS max_price,
       SUM(o_totalprice BETWEEN 100000 AND 200000) AS in_100k_200k
  FROM orders WHERE o_clerk = 'Clerk#000000951'
 GROUP BY YEAR(o_orderdate) ORDER BY y;

-- ③ 主答案：总价 [100000, 200000]（中等金额订单）、下单日期 2019-01-01～2020-12-31（数据中最近两个完整年度）
--    "订单优先级从高到低" = 1-URGENT 最先 → 字符串升序 ASC；"发货优先级从高到低" → 数值降序 DESC（本数据全为 0）
SELECT o_orderkey, o_custkey, o_orderstatus, o_totalprice, o_orderdate AS o_date, o_orderpriority, o_shippriority
  FROM orders
 WHERE o_clerk = 'Clerk#000000951'
   AND o_totalprice BETWEEN 100000 AND 200000
   AND o_orderdate BETWEEN '2019-01-01' AND '2020-12-31'
   AND o_orderstatus IS NOT NULL
 ORDER BY o_orderpriority ASC, o_shippriority DESC, o_orderkey;

-- ④ 排序方向对照：指导书写 ORDER BY o_orderpriority DESC，结果首行是 5-LOW（优先级最低），与"从高到低"相反
SELECT o_orderpriority, COUNT(*) AS orders
  FROM orders
 WHERE o_clerk = 'Clerk#000000951'
   AND o_totalprice BETWEEN 100000 AND 200000
   AND o_orderdate BETWEEN '2019-01-01' AND '2020-12-31'
 GROUP BY o_orderpriority ORDER BY o_orderpriority DESC;

-- ⑤ 指导书参数 [0,10000000] × [2015-01-01, 2021-12-30] 的选择性：等于没加条件（仍为 304 行）
SELECT COUNT(*) AS guide_params_rows
  FROM orders
 WHERE o_clerk = 'Clerk#000000951'
   AND o_totalprice BETWEEN 0 AND 10000000
   AND o_orderdate BETWEEN '2015-01-01' AND '2021-12-30'
   AND o_orderstatus IS NOT NULL;

-- ⑥ 两个"无区分度"的条件/排序键：o_orderstatus 列定义为 NOT NULL；o_shippriority 全表只有 0
SELECT SUM(o_orderstatus IS NULL) AS status_null_rows, COUNT(DISTINCT o_shippriority) AS shippriority_values,
       MIN(o_shippriority) AS min_sp, MAX(o_shippriority) AS max_sp
  FROM orders;
SELECT column_name, is_nullable FROM information_schema.COLUMNS
 WHERE table_schema = DATABASE() AND table_name = 'orders' AND column_name IN ('o_orderstatus', 'o_shippriority');
