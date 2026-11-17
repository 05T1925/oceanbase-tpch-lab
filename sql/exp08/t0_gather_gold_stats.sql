SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · T0-4 显式收集 8 张金表的统计信息（本章第一项改变全局状态的操作，故单独成文件留证）。
-- 为什么：金表此前从未收集统计信息（t0_stats_before.log），而 test 租户的自动收集窗口今晚 22:00 开启
--         （TUESDAY_WINDOW，GATHER_DATABASE_STATS_JOB_PROC 会给无统计信息的表收集）。若不先收集，
--         跨过 22:00 的实验在金表上的计划会中途改变。显式收集后全章处于同一状态。
-- 不改数据、不改结构：DBMS_STATS 只写统计信息字典；check_gold.sh 的 ddl.indexes 查的是 information_schema.STATISTICS
--         （索引元数据），不受影响（E24 ②）。自 P7 起金表有统计信息；第 3、4、7 章的计划是在无统计信息时取得的。
-- 参数：只给库名、表名，其余用默认值（method_opt 默认 FOR ALL COLUMNS SIZE AUTO，NDV 为近似值）。
SET ob_query_timeout = 600000000;

CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'region');
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'nation');
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'supplier');
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'customer');
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'part');
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'partsupp');
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'orders');
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'lineitem');

-- ① 收集后的表级统计（num_rows 应与真实行数一致：5 / 25 / 2000 / 30000 / 40000 / 160000 / 300000 / 1199969）
SELECT table_name, object_type, num_rows, avg_row_len, sample_size, last_analyzed, stattype_locked, stale_stats
  FROM oceanbase.DBA_TAB_STATISTICS
 WHERE owner = DATABASE()
   AND table_name IN ('region', 'nation', 'supplier', 'part', 'partsupp', 'customer', 'orders', 'lineitem')
 ORDER BY num_rows;

-- ② 列级统计概况
SELECT table_name, COUNT(*) AS cols, SUM(num_distinct IS NOT NULL) AS cols_with_ndv,
       SUM(histogram IS NOT NULL AND histogram <> 'NONE') AS cols_with_histogram, MAX(last_analyzed) AS last_analyzed
  FROM oceanbase.DBA_TAB_COL_STATISTICS
 WHERE owner = DATABASE()
   AND table_name IN ('region', 'nation', 'supplier', 'part', 'partsupp', 'customer', 'orders', 'lineitem')
 GROUP BY table_name ORDER BY table_name;

-- ③ 本章要用到的列：NDV（近似）与直方图，和真实不同值个数对照（真实值由同一文件下方的 COUNT(DISTINCT) 给出）
SELECT table_name, column_name, num_distinct, num_nulls, low_value, high_value, histogram, num_buckets
  FROM oceanbase.DBA_TAB_COL_STATISTICS
 WHERE owner = DATABASE()
   AND ((table_name = 'lineitem' AND column_name IN ('l_orderkey', 'l_partkey', 'l_suppkey', 'l_quantity', 'l_extendedprice', 'l_discount', 'l_tax', 'l_shipinstruct'))
     OR (table_name = 'orders' AND column_name IN ('o_orderkey', 'o_custkey', 'o_orderstatus', 'o_orderpriority', 'o_orderdate', 'o_comment'))
     OR (table_name = 'customer' AND column_name IN ('c_custkey', 'c_nationkey', 'c_acctbal'))
     OR (table_name = 'part' AND column_name IN ('p_partkey', 'p_name', 'p_retailprice'))
     OR (table_name = 'partsupp' AND column_name IN ('ps_partkey', 'ps_suppkey'))
     OR (table_name = 'supplier' AND column_name IN ('s_suppkey', 's_nationkey', 's_acctbal')))
 ORDER BY table_name, column_name;
SELECT 'lineitem' AS t, COUNT(DISTINCT l_orderkey) AS orderkey, COUNT(DISTINCT l_partkey) AS partkey, COUNT(DISTINCT l_suppkey) AS suppkey,
       COUNT(DISTINCT l_quantity) AS quantity, COUNT(DISTINCT l_extendedprice) AS extendedprice,
       COUNT(DISTINCT l_discount) AS discount, COUNT(DISTINCT l_tax) AS tax, COUNT(DISTINCT l_shipinstruct) AS shipinstruct
  FROM lineitem;
SELECT 'orders' AS t, COUNT(DISTINCT o_custkey) AS custkey, COUNT(DISTINCT o_orderstatus) AS orderstatus,
       COUNT(DISTINCT o_orderpriority) AS orderpriority, COUNT(DISTINCT o_orderdate) AS orderdate, COUNT(DISTINCT o_comment) AS comment_
  FROM orders;
SELECT 'part' AS t, COUNT(DISTINCT p_name) AS p_name, COUNT(DISTINCT p_retailprice) AS retailprice FROM part;

-- ④ information_schema.TABLES.TABLE_ROWS 随之更新
SELECT table_name, table_rows, avg_row_length
  FROM information_schema.TABLES
 WHERE table_schema = DATABASE() AND table_name IN ('region', 'nation', 'supplier', 'part', 'partsupp', 'customer', 'orders', 'lineitem')
 ORDER BY table_rows;

-- ⑤ 收集任务记录（MANUAL GATHER，每张表一个任务）
SELECT owner, table_name, status, start_time, end_time, TIMESTAMPDIFF(MICROSECOND, start_time, end_time) / 1000000 AS secs
  FROM oceanbase.DBA_OB_TABLE_OPT_STAT_GATHER_HISTORY
 WHERE owner = DATABASE()
   AND table_name IN ('region', 'nation', 'supplier', 'part', 'partsupp', 'customer', 'orders', 'lineitem')
 ORDER BY start_time;
SELECT NOW() AS t0_gather_gold_end;
