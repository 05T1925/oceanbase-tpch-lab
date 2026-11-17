-- 第 3 章 · 查询 12：有多少零件厂商提供了 Brand#13；给出这些零件的类型、零售价和供应商数量 —— 指导书 03 §2.3.5
--   题意含糊，拆成两部分：
--   ① "有多少零件厂商提供了 Brand#13 的零件" → COUNT(DISTINCT p_mfgr)
--   ② "这些零件的类型、零售价和供应商数量，按零售价降序" → 按 (p_type, p_retailprice) 分组，供应商数量 = COUNT(DISTINCT ps_suppkey)
-- 运行：bash scripts/run_sql.sh sql/exp03/q12_brand13_mfgr.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 厂商数（预期 1：Manufacturer#1）
SELECT COUNT(DISTINCT p.p_mfgr) AS mfgr_count, MIN(p.p_mfgr) AS mfgr, COUNT(DISTINCT p.p_partkey) AS brand13_parts
  FROM part p
  JOIN partsupp ps ON ps.ps_partkey = p.p_partkey
  JOIN supplier s  ON ps.ps_suppkey = s.s_suppkey
 WHERE p.p_brand = 'Brand#13';
--    原因：品牌编码 Brand#MN 中的 M 就是厂商号，P_BRAND → P_MFGR 是函数依赖（违例品牌数应为 0）
SELECT COUNT(*) AS brands_with_multiple_mfgr FROM (
  SELECT p_brand FROM part GROUP BY p_brand HAVING COUNT(DISTINCT p_mfgr) > 1) x;
SELECT p_brand, MIN(p_mfgr) AS mfgr FROM part WHERE p_brand LIKE 'Brand#1%' GROUP BY p_brand ORDER BY p_brand;

-- ② 分组数（预期 1349）与前 20 组
SELECT COUNT(*) AS groups_type_price FROM (
  SELECT p.p_type, p.p_retailprice
    FROM part p JOIN partsupp ps ON ps.ps_partkey = p.p_partkey JOIN supplier s ON ps.ps_suppkey = s.s_suppkey
   WHERE p.p_brand = 'Brand#13'
   GROUP BY p.p_type, p.p_retailprice) g;
SELECT p.p_type, p.p_retailprice, COUNT(DISTINCT p.p_partkey) AS parts, COUNT(DISTINCT ps.ps_suppkey) AS supplier_cnt,
       COUNT(*) AS supply_rows
  FROM part p
  JOIN partsupp ps ON ps.ps_partkey = p.p_partkey
  JOIN supplier s  ON ps.ps_suppkey = s.s_suppkey
 WHERE p.p_brand = 'Brand#13'
 GROUP BY p.p_type, p.p_retailprice
 ORDER BY p.p_retailprice DESC
 LIMIT 20;

-- ③ 指导书写法 COUNT(s_suppkey) 数的是"供应行数"，不是"供应商数"：两者在价格相同的多个零件共用供应商时不同
SELECT SUM(supply_rows) AS total_supply_rows, SUM(supply_rows <> supplier_cnt) AS groups_where_count_differs,
       SUM(parts > 1) AS groups_with_multiple_parts
  FROM (SELECT COUNT(DISTINCT p.p_partkey) AS parts, COUNT(DISTINCT ps.ps_suppkey) AS supplier_cnt, COUNT(s.s_suppkey) AS supply_rows
          FROM part p JOIN partsupp ps ON ps.ps_partkey = p.p_partkey JOIN supplier s ON ps.ps_suppkey = s.s_suppkey
         WHERE p.p_brand = 'Brand#13'
         GROUP BY p.p_mfgr, p.p_type, p.p_retailprice) g;

-- ④ p_type 只有 1 个取值（A2），"按类型分组"实际退化为"按零售价分组"
SELECT COUNT(DISTINCT p_type) AS distinct_type_brand13, MIN(p_type) AS the_only_type FROM part WHERE p_brand = 'Brand#13';
