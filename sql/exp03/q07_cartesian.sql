-- 第 3 章 · 查询 7：两张小表无连接条件的笛卡尔积 —— 指导书 03 §2.3.4
-- 运行：bash scripts/run_sql.sh sql/exp03/q07_cartesian.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 指导书原句：region × nation（5 × 25 = 125 行，全部输出）
SELECT * FROM region, nation;

-- ② 行数 = 两表行数之积
SELECT (SELECT COUNT(*) FROM region) AS region_rows, (SELECT COUNT(*) FROM nation) AS nation_rows,
       (SELECT COUNT(*) FROM supplier) AS supplier_rows;
SELECT COUNT(*) AS region_x_nation FROM region, nation;
SELECT COUNT(*) AS nation_x_supplier FROM nation, supplier;
SELECT COUNT(*) AS region_x_nation_x_supplier FROM region, nation, supplier;

-- ③ 笛卡尔积里只有 1/25 的组合"有意义"：加上连接条件后 nation × supplier 只剩 2000 行
SELECT COUNT(*) AS nation_join_supplier FROM nation, supplier WHERE n_nationkey = s_nationkey;

-- ④ 执行计划：无连接条件 → NESTED-LOOP JOIN CARTESIAN（右表物化后逐行配对）
EXPLAIN SELECT * FROM region, nation;
EXPLAIN SELECT COUNT(*) FROM nation, supplier;
