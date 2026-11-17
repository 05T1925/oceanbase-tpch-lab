SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- T13 ⑥ 收尾状态（sys 租户，只读）：本阶段改过的系统配置逐项核对
--   已恢复：日志归档已关闭（STOP，log_mode = NOARCHIVELOG）；恢复评估试建的资源规格 / 资源池已删除。
--   保留：test 租户的 LOG_ARCHIVE_DEST 与 DATA_BACKUP_DEST 两项配置（指向已完成的备份，保留以便日后恢复/再次备份），
--         以及备份文件本身（容器卷 /root/ob/backup，约 143 MB）。
-- ============================================================================
SELECT tenant_id, tenant_name, log_mode FROM oceanbase.DBA_OB_TENANTS ORDER BY tenant_id;
SELECT tenant_id, dest_id, round_id, status, start_scn_display, checkpoint_scn_display FROM oceanbase.CDB_OB_ARCHIVELOG;
SELECT tenant_id, dest_no, name, value FROM oceanbase.CDB_OB_ARCHIVE_DEST ORDER BY tenant_id, dest_no, name;
SELECT tenant_id, name, value FROM oceanbase.CDB_OB_BACKUP_PARAMETER ORDER BY tenant_id, name;
SELECT tenant_id, backup_set_id, backup_type, status, file_status, min_restore_scn_display, ROUND(output_bytes/1024/1024, 2) AS output_mb, path FROM oceanbase.CDB_OB_BACKUP_SET_FILES;
SELECT COUNT(*) AS running_backup_jobs FROM oceanbase.CDB_OB_BACKUP_JOBS;
SELECT unit_config_id, name FROM oceanbase.DBA_OB_UNIT_CONFIGS ORDER BY unit_config_id;
SELECT resource_pool_id, name, tenant_id FROM oceanbase.DBA_OB_RESOURCE_POOLS ORDER BY resource_pool_id;
SELECT svr_ip, ROUND(mem_assigned/1024/1024/1024, 2) AS mem_assigned_gb, ROUND(log_disk_assigned/1024/1024/1024, 2) AS log_disk_assigned_gb, ROUND(log_disk_in_use/1024/1024/1024, 2) AS log_disk_in_use_gb FROM oceanbase.GV$OB_SERVERS;
