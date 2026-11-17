SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T1.3 + T4.6 · 表空间的替代实验：数据到底放在哪里。
-- OB 不用表空间来组织存储；每个"非分区表 / 表的每个分区 / LOCAL 索引的每个分区 / GLOBAL 索引（的每个分区）"各是一个 tablet，
-- tablet 归属某个日志流（LS，复制与事务的单位）；所有 tablet 的 SSTable 宏块都落在同一个数据文件（block_file，目录见 data_dir 参数，
-- t1_tablespace_err.log ⑧：/root/ob/store；数据文件与 clog 属第 6 章 P8 的内容，这里不展开）。
-- 对象：非分区副本 e07_orders（此时只剩主键，t3e/t3f 后）与按年分区表 e07_orders_y（7 个分区 + 3 个 LOCAL 索引 + 1 个 LOCAL 唯一索引
--       + 1 个 GLOBAL 索引 + 1 个 GLOBAL 唯一索引 + 1 个 GLOBAL HASH 4 分区索引，t4a / t4c）。
SET ob_query_timeout = 600000000;

-- ① 日志流：test 租户有哪些 LS
SELECT ls_id, status, primary_zone, unit_group_id, ls_group_id FROM oceanbase.DBA_OB_LS ORDER BY ls_id;

-- ② 每个对象占几个 tablet、在哪个 LS（数据表的行 index_name 为 NULL；索引行的 table_name 是内部索引表名 __idx_<数据表ID>_<索引名>）
SELECT IFNULL(l.index_name, CONCAT(l.table_name, '（数据）')) AS object_name, l.table_type,
       COUNT(*) AS tablets, GROUP_CONCAT(DISTINCT l.ls_id) AS ls_ids, MIN(l.tablet_id) AS min_tablet, MAX(l.tablet_id) AS max_tablet,
       GROUP_CONCAT(IFNULL(l.partition_name, '-') ORDER BY l.tablet_id) AS partitions
  FROM oceanbase.DBA_OB_TABLE_LOCATIONS l
 WHERE l.database_name = DATABASE()
   AND (l.table_name IN ('e07_orders', 'e07_orders_y')
        OR l.data_table_id IN (SELECT DISTINCT table_id FROM oceanbase.DBA_OB_TABLE_LOCATIONS
                               WHERE database_name = DATABASE() AND table_name IN ('e07_orders', 'e07_orders_y')))
 GROUP BY l.data_table_id, l.table_id, l.table_name, l.index_name, l.table_type
 ORDER BY MIN(l.tablet_id);

-- ③ 明细：按年分区表的数据分区、一个 LOCAL 索引、一个 GLOBAL 索引、全局分区索引 → tablet_id → ls_id
SELECT l.table_name, l.index_name, l.partition_name, l.tablet_id, l.ls_id, l.role, l.table_type
  FROM oceanbase.DBA_OB_TABLE_LOCATIONS l
 WHERE l.database_name = DATABASE()
   AND (l.table_name = 'e07_orders_y' OR l.index_name IN ('idx_y_custkey_local', 'idx_y_custkey_global', 'idx_y_custkey_gp'))
 ORDER BY l.index_name IS NOT NULL, l.index_name, l.tablet_id;

-- ④ tablet 里的数据在哪：每个 tablet 的 SSTable / MemTable（GV$OB_SSTABLES；新写入的数据先在 MemTable，转储后成为 MINI/MINOR SSTable，
--    合并后成为 MAJOR SSTable；SSTable 由宏块组成，宏块都在 block_file 里）。只看按年分区表 7 个数据分区的 tablet
SELECT s.table_type, COUNT(*) AS objects, COUNT(DISTINCT s.tablet_id) AS tablets, SUM(s.size) AS total_size
  FROM oceanbase.GV$OB_SSTABLES s
 WHERE s.tablet_id IN (SELECT tablet_id FROM oceanbase.DBA_OB_TABLE_LOCATIONS
                        WHERE database_name = DATABASE() AND table_name = 'e07_orders_y' AND index_name IS NULL)
 GROUP BY s.table_type ORDER BY s.table_type;
SELECT r.tablet_id, l.partition_name, r.ls_id, r.data_size, r.required_size, r.compaction_scn
  FROM oceanbase.DBA_OB_TABLET_REPLICAS r
  JOIN oceanbase.DBA_OB_TABLE_LOCATIONS l ON l.tablet_id = r.tablet_id AND l.database_name = DATABASE() AND l.table_name = 'e07_orders_y' AND l.index_name IS NULL
 ORDER BY r.tablet_id;

-- ⑤ 对照：锁视图 TM 锁的 ID1 也是 tablet_id（第 9 章 / 本章 t2_lock_* 场景），可以用这张表把 tablet 反查回"哪张表的哪个分区"
SELECT database_name, table_name, partition_name, index_name FROM oceanbase.DBA_OB_TABLE_LOCATIONS
 WHERE tablet_id = (SELECT MIN(tablet_id) FROM oceanbase.DBA_OB_TABLE_LOCATIONS WHERE database_name = DATABASE() AND table_name = 'e07_orders_y' AND partition_name = 'p2019' AND index_name IS NULL);
