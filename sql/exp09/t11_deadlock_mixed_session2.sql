-- t11_deadlock_mixed · T11 真死锁③：A 先 START TRANSACTION、B 先执行第一条 DML —— s2（窗口2）：事务 B
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t11_deadlock_mixed.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 5] 
SET ob_query_timeout = 120000000;
-- [步骤 8] B 后 START
START TRANSACTION;
-- [步骤 10] 预期：影响 1 行；B 锁 2 号
UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 2;
-- [步骤 15] 预期阻塞；B 请求 1 号：成环
UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 1;
-- [步骤 20] 死锁之后、COMMIT 之前先执行一条普通查询
SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;
-- [步骤 21] 牺牲者的 COMMIT 预期 6002
COMMIT;
