SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T4.4 / T4.5 · 分区表上的唯一索引与全局分区索引（run_sql.sh -f）。对象 e07_orders_y。
-- 问题：按年分区迫使主键变成 (o_orderkey, o_orderdate)（t2b ①），于是"订单号全局唯一"不再由主键保证——
--       同一个订单号换个日期就能插进另一个分区。要恢复这条业务约束，只能用不含分区键的 UNIQUE 索引。
SET ob_query_timeout = 600000000;

-- ① 现状：订单号 1（2019-01-02，p2019）再以 2021-12-31 插入一次 → 主键 (o_orderkey, o_orderdate) 不冲突，插入成功
INSERT INTO e07_orders_y SELECT o_orderkey, o_custkey, o_orderstatus, o_totalprice, '2021-12-31', o_orderpriority, o_clerk, o_shippriority, 'p6 same orderkey'
  FROM e07_orders_y WHERE o_orderkey = 1;
SELECT o_orderkey, o_orderdate, o_comment FROM e07_orders_y WHERE o_orderkey = 1 ORDER BY o_orderdate;
DELETE FROM e07_orders_y WHERE o_orderkey = 1 AND o_orderdate = '2021-12-31';

-- ② 不含分区键的 UNIQUE 索引：写 LOCAL 或不写 → 预期 1503（局部索引只能保证分区内唯一）
CREATE UNIQUE INDEX uk_y_orderkey ON e07_orders_y (o_orderkey) LOCAL;
CREATE UNIQUE INDEX uk_y_orderkey ON e07_orders_y (o_orderkey);
-- 写 GLOBAL → 成功（记录耗时）
CREATE UNIQUE INDEX uk_y_orderkey ON e07_orders_y (o_orderkey) GLOBAL;
-- 再插一次 → 预期 1062（GLOBAL 唯一索引跨分区查重）
INSERT INTO e07_orders_y SELECT o_orderkey, o_custkey, o_orderstatus, o_totalprice, '2021-12-31', o_orderpriority, o_clerk, o_shippriority, 'p6 same orderkey'
  FROM e07_orders_y WHERE o_orderkey = 1;

-- ③ 含分区键的 UNIQUE 索引可以是 LOCAL：t3c 的业务规则 R2 (o_custkey, o_orderdate, o_clerk) 含 o_orderdate
CREATE UNIQUE INDEX uk_y_cust_date_clerk ON e07_orders_y (o_custkey, o_orderdate, o_clerk) LOCAL;
SHOW CREATE TABLE e07_orders_y;

-- ④ 全局分区索引（指导书 §2.4"全局分区索引"）：o_custkey 上的 GLOBAL 索引按 HASH(o_custkey) 再分 4 个分区（记录耗时）
CREATE INDEX idx_y_custkey_gp ON e07_orders_y (o_custkey) GLOBAL PARTITION BY HASH (o_custkey) PARTITIONS 4;
-- 全局分区索引的分区键必须是索引列的前缀：用非索引列做分区键 → 预期报错
CREATE INDEX idx_y_custkey_bad ON e07_orders_y (o_custkey) GLOBAL PARTITION BY HASH (o_orderkey) PARTITIONS 4;
SELECT index_name, partitioning_type, partition_count, locality, alignment
  FROM oceanbase.DBA_PART_INDEXES WHERE owner = DATABASE() AND table_name = 'e07_orders_y' ORDER BY index_name;
ALTER SYSTEM FLUSH PLAN CACHE;
EXPLAIN SELECT /*+ INDEX(e07_orders_y idx_y_custkey_gp) */ * FROM e07_orders_y WHERE o_custkey = 10;
SELECT COUNT(*) AS cust10 FROM e07_orders_y WHERE o_custkey = 10;
