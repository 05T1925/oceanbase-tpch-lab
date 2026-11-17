SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 2.3.7 UNION 与 UNION ALL（金表；两个要求都做）。
-- (1) part 与 partsupp 的零件 key：UNION 40000 行 / UNION ALL 200000 行；
-- (2) customer 与 orders 的客户 key：UNION 30000 行 / UNION ALL 330000 行。
-- 两者结果不同（UNION 去重），不是"等价写法"；比较的是去重的代价。
-- P2 Q5 发现"输入已按去重列有序时 UNION 不比 UNION ALL 慢"（notes/exp03）：(1) 两边都按 partkey 有序（part 主键、partsupp 主键前缀），
-- (2) 中 orders.o_custkey 无序，去重要 HASH。计时：sql/exp08/timing/t8371_union.sql（包成 COUNT + SUM，不把 20～33 万行传回客户端）。
SET ob_query_timeout = 600000000;

-- ===== (1) =====
SELECT 'union' AS w, COUNT(*) AS n, SUM(k) AS s FROM (SELECT p_partkey AS k FROM part UNION SELECT ps_partkey FROM partsupp) t
UNION ALL
SELECT 'union_all', COUNT(*), SUM(k) FROM (SELECT p_partkey AS k FROM part UNION ALL SELECT ps_partkey FROM partsupp) t;
EXPLAIN SELECT p_partkey FROM part UNION SELECT ps_partkey FROM partsupp;
EXPLAIN SELECT p_partkey FROM part UNION ALL SELECT ps_partkey FROM partsupp;
-- ===== (2) =====
SELECT 'union' AS w, COUNT(*) AS n, SUM(k) AS s FROM (SELECT c_custkey AS k FROM customer UNION SELECT o_custkey FROM orders) t
UNION ALL
SELECT 'union_all', COUNT(*), SUM(k) FROM (SELECT c_custkey AS k FROM customer UNION ALL SELECT o_custkey FROM orders) t;
EXPLAIN SELECT c_custkey FROM customer UNION SELECT o_custkey FROM orders;
EXPLAIN SELECT c_custkey FROM customer UNION ALL SELECT o_custkey FROM orders;
-- 计时用的包装写法：集合运算部分的计划不变
EXPLAIN SELECT COUNT(*), SUM(k) FROM (SELECT p_partkey AS k FROM part UNION SELECT ps_partkey FROM partsupp) t;
EXPLAIN SELECT COUNT(*), SUM(k) FROM (SELECT c_custkey AS k FROM customer UNION SELECT o_custkey FROM orders) t;
EXPLAIN SELECT COUNT(*), SUM(k) FROM (SELECT c_custkey AS k FROM customer UNION ALL SELECT o_custkey FROM orders) t;
SELECT NOW() AS t237_end;
