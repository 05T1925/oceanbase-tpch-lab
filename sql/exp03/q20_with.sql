-- 第 3 章 · 查询 20：用 WITH 临时视图实现查询 19 —— 指导书 03 §2.3.7
--   口径与 q19 主答案相同（供应商数 >= 2、p_size >= 20）；结果须与 q19 的行数 + 校验和一致
-- 运行：bash scripts/run_sql.sh sql/exp03/q20_with.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 主答案：行数 + 校验和 + 前 20 个
WITH part_supp_cnt AS (
  SELECT ps.ps_partkey, p.p_size, COUNT(ps.ps_suppkey) AS supp_cnt
    FROM part p JOIN partsupp ps ON p.p_partkey = ps.ps_partkey
   GROUP BY ps.ps_partkey, p.p_size
  HAVING COUNT(ps.ps_suppkey) >= 2)
SELECT 'q20_with_ge' AS w, COUNT(*) AS n, SUM(CRC32(ps_partkey)) AS crc FROM part_supp_cnt WHERE p_size >= 20;

WITH part_supp_cnt AS (
  SELECT ps.ps_partkey, p.p_size, COUNT(ps.ps_suppkey) AS supp_cnt
    FROM part p JOIN partsupp ps ON p.p_partkey = ps.ps_partkey
   GROUP BY ps.ps_partkey, p.p_size
  HAVING COUNT(ps.ps_suppkey) >= 2)
SELECT ps_partkey, p_size, supp_cnt FROM part_supp_cnt WHERE p_size >= 20 ORDER BY ps_partkey LIMIT 20;

-- ② 指导书 WITH 写法（> 2、> 20），应与 q19 ② 一致
WITH temp AS (
  SELECT ps_partkey, p_size FROM part, partsupp
   WHERE p_partkey = ps_partkey
   GROUP BY ps_partkey, p_size HAVING COUNT(ps_suppkey) > 2)
SELECT 'q20_with_gt_guide' AS w, COUNT(*) AS n, SUM(CRC32(ps_partkey)) AS crc FROM temp WHERE p_size > 20;

-- ③ 同一会话内再跑一次 q19 的派生表写法，便于在同一份日志里并排对照
SELECT 'q19_derived_ge' AS w, COUNT(*) AS n, SUM(CRC32(ps_partkey)) AS crc FROM (
  SELECT t.ps_partkey FROM (
    SELECT ps.ps_partkey, p.p_size, COUNT(ps.ps_suppkey) AS supp_cnt
      FROM part p JOIN partsupp ps ON p.p_partkey = ps.ps_partkey
     GROUP BY ps.ps_partkey, p.p_size
    HAVING COUNT(ps.ps_suppkey) >= 2) AS t
   WHERE t.p_size >= 20) r;

-- ④ 执行计划：WITH（非递归 CTE）被内联展开，计划与派生表写法相同
EXPLAIN
WITH part_supp_cnt AS (
  SELECT ps.ps_partkey, p.p_size FROM part p JOIN partsupp ps ON p.p_partkey = ps.ps_partkey
   GROUP BY ps.ps_partkey, p.p_size HAVING COUNT(ps.ps_suppkey) >= 2)
SELECT ps_partkey FROM part_supp_cnt WHERE p_size >= 20;
