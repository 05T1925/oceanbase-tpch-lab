SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- T13 ① 为 test 租户设置日志归档目的地并开启归档（sys 租户）
-- 路径在容器的 oblab_ob 卷内（/root/ob/backup/archive），单机部署，file:// 本地路径（指导书 §2.4.5 的 NFS 是多机场景的要求）。
-- 之后由 Git Bash 轮询 CDB_OB_ARCHIVELOG 直到 STATUS = DOING（logs/exp09/t13c_wait_archive.log）。
-- ============================================================================
ALTER SYSTEM SET LOG_ARCHIVE_DEST = 'LOCATION=file:///root/ob/backup/archive' TENANT = test;
SELECT tenant_id, dest_no, name, value FROM oceanbase.CDB_OB_ARCHIVE_DEST ORDER BY tenant_id, dest_no, name;
ALTER SYSTEM ARCHIVELOG TENANT = test;
SELECT NOW(6) AS t, tenant_id, dest_id, round_id, status, start_scn_display, checkpoint_scn_display, path FROM oceanbase.CDB_OB_ARCHIVELOG;
SELECT tenant_id, tenant_name, log_mode FROM oceanbase.DBA_OB_TENANTS WHERE tenant_id = 1002;
