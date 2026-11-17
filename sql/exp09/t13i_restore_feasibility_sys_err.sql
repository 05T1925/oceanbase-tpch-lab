SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- T13 ⑤ 恢复可行性评估（sys 租户，run_sql.sh -t sys -f）
-- 物理恢复要先为新租户建 资源规格 → 资源池（创建资源池时才真正分配 Unit，节点资源不够即失败，见指导书 §2.4.6.1.2），
-- 再 ALTER SYSTEM RESTORE <新租户> FROM '<数据备份路径>,<归档路径>' … WITH 'pool_list=…'。
-- 这里只做到"建资源池"这一步取证：用最小规格（1 CPU / 1G 内存 / 2G 日志盘）试建，预期因内存已分配完而失败；
-- 不缩容 test 租户（任务卡要求）。试建的资源规格（以及万一成功的资源池）在本文件末尾删除。
-- ============================================================================
-- 节点总量与已分配量
SELECT svr_ip, cpu_capacity, cpu_assigned, ROUND(mem_capacity/1024/1024/1024, 2) AS mem_cap_gb, ROUND(mem_assigned/1024/1024/1024, 2) AS mem_assigned_gb,
       ROUND((mem_capacity - mem_assigned)/1024/1024/1024, 2) AS mem_free_gb,
       ROUND(log_disk_capacity/1024/1024/1024, 2) AS log_disk_cap_gb, ROUND(log_disk_assigned/1024/1024/1024, 2) AS log_disk_assigned_gb,
       ROUND((log_disk_capacity - log_disk_assigned)/1024/1024/1024, 2) AS log_disk_free_gb
  FROM oceanbase.GV$OB_SERVERS;
SELECT u.tenant_id, t.tenant_name, u.max_cpu, ROUND(u.memory_size/1024/1024/1024, 2) AS mem_gb, ROUND(u.log_disk_size/1024/1024/1024, 2) AS log_disk_gb
  FROM oceanbase.DBA_OB_UNITS u LEFT JOIN oceanbase.DBA_OB_TENANTS t ON t.tenant_id = u.tenant_id ORDER BY u.tenant_id;
SHOW PARAMETERS LIKE 'memory_limit';
SHOW PARAMETERS LIKE 'system_memory';
SHOW PARAMETERS LIKE '__min_full_resource_pool_memory';
SELECT name, value, scope, info FROM oceanbase.GV$OB_PARAMETERS WHERE name IN ('__min_full_resource_pool_memory', 'memory_limit', 'system_memory');
-- 试建最小资源规格 + 资源池
CREATE RESOURCE UNIT p4_restore_probe_unit MEMORY_SIZE = '1G', MAX_CPU = 1, MIN_CPU = 1, LOG_DISK_SIZE = '2G';
SELECT unit_config_id, name, max_cpu, ROUND(memory_size/1024/1024/1024, 2) AS mem_gb, ROUND(log_disk_size/1024/1024/1024, 2) AS log_disk_gb FROM oceanbase.DBA_OB_UNIT_CONFIGS ORDER BY unit_config_id;
CREATE RESOURCE POOL p4_restore_probe_pool UNIT = 'p4_restore_probe_unit', UNIT_NUM = 1, ZONE_LIST = ('zone1');
SELECT resource_pool_id, name, tenant_id, unit_count, unit_config_id FROM oceanbase.DBA_OB_RESOURCE_POOLS ORDER BY resource_pool_id;
-- 清理（资源池若未建成，DROP 会报错，属预期）
DROP RESOURCE POOL p4_restore_probe_pool;
DROP RESOURCE UNIT p4_restore_probe_unit;
-- 第二次：按下限 2G 内存试建（若 1G 低于 __min_full_resource_pool_memory 而被拒），看是否因资源不足失败
CREATE RESOURCE UNIT p4_restore_probe_unit2 MEMORY_SIZE = '2G', MAX_CPU = 1, MIN_CPU = 1, LOG_DISK_SIZE = '2G';
CREATE RESOURCE POOL p4_restore_probe_pool2 UNIT = 'p4_restore_probe_unit2', UNIT_NUM = 1, ZONE_LIST = ('zone1');
SELECT resource_pool_id, name, tenant_id, unit_count, unit_config_id FROM oceanbase.DBA_OB_RESOURCE_POOLS ORDER BY resource_pool_id;
DROP RESOURCE POOL p4_restore_probe_pool2;
DROP RESOURCE UNIT p4_restore_probe_unit2;
SELECT unit_config_id, name FROM oceanbase.DBA_OB_UNIT_CONFIGS ORDER BY unit_config_id;
SELECT resource_pool_id, name, tenant_id FROM oceanbase.DBA_OB_RESOURCE_POOLS ORDER BY resource_pool_id;
