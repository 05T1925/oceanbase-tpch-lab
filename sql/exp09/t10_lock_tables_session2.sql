-- t10_lock_tables · T10 加做：LOCK TABLES 是否真的锁表；LOCK IN SHARE MODE 是共享锁还是互斥锁；NOWAIT / WAIT n —— s2（窗口2）：T2
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t10_lock_tables.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 5] T2 的语句最多等 5 s
SET ob_query_timeout = 5000000;
-- [步骤 8] 预期阻塞；若 LOCK TABLES 生效应阻塞
UPDATE e09_supplier SET s_acctbal = s_acctbal + 0.01 WHERE s_suppkey = 5;
-- [步骤 13] 
START TRANSACTION;
-- [步骤 14] 
SET ob_trx_lock_timeout = 2000000;
-- [步骤 15] 预期阻塞；若真是共享锁应立即返回；若是互斥锁 2 s 后 1205
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 6 LOCK IN SHARE MODE;
-- [步骤 16] 预期阻塞；③ NOWAIT：立即报错？
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 6 FOR UPDATE NOWAIT;
-- [步骤 17] 预期阻塞；WAIT 1：1 s 后报错？
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 6 FOR UPDATE WAIT 1;
-- [步骤 18] 
ROLLBACK;
