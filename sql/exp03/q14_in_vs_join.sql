-- 第 3 章 · 查询 14：明细折扣 < 0.01 的订单 key 与客户姓名 —— IN 子查询 vs 多表连接 —— 指导书 03 §2.3.6
-- 计时另见 sql/exp03/timing/t14_in_join.sql。运行：bash scripts/run_sql.sh sql/exp03/q14_in_vs_join.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- ① 规模：折扣 < 0.01（即 0.00 这一档）的明细数与不同订单数（预期 108372 / 90939）
SELECT COUNT(*) AS line_rows, COUNT(DISTINCT l_orderkey) AS distinct_orders FROM lineitem WHERE l_discount < 0.01;

-- ② IN 子查询版（主答案）：每个订单一行
SELECT COUNT(*) AS in_rows FROM (
  SELECT o.o_orderkey, c.c_name
    FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey
   WHERE o.o_orderkey IN (SELECT l_orderkey FROM lineitem WHERE l_discount < 0.01)) t;
SELECT o.o_orderkey, c.c_name
  FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey
 WHERE o.o_orderkey IN (SELECT l_orderkey FROM lineitem WHERE l_discount < 0.01)
 ORDER BY o.o_orderkey LIMIT 20;

-- ③ 多表连接版：不加 DISTINCT 时，一个订单里有几条折扣为 0 的明细就重复几次
SELECT COUNT(*) AS join_rows_no_distinct FROM (
  SELECT o.o_orderkey, c.c_name
    FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey JOIN lineitem l ON l.l_orderkey = o.o_orderkey
   WHERE l.l_discount < 0.01) t;
SELECT COUNT(*) AS join_rows_distinct FROM (
  SELECT DISTINCT o.o_orderkey, c.c_name
    FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey JOIN lineitem l ON l.l_orderkey = o.o_orderkey
   WHERE l.l_discount < 0.01) t;

-- ④ 等价性：IN 版 与 连接+DISTINCT 版 的行数 + 校验和（不加 DISTINCT 的连接版作反例）
SELECT 'in_subquery' AS w, COUNT(*) AS n, SUM(CRC32(CONCAT_WS('|', o_orderkey, c_name))) AS crc FROM (
  SELECT o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey
   WHERE o.o_orderkey IN (SELECT l_orderkey FROM lineitem WHERE l_discount < 0.01)) t
UNION ALL
SELECT 'join_distinct', COUNT(*), SUM(CRC32(CONCAT_WS('|', o_orderkey, c_name))) FROM (
  SELECT DISTINCT o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey
    JOIN lineitem l ON l.l_orderkey = o.o_orderkey WHERE l.l_discount < 0.01) t
UNION ALL
SELECT 'join_no_distinct', COUNT(*), SUM(CRC32(CONCAT_WS('|', o_orderkey, c_name))) FROM (
  SELECT o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey
    JOIN lineitem l ON l.l_orderkey = o.o_orderkey WHERE l.l_discount < 0.01) t;

-- ⑤ 指导书连接版写的是 SELECT DISTINCT l_orderkey, c_name（取明细表的 key），与 o_orderkey 等值，结果相同
SELECT COUNT(*) AS guide_join_rows FROM (
  SELECT DISTINCT l_orderkey, c_name FROM orders, customer, lineitem
   WHERE o_orderkey = l_orderkey AND c_custkey = o_custkey AND l_discount < 0.01) t;

-- ⑥ 执行计划：IN 是否被改写为 SEMI JOIN；连接版的去重算子在哪里
EXPLAIN
SELECT o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey
 WHERE o.o_orderkey IN (SELECT l_orderkey FROM lineitem WHERE l_discount < 0.01);
EXPLAIN
SELECT DISTINCT o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey
  JOIN lineitem l ON l.l_orderkey = o.o_orderkey WHERE l.l_discount < 0.01;
