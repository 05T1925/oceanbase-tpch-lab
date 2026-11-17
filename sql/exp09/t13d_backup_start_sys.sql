SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- T13 ② 设置数据备份目的地并对 test 租户发起一次全量备份（sys 租户）；前提：归档已是 DOING
-- 之后由 Git Bash 轮询 CDB_OB_BACKUP_JOBS / _JOB_HISTORY 直到任务结束（logs/exp09/t13e_wait_backup.log）。
-- ============================================================================
SELECT tenant_id, status, checkpoint_scn_display FROM oceanbase.CDB_OB_ARCHIVELOG;
ALTER SYSTEM SET DATA_BACKUP_DEST = 'file:///root/ob/backup/data' TENANT = test;
SELECT tenant_id, name, value FROM oceanbase.CDB_OB_BACKUP_PARAMETER ORDER BY tenant_id, name;
ALTER SYSTEM BACKUP TENANT = test;
SELECT NOW(6) AS t, tenant_id, job_id, backup_set_id, backup_type, job_level, plus_archivelog, start_timestamp, end_timestamp, status, result, path FROM oceanbase.CDB_OB_BACKUP_JOBS;
