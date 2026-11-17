SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 2.3.8 FROM 中存在多余的关系表（查询非最简）。
-- 指导书：lineitem ⋈ orders 的 DISTINCT o_custkey（预期 19999）vs 多加 part 及 l_partkey = p_partkey。
-- 金表的外键：lineitem (l_partkey, l_suppkey) → partsupp、lineitem.l_orderkey → orders；lineitem 到 part 没有直接外键。
-- 三组对照（E3 / C9 方法）：
--   ① 多余表 part（无直接外键）→ 预期不能消除；
--   ② 多余表 partsupp，按外键的两列连接 → 内连接由外键保证"每行恰好匹配一行"，可以消除？
--   ③ 同②但用无外键的副本 e08_lineitem（LIKE 不复制外键，E14；副本上也没有 CHECK，避免 E16）→ 不能消除；
--   ④ 同②但连接键写成 +0 → 阻止改写。
-- 计时：sql/exp08/timing/t8381_redundant.sql（DISTINCT 结果 19999 行，包成 COUNT + SUM）。
SET ob_query_timeout = 600000000;

SELECT constraint_name, table_name, column_name, referenced_table_name, referenced_column_name
  FROM information_schema.KEY_COLUMN_USAGE
 WHERE table_schema = DATABASE() AND table_name IN ('lineitem', 'e08_lineitem') AND referenced_table_name IS NOT NULL
 ORDER BY table_name, constraint_name, ordinal_position;
SELECT COUNT(*) AS checks_on_e08_lineitem FROM information_schema.TABLE_CONSTRAINTS WHERE table_schema = DATABASE() AND table_name = 'e08_lineitem' AND constraint_type = 'CHECK';

-- 结果（五种写法都应为 19999）
SELECT 'base' AS w, COUNT(*) AS n, SUM(o_custkey) AS s FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders WHERE lineitem.l_orderkey = orders.o_orderkey) t
UNION ALL
SELECT 'plus_part', COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, part
  WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = part.p_partkey) t
UNION ALL
SELECT 'plus_partsupp_fk', COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp
  WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = partsupp.ps_partkey AND lineitem.l_suppkey = partsupp.ps_suppkey) t
UNION ALL
SELECT 'e08_nofk_partsupp', COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM e08_lineitem, orders, partsupp
  WHERE e08_lineitem.l_orderkey = orders.o_orderkey AND e08_lineitem.l_partkey = partsupp.ps_partkey AND e08_lineitem.l_suppkey = partsupp.ps_suppkey) t
UNION ALL
SELECT 'plus_partsupp_plus0', COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp
  WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey + 0 = partsupp.ps_partkey AND lineitem.l_suppkey + 0 = partsupp.ps_suppkey) t;

-- 计划
EXPLAIN SELECT DISTINCT orders.o_custkey FROM lineitem, orders WHERE lineitem.l_orderkey = orders.o_orderkey;
EXPLAIN SELECT DISTINCT orders.o_custkey FROM lineitem, orders, part
  WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = part.p_partkey;
EXPLAIN SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp
  WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = partsupp.ps_partkey AND lineitem.l_suppkey = partsupp.ps_suppkey;
EXPLAIN OUTLINE SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp
  WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = partsupp.ps_partkey AND lineitem.l_suppkey = partsupp.ps_suppkey;
EXPLAIN SELECT DISTINCT orders.o_custkey FROM e08_lineitem, orders, partsupp
  WHERE e08_lineitem.l_orderkey = orders.o_orderkey AND e08_lineitem.l_partkey = partsupp.ps_partkey AND e08_lineitem.l_suppkey = partsupp.ps_suppkey;
EXPLAIN SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp
  WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey + 0 = partsupp.ps_partkey AND lineitem.l_suppkey + 0 = partsupp.ps_suppkey;
-- 只按外键的一列连接 partsupp（l_partkey = ps_partkey）：每行会匹配 4 行（每个零件 4 家供应商），不能消除
EXPLAIN SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp
  WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = partsupp.ps_partkey;
-- 不带 DISTINCT 的计数：多余的连接若改变行数就不是"多余"（part 按主键连接，每行恰好 1 行，行数不变）
SELECT 'base' AS w, COUNT(*) AS n FROM lineitem, orders WHERE lineitem.l_orderkey = orders.o_orderkey
UNION ALL
SELECT 'plus_part', COUNT(*) FROM lineitem, orders, part WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = part.p_partkey;
SELECT NOW() AS t238_end;
