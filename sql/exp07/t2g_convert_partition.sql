SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T2.3 加做 · 改分区规则：把已有的非分区表直接改成分区表，再改一次分区方式（E22 ③：离线 DDL）。
-- 对象 e07_orders_conv（LIKE orders：主键 o_orderkey、无外键，E14），用完即删。
-- 这也是指导书 §1.7.3"数据转移"的另一种做法：不必新建分区表再 INSERT … SELECT，表名、索引、权限都不变。
SET ob_query_timeout = 600000000;
DROP TABLE IF EXISTS e07_orders_conv;
CREATE TABLE e07_orders_conv LIKE orders;
INSERT INTO e07_orders_conv SELECT * FROM orders;
SELECT table_name, create_options FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name = 'e07_orders_conv';
SELECT COUNT(*) AS partitions FROM information_schema.PARTITIONS
 WHERE table_schema = DATABASE() AND table_name = 'e07_orders_conv' AND partition_name IS NOT NULL;

-- ① 非分区表 → HASH(o_orderkey) 4 分区（分区键 o_orderkey 是主键，合法）
ALTER TABLE e07_orders_conv PARTITION BY HASH (o_orderkey) PARTITIONS 4;
SHOW CREATE TABLE e07_orders_conv;
SELECT 'p0' AS part, COUNT(*) AS n FROM e07_orders_conv PARTITION (p0) UNION ALL SELECT 'p1', COUNT(*) FROM e07_orders_conv PARTITION (p1)
UNION ALL SELECT 'p2', COUNT(*) FROM e07_orders_conv PARTITION (p2) UNION ALL SELECT 'p3', COUNT(*) FROM e07_orders_conv PARTITION (p3);

-- ② 已分区表 → 换一种分区方式：RANGE(o_orderkey) 按订单号每 30 万一段
ALTER TABLE e07_orders_conv PARTITION BY RANGE (o_orderkey) (
  PARTITION r1 VALUES LESS THAN (300001), PARTITION r2 VALUES LESS THAN (600001),
  PARTITION r3 VALUES LESS THAN (900001), PARTITION r4 VALUES LESS THAN (MAXVALUE));
SELECT partition_name, partition_method, partition_description FROM information_schema.PARTITIONS
 WHERE table_schema = DATABASE() AND table_name = 'e07_orders_conv' ORDER BY partition_ordinal_position;
SELECT 'r1' AS part, COUNT(*) AS n FROM e07_orders_conv PARTITION (r1) UNION ALL SELECT 'r2', COUNT(*) FROM e07_orders_conv PARTITION (r2)
UNION ALL SELECT 'r3', COUNT(*) FROM e07_orders_conv PARTITION (r3) UNION ALL SELECT 'r4', COUNT(*) FROM e07_orders_conv PARTITION (r4);

-- 两次重组后数据不变
SELECT COUNT(*) AS n, CAST(SUM(CRC32(CONCAT_WS('|', o_orderkey, o_custkey, o_orderstatus, o_totalprice, o_orderdate,
       o_orderpriority, o_clerk, o_shippriority, o_comment))) AS CHAR) AS crc FROM e07_orders_conv;
DROP TABLE e07_orders_conv;
