SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- T13 ③ 备份结果（sys 租户，只读）：任务历史、任务明细、备份集、归档进度与 piece
-- ============================================================================
SELECT tenant_id, job_id, backup_set_id, backup_type, job_level, plus_archivelog, start_timestamp, end_timestamp,
       TIMESTAMPDIFF(MICROSECOND, start_timestamp, end_timestamp) / 1000000 AS job_seconds, status, result, comment, path
  FROM oceanbase.CDB_OB_BACKUP_JOB_HISTORY ORDER BY job_id;
SELECT tenant_id, task_id, job_id, backup_set_id, start_timestamp, end_timestamp, status, start_scn, end_scn,
       input_bytes, output_bytes, output_rate_bytes, extra_meta_bytes, tablet_count, finish_tablet_count, macro_block_count, finish_macro_block_count, file_count, result
  FROM oceanbase.CDB_OB_BACKUP_TASK_HISTORY ORDER BY task_id;
SELECT tenant_id, backup_set_id, dest_id, backup_type, start_timestamp, end_timestamp, elapsed_secondes, status, file_status, plus_archivelog,
       start_replay_scn_display, min_restore_scn_display, input_bytes, output_bytes, ROUND(output_bytes/1024/1024, 2) AS output_mb,
       tablet_count, macro_block_count, file_count, tenant_compatible, backup_compatible, cluster_version, path
  FROM oceanbase.CDB_OB_BACKUP_SET_FILES ORDER BY backup_set_id;
SELECT NOW(6) AS t, tenant_id, dest_id, round_id, status, start_scn_display, checkpoint_scn_display, input_bytes_display, output_bytes_display, compression_ratio, path
  FROM oceanbase.CDB_OB_ARCHIVELOG;
SELECT tenant_id, round_id, piece_id, status, start_scn_display, checkpoint_scn_display, input_bytes_display, output_bytes_display, file_status, path
  FROM oceanbase.CDB_OB_ARCHIVELOG_PIECE_FILES ORDER BY round_id, piece_id;
SELECT tenant_id, round_id, status, start_scn_display, checkpoint_scn_display, input_bytes_display, output_bytes_display
  FROM oceanbase.CDB_OB_ARCHIVELOG_SUMMARY ORDER BY round_id;
