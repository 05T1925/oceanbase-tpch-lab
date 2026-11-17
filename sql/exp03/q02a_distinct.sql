-- 第 3 章 · 查询 2（a）：DISTINCT 去重版 —— 指导书 03 §2.3.1
-- 参数：数量 [10, 50]、退货标志 'N'、价格 l_extendedprice >= 10000
--   理由：l_quantity 上限就是 50（基线 A7），指导书的 [10,100] 与 [10,50] 等价，这里写成有意义的上界；
--         结果约 50 万行，足以放大 DISTINCT 的去重开销，便于与 q02b（不去重）比较。
-- 计时另见 sql/exp03/timing/t02_distinct.sql（同会话 预热1+正式5）。本文件只给结果规模、样例和计划。
-- 运行：bash scripts/run_sql.sh sql/exp03/q02a_distinct.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- ① 结果行数（外包 COUNT 只为不刷屏；被测语义见 ③）
SELECT COUNT(*) AS distinct_rows FROM (
  SELECT DISTINCT l_orderkey, l_suppkey, l_extendedprice
    FROM lineitem
   WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000
) t;

-- ② 去重到底去掉了几行：同一订单里"同一供应商 + 同一价格"出现多次的组
SELECT COUNT(*) AS dup_groups, SUM(cnt) - COUNT(*) AS rows_removed_by_distinct FROM (
  SELECT l_orderkey, l_suppkey, l_extendedprice, COUNT(*) AS cnt
    FROM lineitem
   WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000
   GROUP BY l_orderkey, l_suppkey, l_extendedprice HAVING COUNT(*) > 1
) d;
SELECT l_orderkey, l_linenumber, l_suppkey, l_partkey, l_quantity, l_extendedprice
  FROM lineitem
 WHERE (l_orderkey, l_suppkey, l_extendedprice) IN (
        SELECT l_orderkey, l_suppkey, l_extendedprice FROM lineitem
         WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000
         GROUP BY l_orderkey, l_suppkey, l_extendedprice HAVING COUNT(*) > 1)
 ORDER BY l_orderkey, l_linenumber LIMIT 20;

-- ③ 主答案（展示前 20 行）：按价格从高到低
SELECT DISTINCT l_orderkey, l_suppkey, l_extendedprice
  FROM lineitem
 WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000
 ORDER BY l_extendedprice DESC
 LIMIT 20;

-- ④ 执行计划（看是否多了 HASH DISTINCT / MERGE DISTINCT 一类算子）
EXPLAIN
SELECT DISTINCT l_orderkey, l_suppkey, l_extendedprice
  FROM lineitem
 WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000
 ORDER BY l_extendedprice DESC;

-- ⑤ 对照：当投影列远离"键"时 DISTINCT 才有明显作用（只取供应商 key）
SELECT COUNT(*) AS rows_all, COUNT(DISTINCT l_suppkey) AS distinct_suppkey
  FROM lineitem
 WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000;
