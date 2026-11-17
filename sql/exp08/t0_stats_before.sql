SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · T0-1 金表统计信息现状（只读）。
-- 目的：在本章第一次收集统计信息之前，记录 8 张金表在 DBA_TAB_STATISTICS / DBA_TAB_COL_STATISTICS /
--       information_schema.TABLES 中的状态，以及自动收集窗口（今晚 22:00 的 TUESDAY_WINDOW）与历史收集任务。
-- 结论写在 notes/exp08.md 4.1；之后的 t0_gather_gold_stats.sql 显式收集金表统计信息。
SET ob_query_timeout = 600000000;

-- ① 表级统计：num_rows / last_analyzed 全为 NULL 即"从未收集"
SELECT table_name, object_type, num_rows, avg_row_len, sample_size, last_analyzed, stattype_locked, stale_stats
  FROM oceanbase.DBA_TAB_STATISTICS
 WHERE owner = DATABASE()
   AND table_name IN ('region', 'nation', 'supplier', 'part', 'partsupp', 'customer', 'orders', 'lineitem')
 ORDER BY table_name;

-- ② 列级统计：每张金表有多少列有统计（NDV / 直方图）
SELECT table_name, COUNT(*) AS col_stat_rows, SUM(num_distinct IS NOT NULL) AS cols_with_ndv, MAX(last_analyzed) AS last_analyzed
  FROM oceanbase.DBA_TAB_COL_STATISTICS
 WHERE owner = DATABASE()
   AND table_name IN ('region', 'nation', 'supplier', 'part', 'partsupp', 'customer', 'orders', 'lineitem')
 GROUP BY table_name
 ORDER BY table_name;

-- ③ information_schema.TABLES 的 TABLE_ROWS（P1 记录为 0）
SELECT table_name, table_rows, avg_row_length, data_length
  FROM information_schema.TABLES
 WHERE table_schema = DATABASE() AND table_name IN ('region', 'nation', 'supplier', 'part', 'partsupp', 'customer', 'orders', 'lineitem')
 ORDER BY table_name;

-- ④ 自动收集：维护窗口与调度作业（DBMS_STATS.GATHER_DATABASE_STATS_JOB_PROC）
SELECT window_name, next_run_date, last_start_date, enabled, active, duration, repeat_interval
  FROM oceanbase.DBA_SCHEDULER_WINDOWS ORDER BY next_run_date;
SELECT job_name, job_action, enabled, next_run_date, last_start_date, run_count
  FROM oceanbase.DBA_SCHEDULER_JOBS ORDER BY next_run_date;

-- ⑤ 历史收集任务（本租户；P6 在 e07_ 副本上的手动收集、审查窗口预探也会在这里）
SELECT task_id, type, status, table_count, failed_count, start_time, end_time
  FROM oceanbase.DBA_OB_TASK_OPT_STAT_GATHER_HISTORY ORDER BY start_time;
SELECT owner, table_name, status, start_time, end_time
  FROM oceanbase.DBA_OB_TABLE_OPT_STAT_GATHER_HISTORY
 WHERE owner = DATABASE() ORDER BY start_time;

-- ⑥ 无统计信息时金表上 2.1 两条查询的计划（留作对照：第 3、4、7 章的计划都是在这种状态下取得的）
EXPLAIN SELECT DISTINCT p.p_partkey
  FROM part p, partsupp ps
 WHERE p.p_retailprice < 920 AND ps.ps_suppkey = 5 AND p.p_partkey = ps.ps_partkey;
EXPLAIN SELECT c.c_name, c.c_phone
  FROM customer c, nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'ALGERIA' AND c.c_nationkey = n.n_nationkey;
SELECT NOW() AS t0_stats_before_end;
