SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- T13 ④ 关闭 test 租户的日志归档（sys 租户）。归档目的地 / 数据备份目的地两个配置保留（指向已有备份，供恢复评估与后续使用），
-- 关闭后由 Git Bash 轮询直到 STATUS = STOP（logs/exp09/t13h_wait_archive_stop.log）。
-- ============================================================================
SELECT NOW(6) AS t, tenant_id, round_id, status, checkpoint_scn_display FROM oceanbase.CDB_OB_ARCHIVELOG;
ALTER SYSTEM NOARCHIVELOG TENANT = test;
SELECT NOW(6) AS t, tenant_id, round_id, status, checkpoint_scn_display FROM oceanbase.CDB_OB_ARCHIVELOG;
