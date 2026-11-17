SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T2.1 · 复现指导书 06-2 §1.6.1 / §1.7 的分区示例（表名 partition_orders_1 → e07_orders_p0）
-- 顺序与指导书一致：建表 → 查表与分区信息 → §1.7.1 删 p4、加 p_4（此时表还是空的）→ §1.7.3 INSERT … SELECT 导入 → 按分区计数。
-- 预期（基线 P6 预期值表）：p1～p3、p_4 = 27 / 28 / 24 / 299921 行（订单号是稀疏键，取值 1～1200000）。
SET ob_query_timeout = 600000000;
DROP TABLE IF EXISTS e07_orders_p0;

-- 指导书原文的建表语句（只改表名；列定义与指导书一致：除主键外未写 NOT NULL）
create table e07_orders_p0(
  o_orderkey integer, o_custkey integer, o_orderstatus char(1), o_totalprice decimal(15,2), o_orderdate date,
  o_orderpriority char(15), o_clerk char(15), o_shippriority integer, o_comment varchar(79),
  PRIMARY KEY (o_orderkey)
) partition by range(o_orderkey) (
  partition p1 values less than(100),
  partition p2 values less than(200),
  partition p3 values less than(300),
  partition p4 values less than(maxvalue)
);
SHOW CREATE TABLE e07_orders_p0;

-- 指导书"查看表详情"：原文 table_schema='tpc'（旧库名），这里用 DATABASE()；只列与分区有关的列
SELECT table_schema, table_name, engine, table_rows, create_options, table_collation
  FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name = 'e07_orders_p0';

-- 指导书"列出各分区情况"的查询（原样，只改表名）
SELECT TABLE_NAME AS relname, PARTITION_METHOD AS parttype, SUBPARTITION_METHOD AS subparttype,
       PARTITION_NAME AS parentid, PARTITION_DESCRIPTION AS boundaries
  FROM information_schema.PARTITIONS WHERE TABLE_NAME = 'e07_orders_p0';

-- §1.7.1 删除分区 p4、添加分区 p_4（空表上执行；有数据时 DROP PARTITION 会连数据一起删，见 t2f）
ALTER TABLE e07_orders_p0 DROP PARTITION p4;
ALTER TABLE e07_orders_p0 ADD PARTITION (PARTITION p_4 VALUES LESS THAN(MAXVALUE));
SELECT TABLE_NAME AS relname, PARTITION_METHOD AS parttype, PARTITION_NAME AS parentid,
       PARTITION_ORDINAL_POSITION AS pos, PARTITION_DESCRIPTION AS boundaries, TABLE_ROWS
  FROM information_schema.PARTITIONS WHERE table_schema = DATABASE() AND TABLE_NAME = 'e07_orders_p0'
 ORDER BY PARTITION_ORDINAL_POSITION;

-- §1.7.3 "数据转移"：指导书实际做的是 INSERT … SELECT
select count(*) from orders;
insert into e07_orders_p0 select * from orders;
select count(*) from e07_orders_p0;
-- 指导书写法 count (*)（函数名与括号之间有空格；MySQL 默认 sql_mode 下会报 1064 / 1630，OB 接受）
select count (*) from e07_orders_p0 partition(p2);
-- 指导书 select * from … partition(p2)：28 行，原样输出
select * from e07_orders_p0 partition(p2);

-- 各分区行数（PARTITION 子句逐个计数）与占比；TABLE_ROWS 列未收集统计信息时为 NULL（E22 ⑦）
SELECT 'p1' AS part, COUNT(*) AS n, MIN(o_orderkey) AS min_key, MAX(o_orderkey) AS max_key FROM e07_orders_p0 PARTITION (p1)
UNION ALL SELECT 'p2', COUNT(*), MIN(o_orderkey), MAX(o_orderkey) FROM e07_orders_p0 PARTITION (p2)
UNION ALL SELECT 'p3', COUNT(*), MIN(o_orderkey), MAX(o_orderkey) FROM e07_orders_p0 PARTITION (p3)
UNION ALL SELECT 'p_4', COUNT(*), MIN(o_orderkey), MAX(o_orderkey) FROM e07_orders_p0 PARTITION (p_4);
SELECT ROUND(100 * SUM(o_orderkey >= 300) / COUNT(*), 3) AS pct_in_last_partition,
       COUNT(*) AS total, MIN(o_orderkey), MAX(o_orderkey), COUNT(DISTINCT o_orderkey % 32) AS distinct_mod32
  FROM e07_orders_p0;

-- 副本与金表逐行一致（整行 CRC 和 = 基线 643769946054224）
SELECT COUNT(*) AS n, CAST(SUM(CRC32(CONCAT_WS('|', o_orderkey, o_custkey, o_orderstatus, o_totalprice, o_orderdate,
       o_orderpriority, o_clerk, o_shippriority, o_comment))) AS CHAR) AS crc FROM e07_orders_p0;
