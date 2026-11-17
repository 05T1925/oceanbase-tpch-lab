SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T2.2 · Hash / Key / List Columns / 组合分区。每张大副本计数后立即删除（同时存在的 e07_ 大副本 ≤ 4：此时有 e07_orders_y + 本文件的 1～2 张）。
SET ob_query_timeout = 600000000;

-- ① HASH(o_custkey) 8 分区：e07_orders_h
-- 业务理由：按客户查订单（"我的订单"）是最高频的 OLTP 访问；按客户哈希后同一客户的订单集中在一个分区，
--   客户之间的写入分散到 8 个分区，减少热点；分区间数据量均匀，便于负载均衡。主键须含 o_custkey（t2b ③ 1503）。
DROP TABLE IF EXISTS e07_orders_h;
CREATE TABLE e07_orders_h (
  o_orderkey INT NOT NULL, o_custkey INT NOT NULL, o_orderstatus CHAR(1) NOT NULL, o_totalprice DECIMAL(15,2) NOT NULL,
  o_orderdate DATE NOT NULL, o_orderpriority CHAR(15) NOT NULL, o_clerk CHAR(15) NOT NULL, o_shippriority INT NOT NULL,
  o_comment VARCHAR(79) NOT NULL,
  PRIMARY KEY (o_orderkey, o_custkey)
) PARTITION BY HASH (o_custkey) PARTITIONS 8;
INSERT INTO e07_orders_h SELECT * FROM orders;
SELECT partition_name, partition_method, partition_expression FROM information_schema.PARTITIONS
 WHERE table_schema = DATABASE() AND table_name = 'e07_orders_h' ORDER BY partition_ordinal_position;
SELECT 'p0' AS part, COUNT(*) AS n, COUNT(DISTINCT o_custkey) AS custs, MIN(o_custkey % 8) AS min_mod8, MAX(o_custkey % 8) AS max_mod8 FROM e07_orders_h PARTITION (p0)
UNION ALL SELECT 'p1', COUNT(*), COUNT(DISTINCT o_custkey), MIN(o_custkey % 8), MAX(o_custkey % 8) FROM e07_orders_h PARTITION (p1)
UNION ALL SELECT 'p2', COUNT(*), COUNT(DISTINCT o_custkey), MIN(o_custkey % 8), MAX(o_custkey % 8) FROM e07_orders_h PARTITION (p2)
UNION ALL SELECT 'p3', COUNT(*), COUNT(DISTINCT o_custkey), MIN(o_custkey % 8), MAX(o_custkey % 8) FROM e07_orders_h PARTITION (p3)
UNION ALL SELECT 'p4', COUNT(*), COUNT(DISTINCT o_custkey), MIN(o_custkey % 8), MAX(o_custkey % 8) FROM e07_orders_h PARTITION (p4)
UNION ALL SELECT 'p5', COUNT(*), COUNT(DISTINCT o_custkey), MIN(o_custkey % 8), MAX(o_custkey % 8) FROM e07_orders_h PARTITION (p5)
UNION ALL SELECT 'p6', COUNT(*), COUNT(DISTINCT o_custkey), MIN(o_custkey % 8), MAX(o_custkey % 8) FROM e07_orders_h PARTITION (p6)
UNION ALL SELECT 'p7', COUNT(*), COUNT(DISTINCT o_custkey), MIN(o_custkey % 8), MAX(o_custkey % 8) FROM e07_orders_h PARTITION (p7);
-- 参照：金表按 o_custkey % 8 计数
SELECT o_custkey % 8 AS mod8, COUNT(*) AS n FROM orders GROUP BY o_custkey % 8 ORDER BY mod8;
-- 客户 10 的 22 张订单在哪个分区（只应在一个分区）
SELECT 'p2' AS part, COUNT(*) AS cust10_orders FROM e07_orders_h PARTITION (p2) WHERE o_custkey = 10
UNION ALL SELECT 'all', COUNT(*) FROM e07_orders_h WHERE o_custkey = 10;
EXPLAIN SELECT * FROM e07_orders_h WHERE o_custkey = 10;
DROP TABLE e07_orders_h;

-- ② KEY 分区（指导书 §1.5.2.2）：不写分区列时按主键；分区列可以是非整型。只用 1000 行的小表验证
DROP TABLE IF EXISTS e07_key_probe;
CREATE TABLE e07_key_probe (o_orderkey INT NOT NULL, o_clerk CHAR(15) NOT NULL, PRIMARY KEY (o_orderkey)) PARTITION BY KEY () PARTITIONS 4;
SHOW CREATE TABLE e07_key_probe;
INSERT INTO e07_key_probe SELECT o_orderkey, o_clerk FROM orders WHERE o_orderkey <= 4000;
SELECT 'p0' AS part, COUNT(*) AS n FROM e07_key_probe PARTITION (p0) UNION ALL SELECT 'p1', COUNT(*) FROM e07_key_probe PARTITION (p1)
UNION ALL SELECT 'p2', COUNT(*) FROM e07_key_probe PARTITION (p2) UNION ALL SELECT 'p3', COUNT(*) FROM e07_key_probe PARTITION (p3);
DROP TABLE e07_key_probe;
CREATE TABLE e07_key_probe (o_orderkey INT NOT NULL, o_clerk CHAR(15) NOT NULL, PRIMARY KEY (o_orderkey, o_clerk)) PARTITION BY KEY (o_clerk) PARTITIONS 4;
INSERT INTO e07_key_probe SELECT o_orderkey, o_clerk FROM orders WHERE o_orderkey <= 4000;
SELECT 'p0' AS part, COUNT(*) AS n, COUNT(DISTINCT o_clerk) AS clerks FROM e07_key_probe PARTITION (p0)
UNION ALL SELECT 'p1', COUNT(*), COUNT(DISTINCT o_clerk) FROM e07_key_probe PARTITION (p1)
UNION ALL SELECT 'p2', COUNT(*), COUNT(DISTINCT o_clerk) FROM e07_key_probe PARTITION (p2)
UNION ALL SELECT 'p3', COUNT(*), COUNT(DISTINCT o_clerk) FROM e07_key_probe PARTITION (p3);
DROP TABLE e07_key_probe;

-- ③ LIST COLUMNS(o_orderpriority) 5 档：e07_orders_l（字符列必须用 LIST COLUMNS，t2b ③）
-- 业务理由：优先级是固定的 5 个枚举值；催单/加急处理只看 1-URGENT、2-HIGH，按优先级分区后这类查询只扫对应分区，
--   且可以对低优先级分区单独做归档。主键须含 o_orderpriority。
DROP TABLE IF EXISTS e07_orders_l;
CREATE TABLE e07_orders_l (
  o_orderkey INT NOT NULL, o_custkey INT NOT NULL, o_orderstatus CHAR(1) NOT NULL, o_totalprice DECIMAL(15,2) NOT NULL,
  o_orderdate DATE NOT NULL, o_orderpriority CHAR(15) NOT NULL, o_clerk CHAR(15) NOT NULL, o_shippriority INT NOT NULL,
  o_comment VARCHAR(79) NOT NULL,
  PRIMARY KEY (o_orderkey, o_orderpriority)
) PARTITION BY LIST COLUMNS (o_orderpriority) (
  PARTITION p_urgent VALUES IN ('1-URGENT'),
  PARTITION p_high   VALUES IN ('2-HIGH'),
  PARTITION p_medium VALUES IN ('3-MEDIUM'),
  PARTITION p_notspec VALUES IN ('4-NOT SPECIFIED'),
  PARTITION p_low    VALUES IN ('5-LOW')
);
INSERT INTO e07_orders_l SELECT * FROM orders;
SELECT partition_name, partition_method, partition_expression, partition_description FROM information_schema.PARTITIONS
 WHERE table_schema = DATABASE() AND table_name = 'e07_orders_l' ORDER BY partition_ordinal_position;
SELECT 'p_urgent' AS part, COUNT(*) AS n FROM e07_orders_l PARTITION (p_urgent)
UNION ALL SELECT 'p_high', COUNT(*) FROM e07_orders_l PARTITION (p_high)
UNION ALL SELECT 'p_medium', COUNT(*) FROM e07_orders_l PARTITION (p_medium)
UNION ALL SELECT 'p_notspec', COUNT(*) FROM e07_orders_l PARTITION (p_notspec)
UNION ALL SELECT 'p_low', COUNT(*) FROM e07_orders_l PARTITION (p_low);
SELECT o_orderpriority, COUNT(*) AS n FROM orders GROUP BY o_orderpriority ORDER BY o_orderpriority;
EXPLAIN SELECT COUNT(*) FROM e07_orders_l WHERE o_orderpriority IN ('1-URGENT', '2-HIGH') AND o_orderstatus = 'O';
DROP TABLE e07_orders_l;

-- ④ 组合分区：RANGE(YEAR(o_orderdate)) + SUBPARTITION BY HASH(o_custkey) 4（e07_orders_rh）
-- 业务理由：一级按年满足"按时间裁剪、整年归档"，二级按客户哈希把每年的数据再均匀打散，"某年某客户"的查询只落到 1 个子分区。
DROP TABLE IF EXISTS e07_orders_rh;
CREATE TABLE e07_orders_rh (
  o_orderkey INT NOT NULL, o_custkey INT NOT NULL, o_orderstatus CHAR(1) NOT NULL, o_totalprice DECIMAL(15,2) NOT NULL,
  o_orderdate DATE NOT NULL, o_orderpriority CHAR(15) NOT NULL, o_clerk CHAR(15) NOT NULL, o_shippriority INT NOT NULL,
  o_comment VARCHAR(79) NOT NULL,
  PRIMARY KEY (o_orderkey, o_orderdate, o_custkey)
) PARTITION BY RANGE (YEAR(o_orderdate)) SUBPARTITION BY HASH (o_custkey) SUBPARTITIONS 4 (
  PARTITION p2015 VALUES LESS THAN (2016), PARTITION p2016 VALUES LESS THAN (2017), PARTITION p2017 VALUES LESS THAN (2018),
  PARTITION p2018 VALUES LESS THAN (2019), PARTITION p2019 VALUES LESS THAN (2020), PARTITION p2020 VALUES LESS THAN (2021),
  PARTITION p2021 VALUES LESS THAN (2022)
);
INSERT INTO e07_orders_rh SELECT * FROM orders;
SELECT COUNT(*) AS subpartitions, COUNT(DISTINCT partition_name) AS partitions,
       GROUP_CONCAT(DISTINCT partition_method), GROUP_CONCAT(DISTINCT subpartition_method)
  FROM information_schema.PARTITIONS WHERE table_schema = DATABASE() AND table_name = 'e07_orders_rh';
SELECT partition_name, subpartition_name, subpartition_ordinal_position AS sub_pos, partition_description
  FROM information_schema.PARTITIONS WHERE table_schema = DATABASE() AND table_name = 'e07_orders_rh' AND partition_name IN ('p2015', 'p2019')
 ORDER BY partition_ordinal_position, subpartition_ordinal_position;
SELECT 'p2019sp0' AS subpart, COUNT(*) AS n FROM e07_orders_rh PARTITION (p2019sp0)
UNION ALL SELECT 'p2019sp1', COUNT(*) FROM e07_orders_rh PARTITION (p2019sp1)
UNION ALL SELECT 'p2019sp2', COUNT(*) FROM e07_orders_rh PARTITION (p2019sp2)
UNION ALL SELECT 'p2019sp3', COUNT(*) FROM e07_orders_rh PARTITION (p2019sp3)
UNION ALL SELECT 'p2019(一级)', COUNT(*) FROM e07_orders_rh PARTITION (p2019);
SELECT YEAR(o_orderdate) AS y, o_custkey % 4 AS mod4, COUNT(*) AS n FROM orders WHERE YEAR(o_orderdate) = 2019 GROUP BY 1, 2 ORDER BY 2;
EXPLAIN SELECT * FROM e07_orders_rh WHERE o_custkey = 10 AND o_orderdate >= '2020-01-01' AND o_orderdate < '2021-01-01';
SELECT COUNT(*) AS n, CAST(SUM(CRC32(CONCAT_WS('|', o_orderkey, o_custkey, o_orderstatus, o_totalprice, o_orderdate,
       o_orderpriority, o_clerk, o_shippriority, o_comment))) AS CHAR) AS crc FROM e07_orders_rh;
DROP TABLE e07_orders_rh;
SELECT table_name FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name LIKE 'e07%' ORDER BY table_name;
