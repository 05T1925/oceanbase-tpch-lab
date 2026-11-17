SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T1 · 表空间——sys 租户（run_sql.sh -t sys -f）。只尝试建 / 删表空间，查看内部表，不建任何其他对象。
-- OB 文档称"系统租户不能建表空间，须在业务租户"；本环境 test 租户也不支持（t1_tablespace_err.log），这里对照 sys 的报错。

CREATE TABLESPACE e07_ts_sys;
CREATE TABLESPACE e07_ts_sys ADD DATAFILE 'e07_ts_sys.ibd' FILE_BLOCK_SIZE = 16384;
DROP TABLESPACE e07_ts_sys;

-- 内部元数据表 / 视图里与表空间有关的对象（代码里有"表空间"这一元数据，但用户语句不开放）
SELECT table_name FROM information_schema.TABLES
 WHERE table_schema = 'oceanbase' AND UPPER(table_name) LIKE '%TABLESPACE%' ORDER BY table_name;
SELECT tenant_id, COUNT(*) AS tablespaces FROM oceanbase.__all_virtual_tenant_tablespace GROUP BY tenant_id;
SELECT COUNT(*) AS sys_tablespaces FROM oceanbase.__all_tenant_tablespace;

-- 透明加密参数（各租户）：tde_method = none 表示不能使用 TDE
SELECT tenant_id, name, value FROM oceanbase.GV$OB_PARAMETERS WHERE name = 'tde_method' ORDER BY tenant_id;
