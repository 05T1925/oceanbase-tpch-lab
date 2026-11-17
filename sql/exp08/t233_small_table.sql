SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · 2.3.3 索引对小表查询的作用（supplier，2000 行）。
-- 指导书：supplier_new = supplier 去掉主键（本章 e08_supplier，t0_copies.sql 已建）；比较 supplier（带主键）与 supplier_new（无索引）。
-- 本章再加一档：在 e08_supplier 上建 s_suppkey 二级索引并强制使用；查询分"取整列"（指导书原句）与"按主键点查"两类。
-- 要点：OB 的表按主键组织（索引组织表），主键表上"按主键查"是 TABLE GET，不需要另建索引；
--       无主键表是按隐藏主键 __pk_increment 组织的堆表，按 s_suppkey 查只能全表扫描或借助二级索引 + 回表。
-- 计时：sql/exp08/timing/t837_small_table.sql。
SET ob_query_timeout = 600000000;

SHOW INDEX FROM supplier;
SHOW INDEX FROM e08_supplier;
-- ① 指导书原句：取整列 s_suppkey
EXPLAIN SELECT s_suppkey FROM supplier;
EXPLAIN SELECT s_suppkey FROM e08_supplier;
-- ② 按主键点查（s_suppkey = 1002，取电话）
EXPLAIN SELECT s_phone FROM supplier WHERE s_suppkey = 1002;
EXPLAIN SELECT s_phone FROM e08_supplier WHERE s_suppkey = 1002;

-- ③ 在无主键副本上建 s_suppkey 二级索引
CREATE INDEX idx_e08_s_suppkey ON e08_supplier (s_suppkey);
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e08_supplier', cascade => TRUE);
SHOW INDEX FROM e08_supplier;
EXPLAIN SELECT s_suppkey FROM e08_supplier;
EXPLAIN EXTENDED SELECT /*+ INDEX(e08_supplier idx_e08_s_suppkey) */ s_suppkey FROM e08_supplier;
EXPLAIN SELECT s_phone FROM e08_supplier WHERE s_suppkey = 1002;
EXPLAIN EXTENDED SELECT /*+ FULL(e08_supplier) */ s_phone FROM e08_supplier WHERE s_suppkey = 1002;
-- 主键表上强制"全表扫描"：主键表本身就是按 s_suppkey 有序存放的，FULL 也是扫这棵树
EXPLAIN EXTENDED SELECT /*+ FULL(supplier) */ s_phone FROM supplier WHERE s_suppkey = 1002;

-- 结果等价
SELECT 'supplier' AS t, COUNT(*) AS n, SUM(s_suppkey) AS s FROM supplier
UNION ALL SELECT 'e08_supplier', COUNT(*), SUM(s_suppkey) FROM e08_supplier;
SELECT 'supplier' AS t, s_phone FROM supplier WHERE s_suppkey = 1002
UNION ALL SELECT 'e08_supplier', s_phone FROM e08_supplier WHERE s_suppkey = 1002;
-- 存储大小：小表只占少量宏块 / 微块
SELECT t.table_name, SUM(r.data_size) AS data_size, SUM(r.required_size) AS required_size
  FROM oceanbase.DBA_OB_TABLE_LOCATIONS t JOIN oceanbase.DBA_OB_TABLET_REPLICAS r ON r.tablet_id = t.tablet_id AND r.ls_id = t.ls_id
 WHERE t.database_name = DATABASE() AND t.table_name IN ('supplier', 'e08_supplier')
 GROUP BY t.table_name;
SELECT NOW() AS t233_end;
