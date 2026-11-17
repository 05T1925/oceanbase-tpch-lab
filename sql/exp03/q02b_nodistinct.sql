-- 第 3 章 · 查询 2（b）：不去重版（与 q02a 参数完全相同）—— 指导书 03 §2.3.1
-- 运行：bash scripts/run_sql.sh sql/exp03/q02b_nodistinct.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- ① 结果行数
SELECT COUNT(*) AS nodistinct_rows FROM (
  SELECT l_orderkey, l_suppkey, l_extendedprice
    FROM lineitem
   WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000
) t;

-- ② 展示前 20 行
SELECT l_orderkey, l_suppkey, l_extendedprice
  FROM lineitem
 WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000
 ORDER BY l_extendedprice DESC
 LIMIT 20;

-- ③ 执行计划（与 q02a ④ 对比）
EXPLAIN
SELECT l_orderkey, l_suppkey, l_extendedprice
  FROM lineitem
 WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000
 ORDER BY l_extendedprice DESC;
