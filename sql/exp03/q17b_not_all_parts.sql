-- 第 3 章 · 查询 17-2："不能供应所有零件的供应商"—— EXISTS + EXCEPT —— 指导书 03 §2.3.6
--   s 不能供应所有零件 ⇔ "全部零件 − s 供应的零件" 非空
--   正确：WHERE EXISTS (SELECT p_partkey FROM part EXCEPT SELECT ps_partkey FROM partsupp WHERE ps_suppkey = s.s_suppkey)
--   指导书：WHERE NOT EXISTS (SELECT ps_partkey FROM partsupp WHERE ps_suppkey = s_suppkey EXCEPT SELECT p_partkey FROM part)
--          = "s 供应的零件 − 全部零件" 为空 = "s 供应的零件都是合法零件"——这由外键保证恒真，与"能否供应所有零件"无关
--   题目列出的 customer/nation/orders/lineitem 与语义无关，只需要 supplier、part、partsupp。
-- 运行：bash scripts/run_sql.sh sql/exp03/q17b_not_all_parts.sql
--   ⑥ 会建一张 80 行的小副本 e03_part_mini 演示两种写法的差别，文件末尾删除
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- ① 三种写法的执行计划（先看计划再跑）
EXPLAIN SELECT s.s_suppkey FROM supplier s
 WHERE EXISTS (SELECT p_partkey FROM part EXCEPT SELECT ps_partkey FROM partsupp WHERE ps_suppkey = s.s_suppkey);
EXPLAIN SELECT s_suppkey FROM supplier
 WHERE NOT EXISTS (SELECT ps_partkey FROM partsupp WHERE ps_suppkey = s_suppkey EXCEPT (SELECT p_partkey FROM part));
EXPLAIN SELECT ps_suppkey FROM partsupp GROUP BY ps_suppkey
HAVING COUNT(DISTINCT ps_partkey) < (SELECT COUNT(*) FROM part);

-- ② 正确写法（主答案）：行数 + 校验和 + 前 20 个（预期全部 2000 家）
SELECT 'correct_exists_except' AS w, COUNT(*) AS n, SUM(CRC32(s.s_suppkey)) AS crc FROM supplier s
 WHERE EXISTS (SELECT p_partkey FROM part EXCEPT SELECT ps_partkey FROM partsupp WHERE ps_suppkey = s.s_suppkey);
SELECT s.s_suppkey, s.s_name FROM supplier s
 WHERE EXISTS (SELECT p_partkey FROM part EXCEPT SELECT ps_partkey FROM partsupp WHERE ps_suppkey = s.s_suppkey)
 ORDER BY s.s_suppkey LIMIT 20;

-- ③ 计数对照版：供应的不同零件数 < 零件总数
SELECT 'count_having' AS w, COUNT(*) AS n, SUM(CRC32(ps_suppkey)) AS crc FROM (
  SELECT ps_suppkey FROM partsupp GROUP BY ps_suppkey
  HAVING COUNT(DISTINCT ps_partkey) < (SELECT COUNT(*) FROM part)) t;
SELECT MIN(cnt) AS min_parts_per_supplier, MAX(cnt) AS max_parts_per_supplier, (SELECT COUNT(*) FROM part) AS all_parts
  FROM (SELECT ps_suppkey, COUNT(DISTINCT ps_partkey) AS cnt FROM partsupp GROUP BY ps_suppkey) t;

-- ④ 指导书写法：先在前 20 个供应商上估时，再跑全量（会话超时已设 600 s）
SELECT 'guide_first_20' AS w, COUNT(*) AS n FROM supplier
 WHERE s_suppkey <= 20
   AND NOT EXISTS (SELECT ps_partkey FROM partsupp WHERE ps_suppkey = s_suppkey EXCEPT (SELECT p_partkey FROM part));
SELECT 'guide_not_exists_except' AS w, COUNT(*) AS n, SUM(CRC32(s_suppkey)) AS crc FROM supplier
 WHERE NOT EXISTS (SELECT ps_partkey FROM partsupp WHERE ps_suppkey = s_suppkey EXCEPT (SELECT p_partkey FROM part));

-- ⑤ 指导书写法为什么"碰巧"也返回 2000：它的内层集合（s 供应的 − 全部零件）对每个供应商都是空集
SELECT COUNT(*) AS partsupp_rows_whose_part_not_in_part FROM partsupp ps
 WHERE NOT EXISTS (SELECT 1 FROM part p WHERE p.p_partkey = ps.ps_partkey + 0);

-- ⑥ 让两种写法分道扬镳的小实验：把"全部零件"换成只含 1 号供应商所供 80 个零件的小表 e03_part_mini。
--    在这个零件全集里，1 号供应商"能供应所有零件"→ 正确写法应排除它（返回其余供应商），
--    指导书写法却只返回"所供零件都落在小表里"的供应商（即 1 号）——结论恰好相反
DROP TABLE IF EXISTS e03_part_mini;
CREATE TABLE e03_part_mini (p_partkey INT PRIMARY KEY);
INSERT INTO e03_part_mini SELECT ps_partkey FROM partsupp WHERE ps_suppkey = 1;
SELECT COUNT(*) AS mini_parts FROM e03_part_mini;
SELECT 'correct_on_mini' AS w, COUNT(*) AS n, SUM(s.s_suppkey = 1) AS includes_supp1 FROM supplier s
 WHERE EXISTS (SELECT p_partkey FROM e03_part_mini EXCEPT SELECT ps_partkey FROM partsupp WHERE ps_suppkey = s.s_suppkey);
SELECT 'guide_on_mini' AS w, COUNT(*) AS n, GROUP_CONCAT(s_suppkey) AS suppkeys FROM supplier
 WHERE NOT EXISTS (SELECT ps_partkey FROM partsupp WHERE ps_suppkey = s_suppkey EXCEPT (SELECT p_partkey FROM e03_part_mini));
DROP TABLE e03_part_mini;
SELECT COUNT(*) AS e03_part_mini_left FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name = 'e03_part_mini';
