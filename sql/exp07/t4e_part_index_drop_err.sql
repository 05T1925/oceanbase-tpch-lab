SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T4.7 · 分区表索引的删除（指导书 §2.6.2）+ 加做：带 GLOBAL 索引时删除整个年份分区（滚动窗口）后全局索引是否仍正确。
-- run_sql.sh -f。对象 e07_orders_y（本文件结束后它只剩主键，T6 收尾时删除）。
SET ob_query_timeout = 600000000;

-- ① 加做：滚动窗口——删除最旧的 2015 年分区。客户 10 有 5 张 2015 年订单（t4b ①），删除后应剩 17 张；
--    分别经 GLOBAL 索引、GLOBAL 唯一索引、全局分区索引、LOCAL 索引、全表扫描查询，结果必须一致
SELECT COUNT(*) AS rows_before, (SELECT COUNT(*) FROM e07_orders_y PARTITION (p2015)) AS p2015_rows FROM e07_orders_y;
ALTER TABLE e07_orders_y DROP PARTITION p2015;
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT /*+ INDEX(e07_orders_y idx_y_custkey_global) */ 'global' AS via, COUNT(o_comment) AS cust10 FROM e07_orders_y WHERE o_custkey = 10;
SELECT /*+ INDEX(e07_orders_y idx_y_custkey_gp) */ 'global_hash4' AS via, COUNT(o_comment) AS cust10 FROM e07_orders_y WHERE o_custkey = 10;
SELECT /*+ INDEX(e07_orders_y idx_y_custkey_local) */ 'local' AS via, COUNT(o_comment) AS cust10 FROM e07_orders_y WHERE o_custkey = 10;
SELECT /*+ FULL(e07_orders_y) */ 'full' AS via, COUNT(o_comment) AS cust10 FROM e07_orders_y WHERE o_custkey = 10;
EXPLAIN SELECT /*+ INDEX(e07_orders_y idx_y_custkey_global) */ COUNT(o_comment) FROM e07_orders_y WHERE o_custkey = 10;
-- GLOBAL 唯一索引：被删分区里的订单号可以重新插入（索引里对应的项已随分区删除）
SELECT /*+ INDEX(e07_orders_y uk_y_orderkey) */ COUNT(*) AS orderkeys_2015_left FROM e07_orders_y WHERE o_orderkey IN (SELECT o_orderkey FROM orders WHERE o_orderdate < '2016-01-01');
SELECT COUNT(*) AS rows_after FROM e07_orders_y;
SELECT index_name, status FROM oceanbase.DBA_INDEXES WHERE owner = DATABASE() AND table_name = 'e07_orders_y' ORDER BY index_name;

-- ② 指导书 §2.6.2：drop index global_index_custkey;（MySQL 模式缺 ON 表名）→ 预期 1064
DROP INDEX idx_y_custkey_global;
-- 正确写法（"要删除索引只能删除整个索引"——LOCAL 索引的 7 个分区一起删除）
DROP INDEX idx_y_custkey_global ON e07_orders_y;
DROP INDEX idx_y_custkey_local ON e07_orders_y;
DROP INDEX idx_y_custkey_gp ON e07_orders_y;
ALTER TABLE e07_orders_y DROP INDEX idx_y_totalprice_local;
DROP INDEX idx_y_status ON e07_orders_y;
DROP INDEX uk_y_orderkey ON e07_orders_y;
DROP INDEX uk_y_cust_date_clerk ON e07_orders_y;
-- 只删 LOCAL 索引的某一个分区 → 预期报错（没有这种语法）
ALTER TABLE e07_orders_y DROP INDEX idx_y_status PARTITION (p2016);
SHOW INDEX FROM e07_orders_y;
SELECT COUNT(*) AS index_tablets_left FROM oceanbase.DBA_OB_TABLE_LOCATIONS
 WHERE database_name = DATABASE() AND index_name IS NOT NULL
   AND data_table_id = (SELECT MIN(table_id) FROM oceanbase.DBA_OB_TABLE_LOCATIONS WHERE database_name = DATABASE() AND table_name = 'e07_orders_y');
