SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T2.3 · 分区管理中预期失败的操作（run_sql.sh -f）。对象：指导书示例表 e07_orders_p0（p1/p2/p3/p_4，p_4 = MAXVALUE）、
-- 按年表 e07_orders_y（无 MAXVALUE）。每条失败后都核对分区列表 / 行数没有变化。
SET ob_query_timeout = 600000000;
SELECT partition_name, partition_description FROM information_schema.PARTITIONS
 WHERE table_schema = DATABASE() AND table_name = 'e07_orders_p0' ORDER BY partition_ordinal_position;

-- ① 已有 MAXVALUE 分区时 ADD PARTITION → 预期 1493（指导书 §1.6.1"如果最后一个 Range 分区指定了 MAXVALUE，则不能新增分区"）
ALTER TABLE e07_orders_p0 ADD PARTITION (PARTITION p5 VALUES LESS THAN (400));
-- 按年表：新分区的上界不大于现有最大上界 → 同为 1493
ALTER TABLE e07_orders_y ADD PARTITION (PARTITION p2021b VALUES LESS THAN (2022));

-- ② 拆分 / 合并分区：MySQL 的 REORGANIZE PARTITION → 预期 4179
ALTER TABLE e07_orders_p0 REORGANIZE PARTITION p_4 INTO (
  PARTITION p4 VALUES LESS THAN (600000), PARTITION p5 VALUES LESS THAN (MAXVALUE));
ALTER TABLE e07_orders_p0 REORGANIZE PARTITION p1, p2 INTO (PARTITION p12 VALUES LESS THAN (200));

-- ③ 重命名分区（指导书 §1.7.1 标题有"重命名"，正文无示例）：Oracle 写法 → 预期 1064
ALTER TABLE e07_orders_p0 RENAME PARTITION p_4 TO p4;

-- ④ 交换分区（指导书 §1.7.3 列了 EXCHANGE 的前提条件）：先建一张结构相同的非分区空表
DROP TABLE IF EXISTS e07_orders_ex;
CREATE TABLE e07_orders_ex (
  o_orderkey integer, o_custkey integer, o_orderstatus char(1), o_totalprice decimal(15,2), o_orderdate date,
  o_orderpriority char(15), o_clerk char(15), o_shippriority integer, o_comment varchar(79), PRIMARY KEY (o_orderkey));
ALTER TABLE e07_orders_p0 EXCHANGE PARTITION p2 WITH TABLE e07_orders_ex;
ALTER TABLE e07_orders_p0 EXCHANGE PARTITION p2 WITH TABLE e07_orders_ex WITHOUT VALIDATION;
DROP TABLE e07_orders_ex;

-- ⑤ 其他 MySQL 分区维护语句（OB 是否接受）
ALTER TABLE e07_orders_p0 REMOVE PARTITIONING;
ALTER TABLE e07_orders_p0 REBUILD PARTITION p1;
ALTER TABLE e07_orders_p0 ANALYZE PARTITION p1;

-- ⑥ 不设 MAXVALUE 的代价：插入超出最后一个上界的数据 → 预期 1526（找不到分区）
INSERT INTO e07_orders_y VALUES (1200001, 10, 'O', 100.00, '2022-01-05', '5-LOW', 'Clerk#000000001', 0, 'p6 out of range');
-- 删除不存在的分区
ALTER TABLE e07_orders_y DROP PARTITION p2030;

-- 核对：两张表的分区与行数都没变
SELECT table_name, partition_name, partition_description FROM information_schema.PARTITIONS
 WHERE table_schema = DATABASE() AND table_name IN ('e07_orders_p0', 'e07_orders_y') ORDER BY table_name, partition_ordinal_position;
SELECT (SELECT COUNT(*) FROM e07_orders_p0) AS p0_rows, (SELECT COUNT(*) FROM e07_orders_y) AS y_rows;
