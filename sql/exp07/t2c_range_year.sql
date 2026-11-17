SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T2.2 · Range 分区：按订单年份（RANGE(YEAR(o_orderdate))，正式表 e07_orders_y，后续 T2.4 裁剪、T4 分区索引都用它）
-- 业务理由：订单按时间增长；查询、统计、归档、清理几乎都按年份/月份进行；按年分区后，
--   ①"某年的订单"只扫一个分区（分区裁剪）；②过期年份可整分区 TRUNCATE / DROP（不用大批量 DELETE）；③新年份 ADD PARTITION 只改元数据。
-- 主键必须包含分区键（t2b ①：只用 o_orderkey 报 1503）→ 主键改为 (o_orderkey, o_orderdate)；订单号本身的全局唯一性在 T4 用 GLOBAL UNIQUE 索引保证。
-- 不设 MAXVALUE 分区：新年份到来前用 ADD PARTITION 追加（t2f）；越界数据直接报错（t2e），而不是悄悄堆进一个兜底分区。
-- 另一种写法 RANGE COLUMNS(o_orderdate) 建一张小表 e07_orders_yc 留证（只放 500 行，用于核对路由与 T2.4 的裁剪计划对照）。
-- 预期（基线 §1）：2015～2021 = 45398 / 45124 / 45824 / 45841 / 45373 / 45393 / 27047；2019 年总额 6474394098.79。
SET ob_query_timeout = 600000000;
DROP TABLE IF EXISTS e07_orders_y;
CREATE TABLE e07_orders_y (
  o_orderkey INT NOT NULL, o_custkey INT NOT NULL, o_orderstatus CHAR(1) NOT NULL, o_totalprice DECIMAL(15,2) NOT NULL,
  o_orderdate DATE NOT NULL, o_orderpriority CHAR(15) NOT NULL, o_clerk CHAR(15) NOT NULL, o_shippriority INT NOT NULL,
  o_comment VARCHAR(79) NOT NULL,
  PRIMARY KEY (o_orderkey, o_orderdate)
) PARTITION BY RANGE (YEAR(o_orderdate)) (
  PARTITION p2015 VALUES LESS THAN (2016),
  PARTITION p2016 VALUES LESS THAN (2017),
  PARTITION p2017 VALUES LESS THAN (2018),
  PARTITION p2018 VALUES LESS THAN (2019),
  PARTITION p2019 VALUES LESS THAN (2020),
  PARTITION p2020 VALUES LESS THAN (2021),
  PARTITION p2021 VALUES LESS THAN (2022)
);
INSERT INTO e07_orders_y SELECT * FROM orders;
SHOW CREATE TABLE e07_orders_y;

-- 各分区：边界（information_schema.PARTITIONS）与 PARTITION 子句计数
SELECT partition_name, partition_ordinal_position AS pos, partition_method, partition_expression, partition_description, table_rows
  FROM information_schema.PARTITIONS WHERE table_schema = DATABASE() AND table_name = 'e07_orders_y' ORDER BY pos;
SELECT 'p2015' AS part, COUNT(*) AS n, MIN(o_orderdate) AS first_day, MAX(o_orderdate) AS last_day FROM e07_orders_y PARTITION (p2015)
UNION ALL SELECT 'p2016', COUNT(*), MIN(o_orderdate), MAX(o_orderdate) FROM e07_orders_y PARTITION (p2016)
UNION ALL SELECT 'p2017', COUNT(*), MIN(o_orderdate), MAX(o_orderdate) FROM e07_orders_y PARTITION (p2017)
UNION ALL SELECT 'p2018', COUNT(*), MIN(o_orderdate), MAX(o_orderdate) FROM e07_orders_y PARTITION (p2018)
UNION ALL SELECT 'p2019', COUNT(*), MIN(o_orderdate), MAX(o_orderdate) FROM e07_orders_y PARTITION (p2019)
UNION ALL SELECT 'p2020', COUNT(*), MIN(o_orderdate), MAX(o_orderdate) FROM e07_orders_y PARTITION (p2020)
UNION ALL SELECT 'p2021', COUNT(*), MIN(o_orderdate), MAX(o_orderdate) FROM e07_orders_y PARTITION (p2021);
-- 与金表按年计数对照（应逐年相等）
SELECT YEAR(o_orderdate) AS y, COUNT(*) AS n FROM orders GROUP BY YEAR(o_orderdate) ORDER BY y;
-- 按分区查询：2019 年订单总额（预期 6474394098.79）
SELECT COUNT(*) AS n_2019, SUM(o_totalprice) AS total_2019 FROM e07_orders_y PARTITION (p2019);
-- 整表与金表逐行一致
SELECT COUNT(*) AS n, CAST(SUM(CRC32(CONCAT_WS('|', o_orderkey, o_custkey, o_orderstatus, o_totalprice, o_orderdate,
       o_orderpriority, o_clerk, o_shippriority, o_comment))) AS CHAR) AS crc FROM e07_orders_y;

-- RANGE COLUMNS(o_orderdate) 写法：边界直接写日期，无需转换函数
DROP TABLE IF EXISTS e07_orders_yc;
CREATE TABLE e07_orders_yc (
  o_orderkey INT NOT NULL, o_custkey INT NOT NULL, o_orderstatus CHAR(1) NOT NULL, o_totalprice DECIMAL(15,2) NOT NULL,
  o_orderdate DATE NOT NULL, o_orderpriority CHAR(15) NOT NULL, o_clerk CHAR(15) NOT NULL, o_shippriority INT NOT NULL,
  o_comment VARCHAR(79) NOT NULL,
  PRIMARY KEY (o_orderkey, o_orderdate)
) PARTITION BY RANGE COLUMNS (o_orderdate) (
  PARTITION p2015 VALUES LESS THAN ('2016-01-01'),
  PARTITION p2016 VALUES LESS THAN ('2017-01-01'),
  PARTITION p2017 VALUES LESS THAN ('2018-01-01'),
  PARTITION p2018 VALUES LESS THAN ('2019-01-01'),
  PARTITION p2019 VALUES LESS THAN ('2020-01-01'),
  PARTITION p2020 VALUES LESS THAN ('2021-01-01'),
  PARTITION p2021 VALUES LESS THAN ('2022-01-01')
);
INSERT INTO e07_orders_yc SELECT * FROM orders WHERE o_orderkey <= 2000;
SELECT partition_name, partition_method, partition_expression, partition_description
  FROM information_schema.PARTITIONS WHERE table_schema = DATABASE() AND table_name = 'e07_orders_yc' ORDER BY partition_ordinal_position;
SELECT 'p2015' AS part, COUNT(*) AS n FROM e07_orders_yc PARTITION (p2015)
UNION ALL SELECT 'p2016', COUNT(*) FROM e07_orders_yc PARTITION (p2016)
UNION ALL SELECT 'p2017', COUNT(*) FROM e07_orders_yc PARTITION (p2017)
UNION ALL SELECT 'p2018', COUNT(*) FROM e07_orders_yc PARTITION (p2018)
UNION ALL SELECT 'p2019', COUNT(*) FROM e07_orders_yc PARTITION (p2019)
UNION ALL SELECT 'p2020', COUNT(*) FROM e07_orders_yc PARTITION (p2020)
UNION ALL SELECT 'p2021', COUNT(*) FROM e07_orders_yc PARTITION (p2021);
SELECT YEAR(o_orderdate) AS y, COUNT(*) AS n FROM orders WHERE o_orderkey <= 2000 GROUP BY YEAR(o_orderdate) ORDER BY y;

-- 指导书 §1.6.1"MAXVALUE … 也包含空值"的核对：分区键可空的小表（无主键），NULL 落在哪个分区？
DROP TABLE IF EXISTS e07_null_probe;
CREATE TABLE e07_null_probe (k INT NULL, v VARCHAR(10))
  PARTITION BY RANGE (k) (PARTITION p1 VALUES LESS THAN (100), PARTITION p2 VALUES LESS THAN (200), PARTITION pmax VALUES LESS THAN (MAXVALUE));
INSERT INTO e07_null_probe VALUES (NULL, 'null'), (50, '50'), (150, '150'), (99999, 'big');
SELECT 'p1' AS part, GROUP_CONCAT(v ORDER BY v) AS rows_in FROM e07_null_probe PARTITION (p1)
UNION ALL SELECT 'p2', GROUP_CONCAT(v ORDER BY v) FROM e07_null_probe PARTITION (p2)
UNION ALL SELECT 'pmax', GROUP_CONCAT(v ORDER BY v) FROM e07_null_probe PARTITION (pmax);
DROP TABLE e07_null_probe;
