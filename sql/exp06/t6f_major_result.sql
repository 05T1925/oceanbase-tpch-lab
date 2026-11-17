SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T6-⑥ 全量合并结果（test 租户，只读）：e06_redo_test 的 tablet 从 MINI/MINOR 变为 MAJOR；本租户合并汇总
-- ============================================================================
SELECT tablet_id INTO @tid FROM oceanbase.DBA_OB_TABLE_LOCATIONS WHERE database_name = DATABASE() AND table_name = 'e06_redo_test';
SELECT @tid AS e06_redo_test_tablet;
SELECT table_type, size, start_log_scn, end_log_scn, upper_trans_version, is_active
  FROM oceanbase.GV$OB_SSTABLES WHERE tablet_id = @tid ORDER BY table_type, end_log_scn;
SELECT type, compaction_scn, start_time, finish_time, occupy_size, macro_block_count, total_row_count, compression_ratio
  FROM oceanbase.GV$OB_TABLET_COMPACTION_HISTORY WHERE tablet_id = @tid ORDER BY start_time;
SELECT frozen_scn, frozen_time, last_scn, last_finish_time, start_time, status, is_error FROM oceanbase.DBA_OB_MAJOR_COMPACTION;
SELECT type, COUNT(*) AS tablets, MIN(start_time) AS first_start, MAX(finish_time) AS last_finish,
       ROUND(SUM(occupy_size) / 1048576, 1) AS occupy_mb, SUM(total_row_count) AS rows_total
  FROM oceanbase.GV$OB_TABLET_COMPACTION_HISTORY
 WHERE type = 'MAJOR_MERGE' AND compaction_scn = (SELECT frozen_scn FROM oceanbase.DBA_OB_MAJOR_COMPACTION)
 GROUP BY type;
-- 金表 lineitem 的 tablet 也被重写为新的 MAJOR（数据不变，check_gold 在收尾时核对）
SELECT t.table_name, s.table_type, ROUND(s.size / 1048576, 1) AS size_mb, s.end_log_scn
  FROM oceanbase.DBA_OB_TABLE_LOCATIONS t JOIN oceanbase.GV$OB_SSTABLES s ON s.tablet_id = t.tablet_id
 WHERE t.database_name = DATABASE() AND t.table_name = 'lineitem' AND t.index_name IS NULL
 ORDER BY s.table_type;
SELECT ls_id, begin_lsn, base_lsn, end_lsn FROM oceanbase.GV$OB_LOG_STAT ORDER BY ls_id;
SELECT log_disk_in_use, ROUND(100 * log_disk_in_use / log_disk_size, 2) AS used_pct, ROUND(data_disk_in_use / 1048576, 1) AS data_disk_in_use_mb
  FROM oceanbase.GV$OB_UNITS;
