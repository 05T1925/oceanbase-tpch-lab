-- 第 4 章 · T1-4 两种建约束方式的结果对比：结构是否等价（列定义、约束清单、CHECK 子句、外键规则）
-- 运行：bash scripts/run_sql.sh sql/exp04/t1d_compare.sql（前置：t1b、t1c、t1_err）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 列定义逐列对比（类型 / 可空 / 默认值）：不一致的列数应为 0
SELECT a.column_name, a.column_type, a.is_nullable, a.column_default,
       b.column_type AS type2, b.is_nullable AS null2, b.column_default AS default2,
       (a.column_type = b.column_type AND a.is_nullable = b.is_nullable AND a.column_default <=> b.column_default) AS same
  FROM information_schema.COLUMNS a
  JOIN information_schema.COLUMNS b ON b.table_schema = a.table_schema AND b.table_name = 'e04_supplier2' AND b.column_name = a.column_name
 WHERE a.table_schema = DATABASE() AND a.table_name = 'e04_supplier1'
 ORDER BY a.ordinal_position;

-- ② 约束清单（名字不同、类型与数量应相同：PRIMARY KEY 1、UNIQUE 1、CHECK 2、FOREIGN KEY 1）
SELECT table_name, constraint_type, COUNT(*) AS n, GROUP_CONCAT(constraint_name ORDER BY constraint_name) AS names
  FROM information_schema.TABLE_CONSTRAINTS
 WHERE table_schema = DATABASE() AND table_name IN ('e04_supplier1', 'e04_supplier2')
 GROUP BY table_name, constraint_type ORDER BY constraint_type, table_name;

-- ③ CHECK 子句（information_schema.CHECK_CONSTRAINTS 在 OB 4.2.1 中存在）
SELECT constraint_name, check_clause FROM information_schema.CHECK_CONSTRAINTS
 WHERE constraint_schema = DATABASE() AND constraint_name LIKE 'ck_e04_supplier%' ORDER BY constraint_name;

-- ④ 键所含的列（PK / UK / FK）
SELECT table_name, constraint_name, GROUP_CONCAT(column_name ORDER BY ordinal_position) AS cols,
       MAX(referenced_table_name) AS ref_table, MAX(referenced_column_name) AS ref_col
  FROM information_schema.KEY_COLUMN_USAGE
 WHERE table_schema = DATABASE() AND table_name IN ('e04_supplier1', 'e04_supplier2')
 GROUP BY table_name, constraint_name ORDER BY constraint_name, table_name;

-- ⑤ 外键的更新 / 删除规则（默认 RESTRICT）
SELECT constraint_name, table_name, referenced_table_name, update_rule, delete_rule
  FROM information_schema.REFERENTIAL_CONSTRAINTS
 WHERE constraint_schema = DATABASE() AND table_name IN ('e04_supplier1', 'e04_supplier2');

-- ⑥ 数据相同
SELECT 'e04_supplier1' AS t, COUNT(*) AS n, SUM(CRC32(CONCAT_WS('|', s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment))) AS crc FROM e04_supplier1
UNION ALL
SELECT 'e04_supplier2', COUNT(*), SUM(CRC32(CONCAT_WS('|', s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment))) FROM e04_supplier2;

-- ⑦ 两张表的建表语句（并排留证）
SHOW CREATE TABLE e04_supplier1;
SHOW CREATE TABLE e04_supplier2;
