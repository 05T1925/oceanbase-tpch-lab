-- 第 3 章 · 查询 23：函数依赖 零件 key → 价格（l_partkey → l_extendedprice）是否成立；找出违例元组 —— 指导书 03 §2.3.8
-- 运行：bash scripts/run_sql.sh sql/exp03/q23_fd.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- ① 判定：同一 l_partkey 对应多个不同 l_extendedprice 的零件数（> 0 即不成立；预期 40000/40000 全部违例）
SELECT COUNT(*) AS violating_parts, (SELECT COUNT(DISTINCT l_partkey) FROM lineitem) AS parts_in_lineitem FROM (
  SELECT l_partkey FROM lineitem GROUP BY l_partkey HAVING COUNT(DISTINCT l_extendedprice) > 1) v;
SELECT l_partkey, COUNT(*) AS line_rows, COUNT(DISTINCT l_extendedprice) AS distinct_prices
  FROM lineitem GROUP BY l_partkey HAVING COUNT(DISTINCT l_extendedprice) > 1
 ORDER BY l_partkey LIMIT 10;

-- ② 导致不成立的元组：违例零件涉及的全部明细（全量约 120 万行，只给 COUNT + 前 20 行）
SELECT COUNT(*) AS violating_tuples FROM lineitem a
 WHERE a.l_partkey IN (SELECT b.l_partkey FROM lineitem b GROUP BY b.l_partkey HAVING COUNT(DISTINCT b.l_extendedprice) > 1);
SELECT a.l_partkey, a.l_orderkey, a.l_linenumber, a.l_quantity, a.l_extendedprice FROM lineitem a
 WHERE a.l_partkey IN (SELECT b.l_partkey FROM lineitem b GROUP BY b.l_partkey HAVING COUNT(DISTINCT b.l_extendedprice) > 1)
 ORDER BY a.l_partkey, a.l_extendedprice, a.l_orderkey LIMIT 20;

-- ③ 延伸：单价 = l_extendedprice / l_quantity 是否由零件决定（l_partkey → 单价）——预期成立（每件只有 1 个单价）
SELECT COUNT(*) AS parts_with_multiple_unit_price FROM (
  SELECT l_partkey FROM lineitem GROUP BY l_partkey
  HAVING COUNT(DISTINCT ROUND(l_extendedprice / l_quantity, 4)) > 1) u;

-- ④ 并且这个单价恰好等于 part.p_retailprice：l_extendedprice = l_quantity × p_retailprice（逐行核对）
SELECT COUNT(*) AS line_rows,
       SUM(l.l_extendedprice = l.l_quantity * p.p_retailprice) AS rows_price_eq_qty_x_retail,
       SUM(l.l_extendedprice <> l.l_quantity * p.p_retailprice) AS rows_mismatch
  FROM lineitem l JOIN part p ON l.l_partkey = p.p_partkey;
SELECT l.l_partkey, l.l_quantity, l.l_extendedprice, p.p_retailprice, l.l_quantity * p.p_retailprice AS qty_x_retail
  FROM lineitem l JOIN part p ON l.l_partkey = p.p_partkey
 ORDER BY l.l_partkey, l.l_quantity LIMIT 10;
