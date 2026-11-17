SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 2.1 执行计划的查看与分析（金表，T0 之后：8 张金表已有统计信息）。
-- 两条指定查询：
--   ① 零件零售价 < 920 且在 partsupp 中供应商 key 为 5 的零件 key（预期 11 件）
--   ② 客户余额 < 1000 且国家为 ALGERIA 的客户名与电话（预期 5496 个；全部客户在 ALGERIA，国家条件不过滤任何行，A4）
-- 用 EXPLAIN BASIC / EXPLAIN / EXPLAIN EXTENDED / EXPLAIN FORMAT=JSON / EXPLAIN OUTLINE / EXPLAIN PARTITIONS 看同一个计划；
-- JSON 另存为 logs/exp08/t21_q1_plan.json、t21_q2_plan.json（sql/exp08/t21_save_json.sh）。
-- 无统计信息时的计划见 t0_stats_before.log ⑥，副本上的前后对照见 t0_stats_compare.log。
SET ob_query_timeout = 600000000;

-- ===== ① =====
SELECT p.p_partkey
  FROM part p, partsupp ps
 WHERE p.p_retailprice < 920 AND ps.ps_suppkey = 5 AND p.p_partkey = ps.ps_partkey
 ORDER BY p.p_partkey;
-- 带 DISTINCT 的写法：结果相同；看优化器是否消除 DISTINCT（(ps_partkey, ps_suppkey) 是主键，ps_suppkey 固定为 5 时 ps_partkey 不重复）
SELECT COUNT(*) AS n, SUM(p_partkey) AS s FROM (SELECT DISTINCT p.p_partkey FROM part p, partsupp ps
 WHERE p.p_retailprice < 920 AND ps.ps_suppkey = 5 AND p.p_partkey = ps.ps_partkey) t;
EXPLAIN BASIC SELECT p.p_partkey FROM part p, partsupp ps
 WHERE p.p_retailprice < 920 AND ps.ps_suppkey = 5 AND p.p_partkey = ps.ps_partkey;
EXPLAIN SELECT p.p_partkey FROM part p, partsupp ps
 WHERE p.p_retailprice < 920 AND ps.ps_suppkey = 5 AND p.p_partkey = ps.ps_partkey;
EXPLAIN SELECT DISTINCT p.p_partkey FROM part p, partsupp ps
 WHERE p.p_retailprice < 920 AND ps.ps_suppkey = 5 AND p.p_partkey = ps.ps_partkey;
EXPLAIN EXTENDED SELECT p.p_partkey FROM part p, partsupp ps
 WHERE p.p_retailprice < 920 AND ps.ps_suppkey = 5 AND p.p_partkey = ps.ps_partkey;
EXPLAIN OUTLINE SELECT p.p_partkey FROM part p, partsupp ps
 WHERE p.p_retailprice < 920 AND ps.ps_suppkey = 5 AND p.p_partkey = ps.ps_partkey;
EXPLAIN PARTITIONS SELECT p.p_partkey FROM part p, partsupp ps
 WHERE p.p_retailprice < 920 AND ps.ps_suppkey = 5 AND p.p_partkey = ps.ps_partkey;
EXPLAIN FORMAT = JSON SELECT p.p_partkey FROM part p, partsupp ps
 WHERE p.p_retailprice < 920 AND ps.ps_suppkey = 5 AND p.p_partkey = ps.ps_partkey;
-- 真实的选择度：ps_suppkey = 5 的 partsupp 行数、零售价 < 920 的零件数
SELECT (SELECT COUNT(*) FROM partsupp WHERE ps_suppkey = 5) AS ps_supp5,
       (SELECT COUNT(*) FROM part WHERE p_retailprice < 920) AS part_lt920,
       (SELECT COUNT(*) FROM part) AS part_all;

-- ===== ② =====
SELECT COUNT(*) AS n, SUM(CRC32(CONCAT_WS('|', c.c_name, c.c_phone))) AS crc
  FROM customer c, nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'ALGERIA' AND c.c_nationkey = n.n_nationkey;
SELECT c.c_name, c.c_phone
  FROM customer c, nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'ALGERIA' AND c.c_nationkey = n.n_nationkey
 ORDER BY c.c_custkey LIMIT 10;
EXPLAIN BASIC SELECT c.c_name, c.c_phone FROM customer c, nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'ALGERIA' AND c.c_nationkey = n.n_nationkey;
EXPLAIN SELECT c.c_name, c.c_phone FROM customer c, nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'ALGERIA' AND c.c_nationkey = n.n_nationkey;
EXPLAIN EXTENDED SELECT c.c_name, c.c_phone FROM customer c, nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'ALGERIA' AND c.c_nationkey = n.n_nationkey;
EXPLAIN OUTLINE SELECT c.c_name, c.c_phone FROM customer c, nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'ALGERIA' AND c.c_nationkey = n.n_nationkey;
EXPLAIN FORMAT = JSON SELECT c.c_name, c.c_phone FROM customer c, nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'ALGERIA' AND c.c_nationkey = n.n_nationkey;
-- 两个过滤条件各自的真实行数：国家条件不过滤
SELECT (SELECT COUNT(*) FROM customer WHERE c_acctbal < 1000) AS acctbal_lt1000,
       (SELECT COUNT(*) FROM customer c JOIN nation n ON c.c_nationkey = n.n_nationkey WHERE n.n_name = 'ALGERIA') AS in_algeria,
       (SELECT COUNT(*) FROM customer) AS customers;

-- ===== 指导书 §2.1 的示例：lineitem ⋈ part ⋈ orders，p_partkey = 1（指导书称 MERGE JOIN + 笛卡尔 NESTED-LOOP + MATERIAL） =====
SELECT COUNT(*) AS n, SUM(A.l_extendedprice) AS s
  FROM lineitem AS A, part AS B, orders AS C
 WHERE A.l_partkey = B.p_partkey AND A.l_orderkey = C.o_orderkey AND B.p_partkey = 1;
EXPLAIN SELECT A.l_extendedprice, C.o_orderstatus FROM lineitem AS A, part AS B, orders AS C
 WHERE A.l_partkey = B.p_partkey AND A.l_orderkey = C.o_orderkey AND B.p_partkey = 1;

-- ===== 实验目的中的 INSERT / UPDATE / DELETE 的计划（在副本上 EXPLAIN；EXPLAIN 不执行语句） =====
EXPLAIN UPDATE e08_customer SET c_acctbal = c_acctbal + 1 WHERE c_custkey = 10;
EXPLAIN DELETE FROM e08_customer WHERE c_acctbal < -990;
EXPLAIN INSERT INTO e08_nation SELECT * FROM nation WHERE n_regionkey = 0;
SELECT NOW() AS t21_end;
