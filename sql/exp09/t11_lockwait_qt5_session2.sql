-- t11_lockwait_qt5 · T11 锁等待超时：ob_trx_lock_timeout = -1、语句超时改为 5 s —— s2（窗口2）：事务 T2（等锁）
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t11_lockwait_qt5.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 5] 
SET ob_query_timeout = 5000000;
-- [步骤 6] 等待方的三个超时参数
SELECT @@ob_query_timeout AS qt, @@ob_trx_lock_timeout AS lock_t, @@ob_trx_timeout AS trx_t;
-- [步骤 9] 
START TRANSACTION;
-- [步骤 10] 预期：影响 1 行；T2 自己的修改
UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 2;
-- [步骤 12] 等待前 NOW(6)
SELECT NOW(6) AS before_wait;
-- [步骤 13] 预期阻塞；预期：报错 1205；请求 T1 持有的行
UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1;
-- [步骤 14] 等待后 NOW(6)
SELECT NOW(6) AS after_wait;
-- [步骤 15] T2 的修改（2 号 4034.68）还在；1 号仍是已提交原值
SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;
-- [步骤 18] 预期：成功；T2 正常提交
COMMIT;
