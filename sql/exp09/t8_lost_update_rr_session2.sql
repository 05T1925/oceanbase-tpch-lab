-- t8_lost_update_rr · T8 丢失修改：应用层'读-改-写'（可重复读 REPEATABLE READ） —— s2（窗口2）：事务 T2（扣款 100）
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t8_lost_update_rr.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 4] 整个会话生效
SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;
-- [步骤 6] 预期：= REPEATABLE-READ；隔离级别取证（窗口2）
SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;
-- [步骤 8] 
SET ob_query_timeout = 120000000;
-- [步骤 10] 
START TRANSACTION;
-- [步骤 12] 预期：= 9889.89；T2 读到应用层：b2
SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100;
-- [步骤 14] 预期阻塞；T2 写回 b2-100：等 T1 的行锁
UPDATE e09_customer SET c_acctbal = 9889.89 - 100 WHERE c_custkey = 100;
-- [步骤 17] T2 写后自己读
SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100;
-- [步骤 18] 
COMMIT;
