SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T4.1 / T4.2 · 分区表上建索引（指导书 06-2 §2.3～2.4、§2.6.1）。对象 e07_orders_y（RANGE(YEAR(o_orderdate)) 7 个分区，300000 行）。
-- 指导书在 partition_orders_0（按订单号 100/200/300/MAXVALUE 分区）上建 global_index_custkey / local_index_totalprice；
-- 本章换成按年分区表（有意义的分区键，见 t2c），索引名 idx_y_*。
SET ob_query_timeout = 600000000;

-- ① 不写 LOCAL / GLOBAL（指导书 §2.4.1：分区表上默认建局部索引）
CREATE INDEX idx_y_status ON e07_orders_y (o_orderstatus);
-- ② LOCAL 索引（指导书 §2.6.1 步骤 3 的写法）
CREATE INDEX idx_y_totalprice_local ON e07_orders_y (o_totalprice) LOCAL;
-- ③ GLOBAL 索引（指导书 §2.6.1 步骤 2 的写法）：不带分区键的"按客户查订单"
CREATE INDEX idx_y_custkey_global ON e07_orders_y (o_custkey) GLOBAL;
-- ④ 同一列再建一个 LOCAL 索引，供 T4.3 用 Hint 对照
CREATE INDEX idx_y_custkey_local ON e07_orders_y (o_custkey) LOCAL;
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e07_orders_y');

-- ⑤ SHOW CREATE TABLE：每个索引后面标出 LOCAL / GLOBAL（①没写关键字，显示为 LOCAL）
SHOW CREATE TABLE e07_orders_y;
SHOW INDEX FROM e07_orders_y;
-- Oracle 兼容视图里的分区索引信息：LOCALITY = LOCAL 的索引按表的分区方式分区（7 个分区）；GLOBAL 非分区索引不在此视图中
SELECT index_name, table_name, partitioning_type, partition_count, locality, alignment
  FROM oceanbase.DBA_PART_INDEXES WHERE owner = DATABASE() AND table_name = 'e07_orders_y' ORDER BY index_name;
SELECT index_name, COUNT(*) AS index_partitions, GROUP_CONCAT(partition_name ORDER BY partition_position) AS parts
  FROM oceanbase.DBA_IND_PARTITIONS WHERE index_owner = DATABASE() AND table_name = 'e07_orders_y' GROUP BY index_name ORDER BY index_name;
-- 统计信息（表与分区）：此时 information_schema.PARTITIONS.TABLE_ROWS 也有值了（E22 ⑦：未收集时为 NULL）
SELECT table_name, partition_name, object_type, num_rows, last_analyzed FROM oceanbase.DBA_TAB_STATISTICS
 WHERE owner = DATABASE() AND table_name = 'e07_orders_y' ORDER BY partition_position;
SELECT partition_name, table_rows FROM information_schema.PARTITIONS WHERE table_schema = DATABASE() AND table_name = 'e07_orders_y' ORDER BY partition_ordinal_position;
