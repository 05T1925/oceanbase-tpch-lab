SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T2.2 · 分区键与主键、分区表达式类型的报错链（run_sql.sh -f）。只建空表，失败的语句不留对象；成功建出的表在末尾删除。
-- 正确的建法见 t2c_range_year.sql / t2d_hash_list.sql。

-- ① 先故意犯错：主键只有 o_orderkey，按年份分区 → 预期 1503（分区键必须包含在主键中，D8）
CREATE TABLE e07_orders_y_bad (
  o_orderkey INT NOT NULL, o_custkey INT NOT NULL, o_orderstatus CHAR(1) NOT NULL, o_totalprice DECIMAL(15,2) NOT NULL,
  o_orderdate DATE NOT NULL, o_orderpriority CHAR(15) NOT NULL, o_clerk CHAR(15) NOT NULL, o_shippriority INT NOT NULL,
  o_comment VARCHAR(79) NOT NULL,
  PRIMARY KEY (o_orderkey)
) PARTITION BY RANGE (YEAR(o_orderdate)) (
  PARTITION p2015 VALUES LESS THAN (2016), PARTITION p2016 VALUES LESS THAN (2017)
);
-- 同样的错误换成 RANGE COLUMNS
CREATE TABLE e07_orders_y_bad (
  o_orderkey INT NOT NULL, o_orderdate DATE NOT NULL, PRIMARY KEY (o_orderkey)
) PARTITION BY RANGE COLUMNS (o_orderdate) (
  PARTITION p2015 VALUES LESS THAN ('2016-01-01'), PARTITION p2016 VALUES LESS THAN ('2017-01-01')
);

-- ② 修正主键为 (o_orderkey, o_orderdate) 后，若把 DATE 列直接写进 RANGE(…) → 预期 1659（RANGE 表达式须为整型，D9）
CREATE TABLE e07_orders_y_bad (
  o_orderkey INT NOT NULL, o_orderdate DATE NOT NULL, PRIMARY KEY (o_orderkey, o_orderdate)
) PARTITION BY RANGE (o_orderdate) (
  PARTITION p2015 VALUES LESS THAN ('2016-01-01'), PARTITION p2016 VALUES LESS THAN ('2017-01-01')
);
-- 整型表达式 + 日期字面量做边界
CREATE TABLE e07_orders_y_bad (
  o_orderkey INT NOT NULL, o_orderdate DATE NOT NULL, PRIMARY KEY (o_orderkey, o_orderdate)
) PARTITION BY RANGE (YEAR(o_orderdate)) (
  PARTITION p2015 VALUES LESS THAN ('2016-01-01')
);
-- 边界不递增 → 预期报错
CREATE TABLE e07_orders_y_bad (
  o_orderkey INT NOT NULL, o_orderdate DATE NOT NULL, PRIMARY KEY (o_orderkey, o_orderdate)
) PARTITION BY RANGE (YEAR(o_orderdate)) (
  PARTITION p2016 VALUES LESS THAN (2017), PARTITION p2015 VALUES LESS THAN (2016)
);
-- 对照：主键已含 o_orderdate 时，RANGE(YEAR(…)) 与 RANGE COLUMNS(…) 都能建（这里建空表即删，正式表见 t2c）
CREATE TABLE e07_orders_y_ok1 (
  o_orderkey INT NOT NULL, o_orderdate DATE NOT NULL, PRIMARY KEY (o_orderkey, o_orderdate)
) PARTITION BY RANGE (YEAR(o_orderdate)) (PARTITION p2015 VALUES LESS THAN (2016), PARTITION p2016 VALUES LESS THAN (2017));
CREATE TABLE e07_orders_y_ok2 (
  o_orderkey INT NOT NULL, o_orderdate DATE NOT NULL, PRIMARY KEY (o_orderkey, o_orderdate)
) PARTITION BY RANGE COLUMNS (o_orderdate) (PARTITION p2015 VALUES LESS THAN ('2016-01-01'), PARTITION p2016 VALUES LESS THAN ('2017-01-01'));

-- ③ HASH / LIST 的同类错误
-- HASH(o_custkey) 而主键只有 o_orderkey → 1503
CREATE TABLE e07_orders_h_bad (o_orderkey INT NOT NULL, o_custkey INT NOT NULL, PRIMARY KEY (o_orderkey))
  PARTITION BY HASH (o_custkey) PARTITIONS 8;
-- HASH 表达式不是整型 → 报错
CREATE TABLE e07_orders_h_bad (o_orderkey INT NOT NULL, o_orderdate DATE NOT NULL, PRIMARY KEY (o_orderkey, o_orderdate))
  PARTITION BY HASH (o_orderdate) PARTITIONS 8;
-- 字符列用 LIST（不带 COLUMNS）→ 报错（指导书 §1.5.3：LIST 只支持整型，字符型要用 LIST COLUMNS）
CREATE TABLE e07_orders_l_bad (o_orderkey INT NOT NULL, o_orderpriority CHAR(15) NOT NULL, PRIMARY KEY (o_orderkey, o_orderpriority))
  PARTITION BY LIST (o_orderpriority) (PARTITION p1 VALUES IN ('1-URGENT'), PARTITION p2 VALUES IN ('2-HIGH'));
-- LIST COLUMNS 而主键只有 o_orderkey → 1503
CREATE TABLE e07_orders_l_bad (o_orderkey INT NOT NULL, o_orderpriority CHAR(15) NOT NULL, PRIMARY KEY (o_orderkey))
  PARTITION BY LIST COLUMNS (o_orderpriority) (PARTITION p1 VALUES IN ('1-URGENT'), PARTITION p2 VALUES IN ('2-HIGH'));
-- KEY 分区可以用非整型列（指导书 §1.5.2.2），但同样必须是主键的一部分 → 1503
CREATE TABLE e07_orders_k_bad (o_orderkey INT NOT NULL, o_clerk CHAR(15) NOT NULL, PRIMARY KEY (o_orderkey))
  PARTITION BY KEY (o_clerk) PARTITIONS 4;

-- ④ 无显式主键的表可以按任意列分区（隐藏主键，E22 ②）
CREATE TABLE e07_orders_nopk (o_orderkey INT NOT NULL, o_custkey INT NOT NULL, o_orderdate DATE NOT NULL)
  PARTITION BY HASH (o_custkey) PARTITIONS 4;
SHOW CREATE TABLE e07_orders_nopk;

-- 收尾：删除本文件建出的空表，核对没有 *_bad 表残留
DROP TABLE IF EXISTS e07_orders_y_ok1, e07_orders_y_ok2, e07_orders_nopk;
SELECT table_name FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name LIKE 'e07%' ORDER BY table_name;
