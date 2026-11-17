-- 第 3 章 · 查询 22：{订单 key, 零件 key, 供应商 key, 流水号} 是否组成超键 —— 指导书 03 §2.3.8
--   判定：按这组属性分组，若不存在 COUNT(*) > 1 的组，则在当前数据上它们唯一标识每个元组（超键）
-- 运行：bash scripts/run_sql.sh sql/exp03/q22_superkey.sql（SQL 标准 UNIQUE 谓词的探针见 q22_err.sql）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- ① 指导书判定语句（预期 Empty set）
SELECT l_orderkey, l_partkey, l_suppkey, l_linenumber FROM lineitem
 GROUP BY l_orderkey, l_partkey, l_suppkey, l_linenumber HAVING COUNT(*) > 1;

-- ② 同一判定的计数形式：总行数 = 不同组合数 ⇔ 无重复
SELECT COUNT(*) AS total_rows,
       (SELECT COUNT(*) FROM (SELECT 1 FROM lineitem GROUP BY l_orderkey, l_partkey, l_suppkey, l_linenumber) g) AS distinct_4cols
  FROM lineitem;

-- ③ 更强的结论：{l_orderkey, l_linenumber} 本身就是主键（已有 PRIMARY KEY 约束）→ 它的任何超集都是超键
SELECT COUNT(*) AS dup_groups_orderkey_linenumber FROM (
  SELECT 1 FROM lineitem GROUP BY l_orderkey, l_linenumber HAVING COUNT(*) > 1) d;
SELECT constraint_name, GROUP_CONCAT(column_name ORDER BY ordinal_position) AS pk_columns
  FROM information_schema.KEY_COLUMN_USAGE
 WHERE table_schema = DATABASE() AND table_name = 'lineitem' AND constraint_name = 'PRIMARY'
 GROUP BY constraint_name;
--    {orderkey, linenumber} 的真子集都不唯一 → 它是极小的超键，即候选键
SELECT (SELECT COUNT(*) FROM (SELECT 1 FROM lineitem GROUP BY l_orderkey   HAVING COUNT(*) > 1) a) AS dup_groups_orderkey,
       (SELECT COUNT(*) FROM (SELECT 1 FROM lineitem GROUP BY l_linenumber HAVING COUNT(*) > 1) b) AS dup_groups_linenumber;

-- ④ 讨论：{l_orderkey, l_partkey}、{l_orderkey, l_suppkey} 在当前数据上是否也唯一
SELECT (SELECT COUNT(*) FROM (SELECT 1 FROM lineitem GROUP BY l_orderkey, l_partkey HAVING COUNT(*) > 1) a) AS dup_groups_orderkey_partkey,
       (SELECT COUNT(*) FROM (SELECT 1 FROM lineitem GROUP BY l_orderkey, l_suppkey HAVING COUNT(*) > 1) b) AS dup_groups_orderkey_suppkey;
SELECT l_orderkey, l_linenumber, l_partkey, l_suppkey FROM lineitem
 WHERE (l_orderkey, l_suppkey) IN (SELECT l_orderkey, l_suppkey FROM lineitem GROUP BY l_orderkey, l_suppkey HAVING COUNT(*) > 1)
 ORDER BY l_orderkey, l_linenumber LIMIT 20;

-- ⑥ ① 只用了几毫秒：看计划——分组列包含主键 (l_orderkey, l_linenumber)，优化器据此推出"每组恰 1 行、HAVING COUNT(*)>1 恒假"，
--    不读数据直接返回空集（与基线 §9 E3"外键消除反连接"同类：约束被用来改写查询）
EXPLAIN SELECT l_orderkey, l_partkey, l_suppkey, l_linenumber FROM lineitem
 GROUP BY l_orderkey, l_partkey, l_suppkey, l_linenumber HAVING COUNT(*) > 1;
--    数据核验（只为验证数据、不作主答案）：分组键写成 col + 0，优化器无法套用主键，必须真正分组计数
EXPLAIN SELECT l_orderkey + 0, l_partkey, l_suppkey, l_linenumber + 0 FROM lineitem
 GROUP BY l_orderkey + 0, l_partkey, l_suppkey, l_linenumber + 0 HAVING COUNT(*) > 1;
SELECT COUNT(*) AS dup_groups_4cols_forced FROM (
  SELECT 1 FROM lineitem GROUP BY l_orderkey + 0, l_partkey, l_suppkey, l_linenumber + 0 HAVING COUNT(*) > 1) d;
SELECT COUNT(*) AS dup_groups_orderkey_linenumber_forced FROM (
  SELECT 1 FROM lineitem GROUP BY l_orderkey + 0, l_linenumber + 0 HAVING COUNT(*) > 1) d;

-- ⑤ SQL 标准的 UNIQUE(子查询) 谓词在 MySQL/OB 中不可用（见 q22_err.sql），等价改写：NOT EXISTS + GROUP BY … HAVING COUNT(*) > 1
SELECT CASE WHEN NOT EXISTS (
         SELECT 1 FROM lineitem GROUP BY l_orderkey, l_partkey, l_suppkey, l_linenumber HAVING COUNT(*) > 1)
       THEN 'unique: is superkey' ELSE 'not unique' END AS unique_test_4cols;
