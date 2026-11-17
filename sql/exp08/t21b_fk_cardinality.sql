SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 2.1 加做：同一条查询②，金表上估 219 行（t21_plan_reading.log），统计信息相同的副本上估 5457 行（t0_stats_compare.log ⑤），
-- 真实 5496 行。两边唯一的结构差别是金表有外键 fk_customer_nation，副本没有（LIKE 不复制外键，E14）。
-- 这里在副本上加 / 删同样的外键，看估行是否随之变化；外键不是原因后，再比较两边的列统计（⑤⑥）。
SET ob_query_timeout = 600000000;

SELECT table_name, num_rows, last_analyzed FROM oceanbase.DBA_TAB_STATISTICS
 WHERE owner = DATABASE() AND table_name IN ('e08_customer', 'e08_nation', 'customer', 'nation') ORDER BY table_name;
-- ① 无外键（副本现状）
EXPLAIN SELECT c.c_name, c.c_phone FROM e08_customer c, e08_nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'ALGERIA' AND c.c_nationkey = n.n_nationkey;
-- ② 加上与金表相同的外键后
ALTER TABLE e08_customer ADD CONSTRAINT fk_e08_customer_nation FOREIGN KEY (c_nationkey) REFERENCES e08_nation (n_nationkey);
EXPLAIN SELECT c.c_name, c.c_phone FROM e08_customer c, e08_nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'ALGERIA' AND c.c_nationkey = n.n_nationkey;
-- 国家条件换成真实数据中有 0 个客户的国家：真实结果为 0，看外键下的估行
EXPLAIN SELECT c.c_name, c.c_phone FROM e08_customer c, e08_nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'JAPAN' AND c.c_nationkey = n.n_nationkey;
SELECT COUNT(*) AS japan_customers FROM e08_customer c, e08_nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'JAPAN' AND c.c_nationkey = n.n_nationkey;
-- ③ 删掉外键，恢复副本原状
ALTER TABLE e08_customer DROP FOREIGN KEY fk_e08_customer_nation;
EXPLAIN SELECT c.c_name, c.c_phone FROM e08_customer c, e08_nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'ALGERIA' AND c.c_nationkey = n.n_nationkey;
SELECT COUNT(*) AS fk_left FROM information_schema.REFERENTIAL_CONSTRAINTS
 WHERE constraint_schema = DATABASE() AND table_name = 'e08_customer';
-- ④ 金表（有外键）上换成 JAPAN 的估行，对照
EXPLAIN SELECT c.c_name, c.c_phone FROM customer c, nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'JAPAN' AND c.c_nationkey = n.n_nationkey;
-- ⑤ 外键不是原因。对比两边的列统计：金表 nation.n_nationkey 有 FREQUENCY 直方图，副本 e08_nation.n_nationkey 没有
SELECT table_name, column_name, num_distinct, histogram, num_buckets, last_analyzed FROM oceanbase.DBA_TAB_COL_STATISTICS
 WHERE owner = DATABASE() AND table_name IN ('customer', 'e08_customer', 'nation', 'e08_nation')
   AND column_name IN ('c_nationkey', 'n_nationkey', 'n_name') ORDER BY column_name, table_name;
-- 默认 method_opt 为 FOR ALL COLUMNS SIZE AUTO：是否建直方图取决于该列是否在谓词中被用过（列使用记录 __all_column_usage）
SELECT t.table_name, c.column_name, u.equality_preds, u.equijoin_preds, u.range_preds, u.gmt_create
  FROM oceanbase.__all_column_usage u
  JOIN oceanbase.__all_table t ON t.table_id = u.table_id
  JOIN oceanbase.__all_column c ON c.table_id = u.table_id AND c.column_id = u.column_id
 WHERE t.table_name IN ('customer', 'e08_customer', 'nation', 'e08_nation') AND t.database_id = (SELECT database_id FROM oceanbase.__all_database WHERE database_name = DATABASE())
 ORDER BY t.table_name, c.column_name;
-- ⑥ 给副本的 n_nationkey 也建直方图（SIZE 254），看估行是否变成金表的 219
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e08_nation', method_opt => 'FOR ALL COLUMNS SIZE 254');
SELECT table_name, column_name, num_distinct, histogram, num_buckets, last_analyzed FROM oceanbase.DBA_TAB_COL_STATISTICS
 WHERE owner = DATABASE() AND table_name = 'e08_nation' AND column_name IN ('n_nationkey', 'n_name') ORDER BY column_name;
EXPLAIN SELECT c.c_name, c.c_phone FROM e08_customer c, e08_nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'ALGERIA' AND c.c_nationkey = n.n_nationkey;
EXPLAIN SELECT c.c_name, c.c_phone FROM e08_customer c, e08_nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'JAPAN' AND c.c_nationkey = n.n_nationkey;
SELECT NOW() AS t21b_end;
