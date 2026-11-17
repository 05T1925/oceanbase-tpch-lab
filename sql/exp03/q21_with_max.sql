-- 第 3 章 · 查询 21：WITH 临时视图 —— 零件供应数量最多的供应商 key 及其供应数量 —— 指导书 03 §2.3.7
--   "供应数量" 取 SUM(ps_availqty)（该供应商所有零件的可供数量之和）；"最多" = 等于最大值（并列全部列出）
-- 运行：bash scripts/run_sql.sh sql/exp03/q21_with_max.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 主答案：行数 + 前 20 个（预期 2000 家全部并列，total = 80）
WITH s AS (SELECT ps_suppkey, SUM(ps_availqty) AS total FROM partsupp GROUP BY ps_suppkey)
SELECT COUNT(*) AS suppliers_with_max, MIN(total) AS total_value FROM s WHERE total = (SELECT MAX(total) FROM s);
WITH s AS (SELECT ps_suppkey, SUM(ps_availqty) AS total FROM partsupp GROUP BY ps_suppkey)
SELECT ps_suppkey, total FROM s WHERE total = (SELECT MAX(total) FROM s) ORDER BY ps_suppkey LIMIT 20;

-- ② 数据特征：ps_availqty 全为 1（A5），每家供应商恰好 80 行 → 每家 total 都是 80
SELECT MIN(ps_availqty) AS min_availqty, MAX(ps_availqty) AS max_availqty, COUNT(*) AS rows_total FROM partsupp;

-- ③ 另一种理解"供应零件种类最多"（COUNT 而非 SUM）：同样全员并列 80
WITH k AS (SELECT ps_suppkey, COUNT(*) AS kinds FROM partsupp GROUP BY ps_suppkey)
SELECT COUNT(*) AS suppliers_with_max_kinds, MIN(kinds) AS kinds FROM k WHERE kinds = (SELECT MAX(kinds) FROM k);

-- ④ 指导书写法：对每个供应商取 MAX(ps_availqty) 后全部列出——没有求"最多"，输出的是每家单个零件的最大可供量
WITH supnum AS (
  SELECT s_suppkey, MAX(ps_availqty) AS quantity FROM supplier, part, partsupp
   WHERE s_suppkey = ps_suppkey AND p_partkey = ps_partkey
   GROUP BY s_suppkey)
SELECT COUNT(*) AS guide_rows, MIN(quantity) AS min_q, MAX(quantity) AS max_q FROM supnum;

-- ⑤ 执行计划（CTE s 被引用两次）
EXPLAIN
WITH s AS (SELECT ps_suppkey, SUM(ps_availqty) AS total FROM partsupp GROUP BY ps_suppkey)
SELECT ps_suppkey, total FROM s WHERE total = (SELECT MAX(total) FROM s);
