-- 第 2 章 · 环境探测（sys 租户）：版本、资源、租户与 Unit
-- 运行：bash scripts/run_sql.sh -t sys -f sql/exp02/env_probe_sys.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

SELECT @@version_comment;

-- 集群级内存/磁盘参数（MINI 模式：memory_limit=6G、system_memory=1G）
SHOW PARAMETERS LIKE 'memory_limit';
SELECT name, value, scope FROM oceanbase.GV$OB_PARAMETERS
 WHERE name IN ('memory_limit','system_memory','datafile_size','log_disk_size','cpu_count',
                'syslog_level','max_syslog_file_count','enable_syslog_recycle','__min_full_resource_pool_memory')
 ORDER BY name;

-- 服务器资源总览
SELECT svr_ip, svr_port, cpu_capacity, cpu_assigned, mem_capacity, mem_assigned,
       log_disk_capacity, log_disk_assigned, data_disk_capacity, data_disk_in_use
  FROM oceanbase.GV$OB_SERVERS;

-- 租户
SELECT * FROM oceanbase.DBA_OB_TENANTS\G

-- Unit 与规格
SELECT * FROM oceanbase.DBA_OB_UNITS\G
SELECT * FROM oceanbase.DBA_OB_UNIT_CONFIGS\G
SELECT * FROM oceanbase.DBA_OB_RESOURCE_POOLS\G

-- 各租户 memstore
SELECT tenant_id, active_span, freeze_trigger, freeze_cnt, memstore_used, memstore_limit
  FROM oceanbase.GV$OB_MEMSTORE;

-- sys 租户自己的 secure_file_priv（指导书让在 sys 上设，但它是租户级变量，对 test 无效）
SHOW VARIABLES LIKE 'secure_file_priv';
