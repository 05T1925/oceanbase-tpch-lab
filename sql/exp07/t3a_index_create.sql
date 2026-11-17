SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T3.1 / T3.4 / T3.5 · 普通表上建索引（指导书 06-2 §2.5）。对象 e07_orders（t2h 建的非分区副本，主键 o_orderkey、无外键）。
-- 指导书的表名 orderscopy2 → e07_orders，索引名 orderscopy2_index_* → idx_e07_*（多列索引先用指导书的 more_column 命名，再按 §2.5.2 改名）。
SET ob_query_timeout = 600000000;

-- ① 先看选择度：指导书两条"经常执行的查询"各命中多少行（基线 P6 预期值：293814 行 97.9% / 3071 行 1.0%），再补一条高选择度条件
SELECT COUNT(*) AS total,
       SUM(o_totalprice > 10000) AS gt_10000, ROUND(100 * SUM(o_totalprice > 10000) / COUNT(*), 2) AS pct_gt_10000,
       SUM(o_orderstatus = 'O' AND o_totalprice < 10000) AS o_lt_10000, ROUND(100 * SUM(o_orderstatus = 'O' AND o_totalprice < 10000) / COUNT(*), 2) AS pct_o_lt_10000,
       SUM(o_totalprice > 400000) AS gt_400000, ROUND(100 * SUM(o_totalprice > 400000) / COUNT(*), 3) AS pct_gt_400000
  FROM e07_orders;
SELECT MIN(o_totalprice), MAX(o_totalprice), COUNT(DISTINCT o_totalprice) AS ndv_price FROM e07_orders;
SELECT o_orderstatus, COUNT(*) AS n, SUM(o_totalprice < 10000) AS lt_10000 FROM e07_orders GROUP BY o_orderstatus ORDER BY o_orderstatus;

-- ② 收集统计信息（_通用约定 C.5：看计划、行数估计前先收集并留证）；收集前后对照
SELECT table_name, num_rows, last_analyzed FROM oceanbase.DBA_TAB_STATISTICS WHERE owner = DATABASE() AND table_name = 'e07_orders';
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e07_orders');
SELECT table_name, num_rows, avg_row_len, last_analyzed FROM oceanbase.DBA_TAB_STATISTICS WHERE owner = DATABASE() AND table_name = 'e07_orders';
SELECT table_rows FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name = 'e07_orders';

-- ③ 指导书 §2.5.1 步骤 2：单列索引（记录耗时）
CREATE INDEX idx_e07_totalprice ON e07_orders(o_totalprice);
-- ④ 指导书 §2.5.1 步骤 3：多字段索引（记录耗时）
CREATE INDEX idx_e07_more_column ON e07_orders(o_orderstatus, o_totalprice);
-- 建索引后再收集一次（含索引统计）
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e07_orders');

-- ⑤ 指导书 §2.5.2 步骤 1：查询索引
SHOW INDEX FROM e07_orders;
SELECT table_name, index_name, seq_in_index, column_name, non_unique, index_type, is_visible
  FROM information_schema.STATISTICS WHERE table_schema = DATABASE() AND table_name LIKE 'e07%' ORDER BY table_name, index_name, seq_in_index;
SHOW INDEX FROM e07_orders WHERE key_name = 'idx_e07_totalprice';
-- ⑥ 指导书 §2.5.2 步骤 2：重命名索引（RENAME INDEX 是在线操作）
ALTER TABLE e07_orders RENAME INDEX idx_e07_more_column TO idx_e07_status_price;
SHOW INDEX FROM e07_orders;
-- 索引也是独立的 tablet（T1.3 / T4.6 的映射在 t4d 汇总）
SELECT table_name, index_name, table_type, tablet_id, ls_id FROM oceanbase.DBA_OB_TABLE_LOCATIONS
 WHERE database_name = DATABASE() AND table_name = 'e07_orders' ORDER BY tablet_id;
