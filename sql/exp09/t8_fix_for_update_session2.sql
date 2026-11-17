-- t8_fix_for_update · T8 修复一：SELECT … FOR UPDATE 加锁读（RC） —— s2（窗口2）：事务 T2
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t8_fix_for_update.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 4] 
SET ob_query_timeout = 120000000;
-- [步骤 6] 预期：= READ-COMMITTED
SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;
-- [步骤 8] 
START TRANSACTION;
-- [步骤 10] 预期阻塞；T2 加锁读：被阻塞
SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100 FOR UPDATE;
-- [步骤 14] 预期：影响 1 行；T2 用自己读到的值（应为 9789.89）写回
UPDATE e09_customer SET c_acctbal = 9789.89 - 100 WHERE c_custkey = 100  -- 9789.89 为上一步读到的值;
-- [步骤 15] 
COMMIT;
