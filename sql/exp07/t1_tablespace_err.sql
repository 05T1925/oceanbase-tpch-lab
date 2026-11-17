SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T1 · 表空间（指导书 06-2 §1.1～1.2）——test 租户。
-- 预期多数语句失败（基线 E22 ①），用 run_sql.sh -f 运行，以日志中的 ERROR 行为准（ERROR 行可能出现在语句回显的紧上方）。
-- 用到的对象都以 e07_ 开头；本文件结束时不留任何对象。

-- ① 最简写法（OB 文档"CREATE TABLESPACE（MySQL 模式）"的语法）
CREATE TABLESPACE e07_ts1;

-- ② MySQL InnoDB 写法：ADD DATAFILE … FILE_BLOCK_SIZE（OB 文档称这些关键字"仅语法兼容、功能不生效"）
CREATE TABLESPACE e07_ts1 ADD DATAFILE 'e07_ts1.ibd' FILE_BLOCK_SIZE = 16384;
CREATE TABLESPACE e07_ts1 ADD DATAFILE 'e07_ts1.ibd';

-- ③ 指导书 §1.2 描述的 openGauss 写法（RELATIVE LOCATION + MAXSIZE；pg_location 目录、配额）
CREATE TABLESPACE e07_ts1 RELATIVE LOCATION 'tablespace/tablespace_1' MAXSIZE '10G';

-- ④ 建表时指定表空间：表是否被建出来？
CREATE TABLE e07_ts_t (k INT PRIMARY KEY, v VARCHAR(10)) TABLESPACE e07_ts1;
SELECT COUNT(*) AS e07_ts_t_created FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name = 'e07_ts_t';

-- ⑤ 已有表改到某个表空间（先建一张两行的探针表，最后删除）
CREATE TABLE e07_ts_probe (k INT PRIMARY KEY, v VARCHAR(10));
INSERT INTO e07_ts_probe VALUES (1, 'a'), (2, 'b');
ALTER TABLE e07_ts_probe TABLESPACE e07_ts1;
ALTER TABLE e07_ts_probe TABLESPACE innodb_system;
SHOW CREATE TABLE e07_ts_probe;
DROP TABLE e07_ts_probe;

-- ⑥ 删除表空间
DROP TABLESPACE e07_ts1;
DROP TABLESPACE IF EXISTS e07_ts1;

-- ⑦ 与表空间有关的系统视图：哪些存在
SELECT * FROM oceanbase.DBA_OB_TABLESPACES;
SELECT table_schema, table_name FROM information_schema.TABLES
 WHERE table_schema IN ('oceanbase', 'information_schema', 'mysql') AND UPPER(table_name) LIKE '%TABLESPACE%'
 ORDER BY table_schema, table_name;
SELECT COUNT(*) AS files_rows FROM information_schema.FILES;
SELECT DISTINCT tablespace_name FROM information_schema.PARTITIONS WHERE table_schema = DATABASE();

-- ⑧ 旁证：OB 的物理存储属性写在表上（BLOCK_SIZE 宏块内微块大小、TABLET_SIZE、COMPRESSION、PCTFREE……），
--    数据目录与数据文件大小是集群级参数；透明加密由租户参数 tde_method 控制（本环境 none）
SHOW CREATE TABLE orders;
SHOW PARAMETERS LIKE 'tde_method';
SHOW PARAMETERS LIKE 'data_dir';
SHOW PARAMETERS LIKE 'datafile_size';

-- ⑨ 收尾核对：本文件没有留下 e07_ 对象
SELECT COUNT(*) AS e07_objects_left FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name LIKE 'e07%';
