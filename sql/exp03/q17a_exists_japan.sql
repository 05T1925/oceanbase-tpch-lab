-- 第 3 章 · 查询 17-1：EXISTS —— 国家为日本、账户余额 > 5000 的供应商 —— 指导书 03 §2.3.6
-- 运行：bash scripts/run_sql.sh sql/exp03/q17a_exists_japan.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 主答案：余额条件放外层（它只与 supplier 有关），EXISTS 子查询只表达"所在国家是 JAPAN"（预期 42 家）
SELECT COUNT(*) AS q17_1_rows FROM supplier s
 WHERE s.s_acctbal > 5000
   AND EXISTS (SELECT 1 FROM nation n WHERE n.n_nationkey = s.s_nationkey AND n.n_name = 'JAPAN');
SELECT s.s_suppkey, s.s_name, s.s_acctbal FROM supplier s
 WHERE s.s_acctbal > 5000
   AND EXISTS (SELECT 1 FROM nation n WHERE n.n_nationkey = s.s_nationkey AND n.n_name = 'JAPAN')
 ORDER BY s.s_suppkey LIMIT 20;

-- ② 指导书写法：把外层列 s_acctbal 的条件写进子查询（相关条件），语义相同但可读性差；结果应一致
SELECT 'outer_balance' AS w, COUNT(*) AS n, SUM(CRC32(s_suppkey)) AS crc FROM supplier s
 WHERE s.s_acctbal > 5000 AND EXISTS (SELECT 1 FROM nation n WHERE n.n_nationkey = s.s_nationkey AND n.n_name = 'JAPAN')
UNION ALL
SELECT 'guide_balance_in_subquery', COUNT(*), SUM(CRC32(s_suppkey)) FROM supplier
 WHERE EXISTS (SELECT * FROM nation WHERE n_nationkey = s_nationkey AND n_name = 'JAPAN' AND s_acctbal > 5000);

-- ③ 规模参照：日本的供应商总数
SELECT n.n_nationkey, n.n_name, COUNT(*) AS suppliers, SUM(s.s_acctbal > 5000) AS acctbal_gt_5000
  FROM supplier s JOIN nation n ON s.s_nationkey = n.n_nationkey WHERE n.n_name = 'JAPAN'
 GROUP BY n.n_nationkey, n.n_name;

-- ④ 执行计划：EXISTS 是否被改写为 SEMI JOIN
EXPLAIN SELECT s.s_suppkey FROM supplier s
 WHERE s.s_acctbal > 5000
   AND EXISTS (SELECT 1 FROM nation n WHERE n.n_nationkey = s.s_nationkey AND n.n_name = 'JAPAN');
