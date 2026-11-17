-- t6_stmt_timeout · T6 失败类型：语句超时（ob_query_timeout）发生在显式事务中 —— s2（窗口2）：探测者：能否拿到供应商 4 的行锁
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t6_stmt_timeout.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 12] 锁等待 1 s（只对显式事务生效，见 t11_lockwait_autocommit）
SET ob_trx_lock_timeout = 1000000;
-- [步骤 13] 
START TRANSACTION;
-- [步骤 14] 预期阻塞；1 s 后 1205 → 行锁仍被 T1 持有；立即成功 → 已释放
UPDATE e09_supplier SET s_acctbal = s_acctbal + 100 WHERE s_suppkey = 4;
-- [步骤 15] 
ROLLBACK;
