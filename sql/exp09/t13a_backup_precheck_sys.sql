SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- T13 备份前检查（sys 租户，只读）—— bash scripts/run_sql.sh -t sys sql/exp09/t13a_backup_precheck_sys.sql
-- 文档依据（OceanBase 4.2.x）：日志归档 ALTER SYSTEM SET LOG_ARCHIVE_DEST / ARCHIVELOG / NOARCHIVELOG（"ARCHIVELOG"语法页）；
-- 发起数据备份前提：归档 STATUS 为 DOING（"Initiate a full data backup job"/"发起数据备份"）；
-- 归档状态机 PREPARE → BEGINNING → DOING，关闭 STOPPING → STOP（"日志归档状态机介绍"）；
-- 备份视图 CDB_OB_BACKUP_JOBS / _JOB_HISTORY / _TASKS / _SET_FILES（"Views related to data backup" V4.2.1）。
-- ============================================================================
SELECT tenant_id, tenant_name, tenant_type, compatibility_mode, status, log_mode FROM oceanbase.DBA_OB_TENANTS ORDER BY tenant_id;
SELECT tenant_id, dest_no, name, value FROM oceanbase.CDB_OB_ARCHIVE_DEST ORDER BY tenant_id, dest_no, name;
SELECT tenant_id, name, value FROM oceanbase.CDB_OB_BACKUP_PARAMETER ORDER BY tenant_id, name;
SELECT tenant_id, dest_id, round_id, status, start_scn_display, checkpoint_scn_display, path FROM oceanbase.CDB_OB_ARCHIVELOG;
SELECT COUNT(*) AS backup_jobs FROM oceanbase.CDB_OB_BACKUP_JOBS;
SELECT COUNT(*) AS backup_job_history FROM oceanbase.CDB_OB_BACKUP_JOB_HISTORY;
SELECT COUNT(*) AS backup_set_files FROM oceanbase.CDB_OB_BACKUP_SET_FILES;
-- 资源：恢复可行性评估也用这几行
SELECT svr_ip, zone, cpu_capacity, cpu_assigned, ROUND(mem_capacity/1024/1024/1024, 2) AS mem_cap_gb, ROUND(mem_assigned/1024/1024/1024, 2) AS mem_assigned_gb,
       ROUND(log_disk_capacity/1024/1024/1024, 2) AS log_disk_cap_gb, ROUND(log_disk_assigned/1024/1024/1024, 2) AS log_disk_assigned_gb,
       ROUND(log_disk_in_use/1024/1024/1024, 2) AS log_disk_in_use_gb, ROUND(data_disk_capacity/1024/1024/1024, 2) AS data_disk_cap_gb,
       ROUND(data_disk_in_use/1024/1024/1024, 2) AS data_disk_in_use_gb
  FROM oceanbase.GV$OB_SERVERS;
SELECT u.tenant_id, t.tenant_name, u.max_cpu, u.min_cpu, ROUND(u.memory_size/1024/1024/1024, 2) AS mem_gb, ROUND(u.log_disk_size/1024/1024/1024, 2) AS log_disk_gb
  FROM oceanbase.DBA_OB_UNITS u LEFT JOIN oceanbase.DBA_OB_TENANTS t ON t.tenant_id = u.tenant_id ORDER BY u.tenant_id;
