SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T3（支持情况表）· 主键的删除与重建（D5：离线 DDL，会重组数据；E22 ⑥ 两行小表也要 3.1 s）。run_sql.sh -f。
-- OB 的表按主键组织（主键即聚集索引）；删除主键后表改用隐藏主键，按 o_orderkey 点查退化为全表扫描。对象 e07_orders（30 万行）。
SET ob_query_timeout = 600000000;
EXPLAIN SELECT * FROM e07_orders WHERE o_orderkey = 10;

-- ① 删除主键（记录耗时）
ALTER TABLE e07_orders DROP PRIMARY KEY;
SHOW CREATE TABLE e07_orders;
EXPLAIN SELECT * FROM e07_orders WHERE o_orderkey = 10;
-- 无主键后可以插入重复的订单号
INSERT INTO e07_orders SELECT * FROM e07_orders WHERE o_orderkey = 1;
SELECT o_orderkey, COUNT(*) AS n FROM e07_orders WHERE o_orderkey = 1 GROUP BY o_orderkey;

-- ② 存在重复值时重建主键 → 预期 1062（加主键会校验存量数据，ENV §7）
ALTER TABLE e07_orders ADD PRIMARY KEY (o_orderkey);
-- 去掉重复行（无主键时用 LIMIT 删一行）后重建（记录耗时）
DELETE FROM e07_orders WHERE o_orderkey = 1 LIMIT 1;
ALTER TABLE e07_orders ADD PRIMARY KEY (o_orderkey);
SHOW CREATE TABLE e07_orders;
EXPLAIN SELECT * FROM e07_orders WHERE o_orderkey = 10;
-- 数据与金表逐行一致
SELECT COUNT(*) AS n, CAST(SUM(CRC32(CONCAT_WS('|', o_orderkey, o_custkey, o_orderstatus, o_totalprice, o_orderdate,
       o_orderpriority, o_clerk, o_shippriority, o_comment))) AS CHAR) AS crc FROM e07_orders;
