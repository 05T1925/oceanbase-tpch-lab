SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T3.2 · 唯一索引（run_sql.sh -f：含预期失败的建索引与插入）。对象 e07_orders。
-- 业务规则候选：
--   R1"一个客户一天只下一单"         → (o_custkey, o_orderdate)
--   R2"同一客户同一天由同一业务员只录一单"（防重复录入）→ (o_custkey, o_orderdate, o_clerk)
-- 先用 SQL 验证哪条在数据上真的成立——**必须在建唯一索引之前**做：建好以后，分组键含唯一键的查重会被优化器判为恒空（E10 / E17）。
SET ob_query_timeout = 600000000;

-- ① 建索引前验证（分组键不含主键 o_orderkey，优化器不会短路，计划是真正的分组）
SELECT COUNT(*) AS total, COUNT(DISTINCT o_custkey, o_orderdate) AS ndv_r1, COUNT(DISTINCT o_custkey, o_orderdate, o_clerk) AS ndv_r2 FROM e07_orders;
SELECT COUNT(*) AS dup_groups_r1, SUM(n) AS rows_in_dup_groups_r1, MAX(n) AS max_per_group
  FROM (SELECT o_custkey, o_orderdate, COUNT(*) AS n FROM e07_orders GROUP BY o_custkey, o_orderdate HAVING COUNT(*) > 1) t;
SELECT o_custkey, o_orderdate, COUNT(*) AS n, GROUP_CONCAT(o_orderkey ORDER BY o_orderkey) AS orderkeys, GROUP_CONCAT(o_clerk ORDER BY o_orderkey) AS clerks
  FROM e07_orders GROUP BY o_custkey, o_orderdate HAVING COUNT(*) > 1 ORDER BY o_custkey, o_orderdate LIMIT 5;
EXPLAIN SELECT o_custkey, o_orderdate, o_clerk, COUNT(*) FROM e07_orders GROUP BY o_custkey, o_orderdate, o_clerk HAVING COUNT(*) > 1;
SELECT o_custkey, o_orderdate, o_clerk, COUNT(*) FROM e07_orders GROUP BY o_custkey, o_orderdate, o_clerk HAVING COUNT(*) > 1;

-- ② R1 在数据上不成立：在有重复的列组合上建 UNIQUE → 预期失败
CREATE UNIQUE INDEX uk_e07_cust_date ON e07_orders (o_custkey, o_orderdate);
SHOW INDEX FROM e07_orders WHERE key_name = 'uk_e07_cust_date';

-- ③ R2 成立：建 UNIQUE 索引（记录耗时）
CREATE UNIQUE INDEX uk_e07_cust_date_clerk ON e07_orders (o_custkey, o_orderdate, o_clerk);
SHOW INDEX FROM e07_orders WHERE key_name = 'uk_e07_cust_date_clerk';

-- ④ 唯一索引的作用：再插入一张"同客户、同日、同业务员"的订单 → 预期 1062；换一个业务员则成功（随后删掉）
INSERT INTO e07_orders SELECT 1200001, o_custkey, o_orderstatus, o_totalprice, o_orderdate, o_orderpriority, o_clerk, o_shippriority, 'p6 dup'
  FROM e07_orders WHERE o_orderkey = 1;
INSERT INTO e07_orders SELECT 1200001, o_custkey, o_orderstatus, o_totalprice, o_orderdate, o_orderpriority, 'Clerk#000009999', o_shippriority, 'p6 ok'
  FROM e07_orders WHERE o_orderkey = 1;
DELETE FROM e07_orders WHERE o_orderkey = 1200001;
SELECT COUNT(*) AS total FROM e07_orders;

-- ⑤ 建好唯一索引后，同一条查重语句被优化器判为恒空（E10：计划只剩带 startup_filter 的扫描）——这就是要在建索引之前验证的原因
EXPLAIN SELECT o_custkey, o_orderdate, o_clerk, COUNT(*) FROM e07_orders GROUP BY o_custkey, o_orderdate, o_clerk HAVING COUNT(*) > 1;

-- ⑥ 唯一索引同时是查找路径：按 R2 的三个列点查
EXPLAIN SELECT * FROM e07_orders WHERE o_custkey = 10 AND o_orderdate = '2020-06-26' AND o_clerk = 'Clerk#000000001';
