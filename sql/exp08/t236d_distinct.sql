SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 2.3.6' SELECT 子句中有无 DISTINCT（金表，有统计信息；两个要求都做）。
-- (1) 订单状态 'O' 且优先级 '4-NOT SPECIFIED' 的订单 key（预期 29224 行）；(2) 国家 1 且余额 < 1000 的供应商 key（预期 17 行）。
-- 指导书结论：o_orderkey 是主键，DISTINCT 被优化器消除，两条计划相同。
-- 对照：①非唯一列 o_custkey 上的 DISTINCT（要真正去重，HASH DISTINCT）；
--       ②数据同样唯一、但没有主键 / 唯一约束的副本 e08_supplier（堆表，s_suppkey 上只有非唯一二级索引）——DISTINCT 能否消除。
-- 计时：sql/exp08/timing/t8363_distinct.sql。
SET ob_query_timeout = 600000000;

-- ===== (1) =====
SELECT 'no_distinct' AS w, COUNT(*) AS n, SUM(o_orderkey) AS s FROM (SELECT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t
UNION ALL
SELECT 'distinct', COUNT(*), SUM(o_orderkey) FROM (SELECT DISTINCT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
EXPLAIN SELECT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED';
EXPLAIN SELECT DISTINCT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED';
EXPLAIN OUTLINE SELECT DISTINCT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED';
-- 对照①：非唯一列
SELECT 'custkey_no_distinct' AS w, COUNT(*) AS n FROM (SELECT o_custkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t
UNION ALL
SELECT 'custkey_distinct', COUNT(*) FROM (SELECT DISTINCT o_custkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t;
EXPLAIN SELECT DISTINCT o_custkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED';

-- ===== (2) =====
SELECT s_suppkey, s_acctbal FROM supplier WHERE s_nationkey = 1 AND s_acctbal < 1000 ORDER BY s_suppkey;
EXPLAIN SELECT s_suppkey FROM supplier WHERE s_nationkey = 1 AND s_acctbal < 1000;
EXPLAIN SELECT DISTINCT s_suppkey FROM supplier WHERE s_nationkey = 1 AND s_acctbal < 1000;
-- 对照②：无主键副本（数据相同、s_suppkey 实际唯一，但没有约束告诉优化器）
SHOW INDEX FROM e08_supplier;
SELECT COUNT(*) AS n, COUNT(DISTINCT s_suppkey) AS distinct_keys FROM e08_supplier;
EXPLAIN SELECT DISTINCT s_suppkey FROM e08_supplier WHERE s_nationkey = 1 AND s_acctbal < 1000;
SELECT 'e08_distinct' AS w, COUNT(*) AS n, SUM(s_suppkey) AS s FROM (SELECT DISTINCT s_suppkey FROM e08_supplier WHERE s_nationkey = 1 AND s_acctbal < 1000) t
UNION ALL
SELECT 'gold_distinct', COUNT(*), SUM(s_suppkey) FROM (SELECT DISTINCT s_suppkey FROM supplier WHERE s_nationkey = 1 AND s_acctbal < 1000) t;
-- 对照③：大表上同样的"有无主键"——金表 lineitem（主键 (l_orderkey, l_linenumber)）vs 无主键副本 e08_lineitem
EXPLAIN SELECT DISTINCT l_orderkey, l_linenumber FROM lineitem WHERE l_shipdate >= '2021-01-01';
EXPLAIN SELECT DISTINCT l_orderkey, l_linenumber FROM e08_lineitem WHERE l_shipdate >= '2021-01-01';
SELECT NOW() AS t236d_end;
