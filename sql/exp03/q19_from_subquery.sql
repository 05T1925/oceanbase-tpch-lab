-- 第 3 章 · 查询 19：FROM 子句中的子查询 —— 由 2 个以上供应商供应、大小在 20 以上的零件 —— 指导书 03 §2.3.6
--   口径："2 个以上""20 以上"按汉语规范含本数（《民法典》第 1259 条："以上、以下、以内、届满，包括本数"）
--         → 供应商数 >= 2、p_size >= 20；同时给出指导书 "> 2、> 20" 口径的结果作对照
--   派生表必须有别名（指导书缺别名会报错，见 q19_err.sql）
-- 运行：bash scripts/run_sql.sh sql/exp03/q19_from_subquery.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 主答案（>= 2、>= 20）：行数 + 校验和 + 前 20 个
SELECT 'q19_ge' AS w, COUNT(*) AS n, SUM(CRC32(ps_partkey)) AS crc FROM (
  SELECT t.ps_partkey FROM (
    SELECT ps.ps_partkey, p.p_size, COUNT(ps.ps_suppkey) AS supp_cnt
      FROM part p JOIN partsupp ps ON p.p_partkey = ps.ps_partkey
     GROUP BY ps.ps_partkey, p.p_size
    HAVING COUNT(ps.ps_suppkey) >= 2) AS t
   WHERE t.p_size >= 20) r;
SELECT t.ps_partkey, t.p_size, t.supp_cnt FROM (
  SELECT ps.ps_partkey, p.p_size, COUNT(ps.ps_suppkey) AS supp_cnt
    FROM part p JOIN partsupp ps ON p.p_partkey = ps.ps_partkey
   GROUP BY ps.ps_partkey, p.p_size
  HAVING COUNT(ps.ps_suppkey) >= 2) AS t
 WHERE t.p_size >= 20
 ORDER BY t.ps_partkey LIMIT 20;

-- ② 指导书口径（> 2、> 20），只加上派生表别名
SELECT 'q19_gt_guide' AS w, COUNT(*) AS n, SUM(CRC32(ps_partkey)) AS crc FROM (
  SELECT ps_partkey FROM (
    SELECT ps_partkey, p_size FROM part, partsupp
     WHERE p_partkey = ps_partkey
     GROUP BY ps_partkey, p_size HAVING COUNT(ps_suppkey) > 2) AS tmp
   WHERE p_size > 20) r;

-- ③ 供应商数条件恒成立：每个零件恰好 4 家供应商（40000 件全部满足 >= 2 与 > 2），结果只由大小条件决定
SELECT MIN(cnt) AS min_supp_per_part, MAX(cnt) AS max_supp_per_part, COUNT(*) AS parts,
       SUM(cnt >= 2) AS parts_cnt_ge_2, SUM(cnt > 2) AS parts_cnt_gt_2
  FROM (SELECT ps_partkey, COUNT(ps_suppkey) AS cnt FROM partsupp GROUP BY ps_partkey) x;
SELECT SUM(p_size >= 20) AS parts_size_ge_20, SUM(p_size > 20) AS parts_size_gt_20, SUM(p_size = 20) AS parts_size_eq_20
  FROM part;

-- ④ 执行计划
EXPLAIN
SELECT t.ps_partkey FROM (
  SELECT ps.ps_partkey, p.p_size FROM part p JOIN partsupp ps ON p.p_partkey = ps.ps_partkey
   GROUP BY ps.ps_partkey, p.p_size HAVING COUNT(ps.ps_suppkey) >= 2) AS t
 WHERE t.p_size >= 20;
