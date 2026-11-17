SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T3.3 追查（run_sql.sh -f）：t3d 中建了函数索引后，COUNT(*) … WHERE YEAR(o_orderdate) = 2019 仍选全表扫描；
-- 而用 Hint 强制函数索引时实测快 12 倍（计时组 t734：2.10 ms vs 25.84 ms）。看代价估计：
--   ① 自选计划与 Hint 计划的 EST.TIME；② 索引统计信息是否为空（DBA_IND_STATISTICS）；
--   ③ 单独收集索引统计信息后，代价与自选计划是否改变。
SET ob_query_timeout = 600000000;
ALTER SYSTEM FLUSH PLAN CACHE;

-- ①
EXPLAIN SELECT COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
EXPLAIN SELECT /*+ INDEX(e07_orders idx_e07_year_fn) */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
-- ②
SELECT index_name, object_type, num_rows, leaf_blocks, distinct_keys, last_analyzed
  FROM oceanbase.DBA_IND_STATISTICS WHERE table_owner = DATABASE() AND table_name = 'e07_orders' ORDER BY index_name;
SELECT table_name, column_name, num_distinct, num_nulls, last_analyzed FROM oceanbase.DBA_TAB_COL_STATISTICS
 WHERE owner = DATABASE() AND table_name = 'e07_orders' ORDER BY column_name;
-- ③ 收集索引统计信息（OB 的 DBMS_STATS.GATHER_INDEX_STATS）后再看
CALL DBMS_STATS.GATHER_INDEX_STATS('tpch_2024212936', 'idx_e07_year_fn', tabname => 'e07_orders');
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e07_orders', cascade => TRUE);
SELECT index_name, object_type, num_rows, leaf_blocks, distinct_keys, last_analyzed
  FROM oceanbase.DBA_IND_STATISTICS WHERE table_owner = DATABASE() AND table_name = 'e07_orders' ORDER BY index_name;
EXPLAIN SELECT COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
EXPLAIN SELECT /*+ INDEX(e07_orders idx_e07_year_fn) */ COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019;
-- 对照：同样选择度的普通单列索引（COUNT(*) 只读索引）——o_totalprice 的 15% 区间
SELECT COUNT(*) AS n_price_lt_x FROM e07_orders WHERE o_totalprice < 60000;
EXPLAIN SELECT COUNT(*) FROM e07_orders WHERE o_totalprice < 60000;
