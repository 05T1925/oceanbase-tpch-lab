-- t2_lock_truncate_same · T2.3 可选：T1 在 p2 持有行锁时，另一会话 TRUNCATE PARTITION p2（同一分区）；DDL 等待期间第三个会话改 p4 —— s1（窗口1）：事务 T1：在 p2 中更新 100 号且不提交
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp07/t2_lock_truncate_same.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 0] 准备数据（自动提交）
DROP TABLE IF EXISTS e07_plock;
CREATE TABLE e07_plock (o_orderkey INT NOT NULL, o_custkey INT NOT NULL, o_totalprice DECIMAL(15,2) NOT NULL, o_comment VARCHAR(79) NOT NULL, PRIMARY KEY (o_orderkey)) PARTITION BY RANGE (o_orderkey) (PARTITION p1 VALUES LESS THAN (100), PARTITION p2 VALUES LESS THAN (200), PARTITION p3 VALUES LESS THAN (300), PARTITION p4 VALUES LESS THAN (400));
INSERT INTO e07_plock SELECT o_orderkey, o_custkey, o_totalprice, o_comment FROM orders WHERE o_orderkey < 400;
-- [步骤 1] 窗口1 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 6] 持锁方先调大自己的语句超时
SET ob_query_timeout = 120000000;
-- [步骤 8] 
START TRANSACTION;
-- [步骤 9] 预期：影响 1 行；T1 持有 p2 中 100 号的行锁
UPDATE e07_plock SET o_comment = 'T1 uncommitted' WHERE o_orderkey = 100;
-- [步骤 15] T1 提交
COMMIT;
-- [收尾] 清理
DROP TABLE IF EXISTS e07_plock;
