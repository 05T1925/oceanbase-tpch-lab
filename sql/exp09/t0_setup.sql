SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation, @@ob_query_timeout, @@ob_trx_timeout, @@ob_trx_idle_timeout, @@ob_trx_lock_timeout;
-- ============================================================================
-- 第 9 章（指导书 08）副本准备：e09_supplier / e09_customer / e09_part / e09_nation
-- 指导书示例全用 partsupp，而本数据 ps_availqty 全为 1（基线 A5），示例在 partsupp 上整体退化；
-- 且 §1.3 要求"选择不同的关系表"。本章主用 supplier.s_acctbal 与 customer.c_acctbal，
-- 保存点与语句失败用 part（指导书 §2.1.5/2.1.6 点名 part），DDL 实验用小表 nation。
-- CREATE TABLE … LIKE 复制主键、不复制外键与触发器（基线 E14）——副本之间、副本与金表之间都没有外键。
-- ============================================================================
DROP TABLE IF EXISTS e09_supplier;
DROP TABLE IF EXISTS e09_customer;
DROP TABLE IF EXISTS e09_part;
DROP TABLE IF EXISTS e09_nation;
CREATE TABLE e09_supplier LIKE supplier;
INSERT INTO e09_supplier SELECT * FROM supplier;
CREATE TABLE e09_customer LIKE customer;
INSERT INTO e09_customer SELECT * FROM customer;
CREATE TABLE e09_part LIKE part;
INSERT INTO e09_part SELECT * FROM part;
CREATE TABLE e09_nation LIKE nation;
INSERT INTO e09_nation SELECT * FROM nation;

-- ① 行数与整行校验和：副本 = 金表
SELECT 'supplier' AS t,
       (SELECT COUNT(*) FROM e09_supplier) AS copy_rows, (SELECT COUNT(*) FROM supplier) AS gold_rows,
       (SELECT SUM(CRC32(CONCAT_WS('|', s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment))) FROM e09_supplier) AS copy_crc,
       (SELECT SUM(CRC32(CONCAT_WS('|', s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment))) FROM supplier) AS gold_crc
UNION ALL
SELECT 'customer',
       (SELECT COUNT(*) FROM e09_customer), (SELECT COUNT(*) FROM customer),
       (SELECT SUM(CRC32(CONCAT_WS('|', c_custkey, c_name, c_address, c_nationkey, c_phone, c_acctbal, c_mktsegment, c_comment))) FROM e09_customer),
       (SELECT SUM(CRC32(CONCAT_WS('|', c_custkey, c_name, c_address, c_nationkey, c_phone, c_acctbal, c_mktsegment, c_comment))) FROM customer)
UNION ALL
SELECT 'part',
       (SELECT COUNT(*) FROM e09_part), (SELECT COUNT(*) FROM part),
       (SELECT SUM(CRC32(CONCAT_WS('|', p_partkey, p_name, p_mfgr, p_brand, p_type, p_size, p_container, p_retailprice, p_comment))) FROM e09_part),
       (SELECT SUM(CRC32(CONCAT_WS('|', p_partkey, p_name, p_mfgr, p_brand, p_type, p_size, p_container, p_retailprice, p_comment))) FROM part)
UNION ALL
SELECT 'nation',
       (SELECT COUNT(*) FROM e09_nation), (SELECT COUNT(*) FROM nation),
       (SELECT SUM(CRC32(CONCAT_WS('|', n_nationkey, n_name, n_regionkey, n_comment))) FROM e09_nation),
       (SELECT SUM(CRC32(CONCAT_WS('|', n_nationkey, n_name, n_regionkey, n_comment))) FROM nation);

-- ② 副本只有主键、没有外键与触发器
SELECT table_name, constraint_type, COUNT(*) AS n
  FROM information_schema.TABLE_CONSTRAINTS
 WHERE table_schema = DATABASE() AND table_name LIKE 'e09\_%'
 GROUP BY table_name, constraint_type ORDER BY table_name, constraint_type;
SELECT COUNT(*) AS e09_triggers FROM information_schema.TRIGGERS WHERE trigger_schema = DATABASE() AND event_object_table LIKE 'e09\_%';

-- ③ 本章用到的数据事实（与基线 §1 对照：s_acctbal<0 有 198 家、<-900 有 21 家）
SELECT SUM(s_acctbal < 0) AS supp_neg, SUM(s_acctbal < -900) AS supp_lt_m900, MIN(s_acctbal) AS supp_min, MAX(s_acctbal) AS supp_max,
       SUM(s_acctbal - 100 < -1000 AND s_acctbal < 0) AS would_violate_ge_m1000
  FROM e09_supplier;
SELECT SUM(c_acctbal < 0) AS cust_neg, SUM(c_acctbal < -990) AS cust_lt_m990, MIN(c_acctbal) AS cust_min, MAX(c_acctbal) AS cust_max FROM e09_customer;
SELECT MIN(p_size), MAX(p_size), MAX(p_partkey) FROM e09_part;
SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2, 3, 5) OR s_suppkey BETWEEN 1991 AND 2010 ORDER BY s_suppkey;
SELECT c_custkey, c_acctbal FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109 ORDER BY c_custkey;
