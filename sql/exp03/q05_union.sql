-- 第 3 章 · 查询 5：UNION 与 UNION ALL —— 指导书 03 §2.3.3
--   条件：(1) 发货日期早于 2016-01-01，或 (2) 数量大于 100（l_quantity 最大 50 → 分支 2 恒为空，基线 A7）
-- 计时另见 sql/exp03/timing/t05_union.sql。运行：bash scripts/run_sql.sh sql/exp03/q05_union.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- ① 两个分支各自的行数与不同订单数（预期：151587 行 / 41621 单；0 行）
SELECT 'branch1_ship_lt_2016' AS branch, COUNT(*) AS n_rows, COUNT(DISTINCT l_orderkey) AS n_orders
  FROM lineitem WHERE l_shipdate < '2016-01-01'
UNION ALL
SELECT 'branch2_qty_gt_100', COUNT(*), COUNT(DISTINCT l_orderkey)
  FROM lineitem WHERE l_quantity > 100;
SELECT MAX(l_quantity) AS max_quantity FROM lineitem;

-- ② UNION ALL：行数（预期 151587 = 分支 1 行数 + 0）
SELECT COUNT(*) AS union_all_rows FROM (
  SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01'
  UNION ALL
  SELECT l_orderkey FROM lineitem WHERE l_quantity > 100
) t;

-- ③ UNION：行数（预期 41621）。分支 2 为空，仍比 UNION ALL 少 10 万多行 →
--    UNION 的去重作用于整个结果集（同一分支内部的重复 l_orderkey 也被去掉），不只是"两个分支之间"
SELECT COUNT(*) AS union_rows FROM (
  SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01'
  UNION
  SELECT l_orderkey FROM lineitem WHERE l_quantity > 100
) t;

-- ④ 两种写法的前 20 行（原句无 ORDER BY；这里加 ORDER BY 只为展示稳定）
SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01'
UNION ALL
SELECT l_orderkey FROM lineitem WHERE l_quantity > 100
ORDER BY l_orderkey LIMIT 20;
SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01'
UNION
SELECT l_orderkey FROM lineitem WHERE l_quantity > 100
ORDER BY l_orderkey LIMIT 20;

-- ⑤ 等价性：UNION 的结果 = 分支 1 的 DISTINCT l_orderkey（行数 + 校验和）
SELECT 'union' AS w, COUNT(*) AS n, SUM(CRC32(l_orderkey)) AS crc FROM (
  SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01'
  UNION
  SELECT l_orderkey FROM lineitem WHERE l_quantity > 100) t
UNION ALL
SELECT 'distinct_branch1', COUNT(*), SUM(CRC32(l_orderkey)) FROM (
  SELECT DISTINCT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01') t;

-- ⑥ 执行计划：UNION ALL 只是拼接；UNION 多一个去重算子（HASH UNION / MERGE UNION 一类）
EXPLAIN
SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01'
UNION ALL
SELECT l_orderkey FROM lineitem WHERE l_quantity > 100;
EXPLAIN
SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01'
UNION
SELECT l_orderkey FROM lineitem WHERE l_quantity > 100;

-- ⑦ 计时组 t05 的 C/D 写法（外包 COUNT，只回传 1 行）的计划：确认外包后 UNION 的去重算子仍在、UNION ALL 仍是拼接
EXPLAIN SELECT COUNT(*) FROM (
  SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01'
  UNION ALL
  SELECT l_orderkey FROM lineitem WHERE l_quantity > 100) t;
EXPLAIN SELECT COUNT(*) FROM (
  SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01'
  UNION
  SELECT l_orderkey FROM lineitem WHERE l_quantity > 100) t;

-- ⑧ 对照（计时组 t05 的 E/F）：同样的条件，但输出无序列 l_suppkey —— 输入不再按输出列有序，UNION 需要另做去重
SELECT COUNT(*) AS union_all_suppkey_rows FROM (
  SELECT l_suppkey FROM lineitem WHERE l_shipdate < '2016-01-01'
  UNION ALL
  SELECT l_suppkey FROM lineitem WHERE l_quantity > 100) t;
SELECT COUNT(*) AS union_suppkey_rows FROM (
  SELECT l_suppkey FROM lineitem WHERE l_shipdate < '2016-01-01'
  UNION
  SELECT l_suppkey FROM lineitem WHERE l_quantity > 100) t;
EXPLAIN SELECT COUNT(*) FROM (
  SELECT l_suppkey FROM lineitem WHERE l_shipdate < '2016-01-01'
  UNION
  SELECT l_suppkey FROM lineitem WHERE l_quantity > 100) t;
