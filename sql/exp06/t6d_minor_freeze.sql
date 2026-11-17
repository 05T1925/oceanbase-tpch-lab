SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T6-④ memtable → sstable：MINOR FREEZE 前后（test 租户，副本 e06_redo_test 3 万行）
--   bash scripts/run_sql.sh sql/exp06/t6d_minor_freeze.sql
--   ① e06_redo_test 的 tablet（DBA_OB_TABLE_LOCATIONS）→ ② freeze 前：memstore、该 tablet 的存储对象（GV$OB_SSTABLES）、LSN
--   → ③ ALTER SYSTEM MINOR FREEZE（test 租户自己执行，只冻结本租户）→ ④ 每 5 s 查一次，最多 8 次
--   → ⑤ GV$OB_TABLET_COMPACTION_HISTORY 中该 tablet 的转储记录 → ⑥ freeze 后 memstore 与 LSN（base_lsn 是否前移）
-- ============================================================================
SET ob_query_timeout = 600000000;
-- ①
SELECT table_name, tablet_id, ls_id, role FROM oceanbase.DBA_OB_TABLE_LOCATIONS
 WHERE database_name = DATABASE() AND table_name = 'e06_redo_test';
SELECT tablet_id INTO @tid FROM oceanbase.DBA_OB_TABLE_LOCATIONS WHERE database_name = DATABASE() AND table_name = 'e06_redo_test';
SELECT @tid AS e06_redo_test_tablet;
SELECT COUNT(*) AS rows_now FROM e06_redo_test;
-- ②
SELECT 'before' AS stage, NOW(6) AS t_bj, ROUND(active_span / 1048576, 1) AS active_mb, ROUND(memstore_used / 1048576, 1) AS used_mb,
       ROUND(freeze_trigger / 1048576, 1) AS trigger_mb, freeze_cnt FROM oceanbase.GV$OB_MEMSTORE;
SELECT 'before' AS stage, table_type, size, start_log_scn, end_log_scn, is_active, contain_uncommitted_row
  FROM oceanbase.GV$OB_SSTABLES WHERE tablet_id = @tid ORDER BY table_type, end_log_scn;
SELECT 'before' AS stage, begin_lsn, base_lsn, end_lsn FROM oceanbase.GV$OB_LOG_STAT WHERE ls_id = 1001;
SELECT COUNT(*) AS mini_merges_before FROM oceanbase.GV$OB_TABLET_COMPACTION_HISTORY WHERE tablet_id = @tid;
-- ③
ALTER SYSTEM MINOR FREEZE;
SELECT NOW(6) AS freeze_issued_bj;
-- ④
SELECT SLEEP(5) AS w;
SELECT 'poll 5s' AS stage, NOW(6) AS t_bj, table_type, size, is_active FROM oceanbase.GV$OB_SSTABLES WHERE tablet_id = @tid ORDER BY table_type;
SELECT SLEEP(5) AS w;
SELECT 'poll 10s' AS stage, NOW(6) AS t_bj, table_type, size, is_active FROM oceanbase.GV$OB_SSTABLES WHERE tablet_id = @tid ORDER BY table_type;
SELECT SLEEP(5) AS w;
SELECT 'poll 15s' AS stage, NOW(6) AS t_bj, table_type, size, is_active FROM oceanbase.GV$OB_SSTABLES WHERE tablet_id = @tid ORDER BY table_type;
SELECT SLEEP(5) AS w;
SELECT 'poll 20s' AS stage, NOW(6) AS t_bj, table_type, size, is_active FROM oceanbase.GV$OB_SSTABLES WHERE tablet_id = @tid ORDER BY table_type;
SELECT SLEEP(10) AS w;
SELECT 'poll 30s' AS stage, NOW(6) AS t_bj, table_type, size, is_active FROM oceanbase.GV$OB_SSTABLES WHERE tablet_id = @tid ORDER BY table_type;
SELECT SLEEP(15) AS w;
SELECT 'poll 45s' AS stage, NOW(6) AS t_bj, table_type, size, is_active FROM oceanbase.GV$OB_SSTABLES WHERE tablet_id = @tid ORDER BY table_type;
-- ⑤
SELECT type, compaction_scn, start_time, finish_time, occupy_size, macro_block_count, total_row_count, incremental_row_count,
       compression_ratio, LEFT(comments, 80) AS comments
  FROM oceanbase.GV$OB_TABLET_COMPACTION_HISTORY WHERE tablet_id = @tid ORDER BY start_time;
SELECT type, COUNT(*) AS n, MIN(start_time) AS first_start, MAX(finish_time) AS last_finish
  FROM oceanbase.GV$OB_TABLET_COMPACTION_HISTORY WHERE start_time > (SELECT MAX(start_time) - INTERVAL 2 MINUTE FROM oceanbase.GV$OB_TABLET_COMPACTION_HISTORY)
 GROUP BY type;
-- ⑥
SELECT 'after' AS stage, NOW(6) AS t_bj, ROUND(active_span / 1048576, 1) AS active_mb, ROUND(memstore_used / 1048576, 1) AS used_mb,
       ROUND(freeze_trigger / 1048576, 1) AS trigger_mb, freeze_cnt FROM oceanbase.GV$OB_MEMSTORE;
SELECT 'after' AS stage, table_type, size, start_log_scn, end_log_scn, is_active, contain_uncommitted_row
  FROM oceanbase.GV$OB_SSTABLES WHERE tablet_id = @tid ORDER BY table_type, end_log_scn;
SELECT 'after' AS stage, begin_lsn, base_lsn, end_lsn, log_disk_in_use, ROUND(100 * log_disk_in_use / log_disk_size, 2) AS used_pct
  FROM oceanbase.GV$OB_LOG_STAT, oceanbase.GV$OB_UNITS WHERE ls_id = 1001;
SELECT COUNT(*) AS rows_after_freeze, SUM(LENGTH(v)) AS v_bytes FROM e06_redo_test;
