-- t2_lock_truncate_same · T2.3 可选：T1 在 p2 持有行锁时，另一会话 TRUNCATE PARTITION p2（同一分区）；DDL 等待期间第三个会话改 p4 —— s3（窗口4）：第三个会话：DDL 等待期间改另一个分区
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp07/t2_lock_truncate_same.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 3] 窗口3 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 12] 预期阻塞；DDL 等待期间，第三个会话（自动提交）改 p4 中的一行
UPDATE e07_plock SET o_comment = 'S3 update' WHERE o_orderkey = 320;
