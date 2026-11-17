-- t9_lock_view · T9 观察加锁信息：GV$OB_LOCKS 在持锁、等待、提交三个时刻 —— s2（窗口2）：事务 T2（等待）
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t9_lock_view.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 5] 等待方：60 s 内不会超时
SET ob_query_timeout = 60000000;
-- [步骤 12] 
START TRANSACTION;
-- [步骤 13] 预期阻塞；T2 请求同一行：阻塞
UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 3;
-- [步骤 20] 
COMMIT;
