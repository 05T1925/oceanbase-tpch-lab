SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 2.3.2 补充：t232_join_index.log 中指导书的两条查询都被改写成 LIMIT 1 ——
-- l_suppkey = 10 经等值传递得到 s_suppkey = 10，两列都是常量，DISTINCT 的结果至多 1 行，于是 DISTINCT 变成 LIMIT 1，
-- 金表上的"全表扫描"找到第一行匹配就停。扫描能多早停下，取决于第一行匹配在表中的位置（金表按主键 (l_orderkey, l_linenumber) 组织）。
SET ob_query_timeout = 600000000;
-- 第一条匹配之前有多少行（全表扫描在找到它之前要读的行数）
SELECT 'l_suppkey=10' AS cond, MIN(l_orderkey) AS first_orderkey,
       (SELECT COUNT(*) FROM lineitem WHERE l_orderkey < (SELECT MIN(l_orderkey) FROM lineitem WHERE l_suppkey = 10)) AS rows_before
  FROM lineitem WHERE l_suppkey = 10
UNION ALL
SELECT 'l_partkey=928', MIN(l_orderkey),
       (SELECT COUNT(*) FROM lineitem WHERE l_orderkey < (SELECT MIN(l_orderkey) FROM lineitem WHERE l_partkey = 928))
  FROM lineitem WHERE l_partkey = 928;
-- 不写 DISTINCT 时没有 LIMIT（要返回全部 591 行）
EXPLAIN SELECT l_suppkey, s_phone FROM lineitem, supplier WHERE l_suppkey = 10 AND l_suppkey = supplier.s_suppkey;
EXPLAIN SELECT l_suppkey, s_phone FROM e08_lineitem, supplier WHERE l_suppkey = 10 AND l_suppkey = supplier.s_suppkey;
-- 改写记录在 Outline Data 里
EXPLAIN OUTLINE SELECT DISTINCT l_suppkey, s_phone FROM lineitem, supplier WHERE l_suppkey = 10 AND l_suppkey = supplier.s_suppkey;
SELECT NOW() AS t232b_end;
