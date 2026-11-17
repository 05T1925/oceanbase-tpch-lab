-- 第 3 章 · 查询 6：账户余额最大的供应商 —— EXCEPT / NOT EXISTS / MAX（另附 MINUS、>= ALL 对照）
--   指导书 03 §2.3.3；元组变量写法参照教材 3.4.1（同一张表取两个别名做自比较）
-- 计时另见 sql/exp03/timing/t06_max.sql。运行：bash scripts/run_sql.sh sql/exp03/q06_max_acctbal.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① EXCEPT：全部供应商 − "存在比自己余额更大的供应商"的供应商（指导书原句，括号写法 OB 可接受）
SELECT s_suppkey, s_name, s_acctbal FROM supplier
EXCEPT (
  SELECT t1.s_suppkey, t1.s_name, t1.s_acctbal FROM supplier t1, supplier t2
   WHERE t1.s_acctbal < t2.s_acctbal);

-- ② NOT EXISTS：不存在余额比我大的供应商
SELECT s1.s_suppkey, s1.s_name, s1.s_acctbal
  FROM supplier s1
 WHERE NOT EXISTS (SELECT 1 FROM supplier s2 WHERE s1.s_acctbal < s2.s_acctbal);

-- ③ MAX 子查询
SELECT s_suppkey, s_name, s_acctbal FROM supplier
 WHERE s_acctbal = (SELECT MAX(s_acctbal) FROM supplier);

-- ④ MINUS：OB MySQL 模式下是 EXCEPT 的同义词
SELECT s_suppkey, s_name, s_acctbal FROM supplier
MINUS
SELECT t1.s_suppkey, t1.s_name, t1.s_acctbal FROM supplier t1, supplier t2
 WHERE t1.s_acctbal < t2.s_acctbal;

-- ⑤ 等价性：行数 + 校验和（四种写法必须完全一致）
SELECT 'except' AS w, COUNT(*) AS n, SUM(CRC32(CONCAT_WS('|', s_suppkey, s_name, s_acctbal))) AS crc FROM (
  SELECT s_suppkey, s_name, s_acctbal FROM supplier
  EXCEPT
  SELECT t1.s_suppkey, t1.s_name, t1.s_acctbal FROM supplier t1, supplier t2 WHERE t1.s_acctbal < t2.s_acctbal) x
UNION ALL
SELECT 'not_exists', COUNT(*), SUM(CRC32(CONCAT_WS('|', s_suppkey, s_name, s_acctbal))) FROM (
  SELECT s1.s_suppkey, s1.s_name, s1.s_acctbal FROM supplier s1
   WHERE NOT EXISTS (SELECT 1 FROM supplier s2 WHERE s1.s_acctbal < s2.s_acctbal)) x
UNION ALL
SELECT 'max', COUNT(*), SUM(CRC32(CONCAT_WS('|', s_suppkey, s_name, s_acctbal))) FROM (
  SELECT s_suppkey, s_name, s_acctbal FROM supplier WHERE s_acctbal = (SELECT MAX(s_acctbal) FROM supplier)) x
UNION ALL
SELECT 'minus', COUNT(*), SUM(CRC32(CONCAT_WS('|', s_suppkey, s_name, s_acctbal))) FROM (
  SELECT s_suppkey, s_name, s_acctbal FROM supplier
  MINUS
  SELECT t1.s_suppkey, t1.s_name, t1.s_acctbal FROM supplier t1, supplier t2 WHERE t1.s_acctbal < t2.s_acctbal) x;

-- ⑥ EXCEPT 写法的代价来源：被减去的那一半是 2000×2000 自连接，满足 t1 < t2 的组合数
SELECT COUNT(*) AS self_join_pairs_t1_lt_t2, COUNT(DISTINCT t1.s_suppkey) AS t1_distinct
  FROM supplier t1, supplier t2 WHERE t1.s_acctbal < t2.s_acctbal;
SELECT COUNT(*) AS suppliers, COUNT(DISTINCT s_acctbal) AS distinct_acctbal FROM supplier;

-- ⑦ 执行计划（计时前先看计划，判断三者是否可比）
EXPLAIN SELECT s_suppkey, s_name, s_acctbal FROM supplier
EXCEPT SELECT t1.s_suppkey, t1.s_name, t1.s_acctbal FROM supplier t1, supplier t2 WHERE t1.s_acctbal < t2.s_acctbal;
EXPLAIN SELECT s1.s_suppkey, s1.s_name, s1.s_acctbal FROM supplier s1
 WHERE NOT EXISTS (SELECT 1 FROM supplier s2 WHERE s1.s_acctbal < s2.s_acctbal);
EXPLAIN SELECT s_suppkey, s_name, s_acctbal FROM supplier WHERE s_acctbal = (SELECT MAX(s_acctbal) FROM supplier);
