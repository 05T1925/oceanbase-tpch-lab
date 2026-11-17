-- t6_idle_timeout · T6 失败类型：事务空闲超时（ob_trx_idle_timeout = 5 s） —— s2（窗口2）：探测者
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t6_idle_timeout.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 9] 锁等待 1 s（只对显式事务生效）
SET ob_trx_lock_timeout = 1000000;
-- [步骤 10] 
START TRANSACTION;
-- [步骤 11] 预期阻塞；立即成功 → 行锁已随空闲超时释放；1 s 后 1205 → 仍被持有
UPDATE e09_supplier SET s_acctbal = s_acctbal + 100 WHERE s_suppkey = 4;
-- [步骤 12] 
COMMIT;
