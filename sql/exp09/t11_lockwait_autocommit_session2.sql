-- t11_lockwait_autocommit · T11 追加探针：ob_trx_lock_timeout 对自动提交语句与显式事务中的语句是否都生效 —— s2（窗口2）：等待方
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t11_lockwait_autocommit.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 5] 
SET ob_query_timeout = 8000000;
-- [步骤 6] 
SET ob_trx_lock_timeout = 2000000;
-- [步骤 7] 
SELECT @@autocommit AS ac, @@ob_query_timeout AS qt, @@ob_trx_lock_timeout AS lock_t;
-- [步骤 10] 预期阻塞；① 自动提交单条语句：2 s 后 1205？还是等到 8 s 语句超时？
UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1;
-- [步骤 11] ② 显式事务
START TRANSACTION;
-- [步骤 12] 预期阻塞；② 显式事务中的同一语句
UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1;
-- [步骤 13] 
ROLLBACK;
