SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 8 章 · T0-3 / 2.1 "有无统计信息"对照：在副本 e08_customer ⋈ e08_nation 上做，金表不动。
-- 步骤：建副本（LIKE + INSERT，E14：LIKE 复制主键、不复制外键）→ 确认副本无统计信息 → EXPLAIN（估行）
--       → 执行（真实 5496 行）→ GATHER_TABLE_STATS → 再 EXPLAIN → 再执行。
-- 预探结论 3：索引列（主键）范围条件的估行不依赖统计信息；差别出在非索引列过滤、连接基数、NDV 上。
SET ob_query_timeout = 600000000;

DROP TABLE IF EXISTS e08_customer;
DROP TABLE IF EXISTS e08_nation;
CREATE TABLE e08_nation LIKE nation;
CREATE TABLE e08_customer LIKE customer;
INSERT INTO e08_nation SELECT * FROM nation;
INSERT INTO e08_customer SELECT * FROM customer;
-- 副本与金表逐行一致（行数 + 整行 CRC 和）
SELECT 'nation' AS t,
       (SELECT COUNT(*) FROM nation) AS gold_rows, (SELECT COUNT(*) FROM e08_nation) AS copy_rows,
       (SELECT SUM(CRC32(CONCAT_WS('|', n_nationkey, n_name, n_regionkey, n_comment))) FROM nation) AS gold_crc,
       (SELECT SUM(CRC32(CONCAT_WS('|', n_nationkey, n_name, n_regionkey, n_comment))) FROM e08_nation) AS copy_crc
UNION ALL
SELECT 'customer',
       (SELECT COUNT(*) FROM customer), (SELECT COUNT(*) FROM e08_customer),
       (SELECT SUM(CRC32(CONCAT_WS('|', c_custkey, c_name, c_address, c_nationkey, c_phone, c_acctbal, c_mktsegment, c_comment))) FROM customer),
       (SELECT SUM(CRC32(CONCAT_WS('|', c_custkey, c_name, c_address, c_nationkey, c_phone, c_acctbal, c_mktsegment, c_comment))) FROM e08_customer);

-- ① 副本此时没有统计信息（P6：INSERT … SELECT 后统计为空）
SELECT table_name, num_rows, last_analyzed FROM oceanbase.DBA_TAB_STATISTICS
 WHERE owner = DATABASE() AND table_name IN ('e08_customer', 'e08_nation') ORDER BY table_name;

-- ② 无统计信息时的计划：2.1 第二条查询 + 拆开的单表条件
EXPLAIN SELECT c.c_name, c.c_phone FROM e08_customer c, e08_nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'ALGERIA' AND c.c_nationkey = n.n_nationkey;
EXPLAIN SELECT c_name FROM e08_customer WHERE c_acctbal < 1000;
EXPLAIN SELECT c_name FROM e08_customer WHERE c_nationkey = 0;
EXPLAIN SELECT c_name FROM e08_customer WHERE c_custkey < 5000;
EXPLAIN SELECT n_nationkey FROM e08_nation WHERE n_name = 'ALGERIA';

-- ③ 真实结果（无统计信息时执行一次；先清空本租户计划缓存，事后查审计 plan_id）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT /* T0-nostats */ COUNT(*) AS n, SUM(CRC32(CONCAT_WS('|', c.c_name, c.c_phone))) AS crc
  FROM e08_customer c, e08_nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'ALGERIA' AND c.c_nationkey = n.n_nationkey;
SELECT 'acctbal<1000' AS cond, COUNT(*) AS real_rows FROM e08_customer WHERE c_acctbal < 1000
UNION ALL SELECT 'nationkey=0', COUNT(*) FROM e08_customer WHERE c_nationkey = 0
UNION ALL SELECT 'custkey<5000', COUNT(*) FROM e08_customer WHERE c_custkey < 5000
UNION ALL SELECT 'n_name=ALGERIA', COUNT(*) FROM e08_nation WHERE n_name = 'ALGERIA';

-- ④ 收集统计信息（MySQL 模式的写法；ANALYZE TABLE … COMPUTE STATISTICS 为 Oracle 模式语法，E24 ②）
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e08_customer');
CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', 'e08_nation');
SELECT table_name, num_rows, avg_row_len, sample_size, last_analyzed FROM oceanbase.DBA_TAB_STATISTICS
 WHERE owner = DATABASE() AND table_name IN ('e08_customer', 'e08_nation') ORDER BY table_name;
SELECT table_name, column_name, num_distinct, num_nulls, low_value, high_value, histogram, num_buckets
  FROM oceanbase.DBA_TAB_COL_STATISTICS
 WHERE owner = DATABASE() AND table_name IN ('e08_customer', 'e08_nation')
   AND column_name IN ('c_custkey', 'c_nationkey', 'c_acctbal', 'n_nationkey', 'n_name')
 ORDER BY table_name, column_name;

-- ⑤ 有统计信息后的同一组计划
EXPLAIN SELECT c.c_name, c.c_phone FROM e08_customer c, e08_nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'ALGERIA' AND c.c_nationkey = n.n_nationkey;
EXPLAIN SELECT c_name FROM e08_customer WHERE c_acctbal < 1000;
EXPLAIN SELECT c_name FROM e08_customer WHERE c_nationkey = 0;
EXPLAIN SELECT c_name FROM e08_customer WHERE c_custkey < 5000;
EXPLAIN SELECT n_nationkey FROM e08_nation WHERE n_name = 'ALGERIA';

-- ⑥ 有统计信息后再执行一次，并查本会话两次执行的审计（plan_id 不同 = 收集后重新生成了计划）
ALTER SYSTEM FLUSH PLAN CACHE;
SELECT /* T0-stats */ COUNT(*) AS n, SUM(CRC32(CONCAT_WS('|', c.c_name, c.c_phone))) AS crc
  FROM e08_customer c, e08_nation n
 WHERE c.c_acctbal < 1000 AND n.n_name = 'ALGERIA' AND c.c_nationkey = n.n_nationkey;
SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark, plan_id, is_hit_plan, elapsed_time, return_rows
  FROM oceanbase.GV$OB_SQL_AUDIT
 WHERE sid = CONNECTION_ID() AND query_sql LIKE '%/* T0-%' ORDER BY request_time;
SELECT NOW() AS t0_stats_compare_end;
