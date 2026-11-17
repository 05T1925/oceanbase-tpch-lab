-- 第 3 章 · 查询 9：供应 Brand#13 零件的供应商信息（供应数量、成本、供应商姓名、电话）—— 指导书 03 §2.3.4
-- 运行：bash scripts/run_sql.sh sql/exp03/q09_brand13.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 规模：Brand#13 零件 1606 件 × 每件 4 家供应商 = 6424 行（基线 §3 03-Q9）
SELECT COUNT(*) AS brand13_parts FROM part WHERE p_brand = 'Brand#13';
SELECT COUNT(*) AS rows_total, COUNT(DISTINCT ps.ps_partkey) AS parts, COUNT(DISTINCT s.s_suppkey) AS suppliers
  FROM partsupp ps
  JOIN supplier s ON ps.ps_suppkey = s.s_suppkey
  JOIN part     p ON ps.ps_partkey = p.p_partkey
 WHERE p.p_brand = 'Brand#13';

-- ② 主答案前 20 行（题目要求的四列，另加零件 key 便于阅读）
SELECT p.p_partkey, ps.ps_availqty, ps.ps_supplycost, s.s_name, s.s_phone
  FROM partsupp ps
  JOIN supplier s ON ps.ps_suppkey = s.s_suppkey
  JOIN part     p ON ps.ps_partkey = p.p_partkey
 WHERE p.p_brand = 'Brand#13'
 ORDER BY p.p_partkey, s.s_suppkey
 LIMIT 20;

-- ③ 两列"无区分度"：供应数量 ps_availqty 全为 1（A5）；若要列零件名称，p_name 全表只有 1 个取值（A1）
SELECT MIN(ps.ps_availqty) AS min_availqty, MAX(ps.ps_availqty) AS max_availqty,
       COUNT(DISTINCT p.p_name) AS distinct_p_name, MIN(p.p_name) AS the_only_p_name
  FROM partsupp ps JOIN part p ON ps.ps_partkey = p.p_partkey
 WHERE p.p_brand = 'Brand#13';

-- ④ 执行计划
EXPLAIN
SELECT ps.ps_availqty, ps.ps_supplycost, s.s_name, s.s_phone
  FROM partsupp ps
  JOIN supplier s ON ps.ps_suppkey = s.s_suppkey
  JOIN part     p ON ps.ps_partkey = p.p_partkey
 WHERE p.p_brand = 'Brand#13';
