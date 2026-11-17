-- t2_lock_add_partition · T2.3 可选：T1 在 p2 持有行锁时，另一会话 ADD PARTITION p5（D10：在线、只改元数据） —— s2（窗口2）：DDL 会话
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp07/t2_lock_add_partition.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 6] DDL 最多等 30 s
SET ob_query_timeout = 30000000;
-- [步骤 10] 预期阻塞；ADD PARTITION：等待还是直接执行？
ALTER TABLE e07_plock ADD PARTITION (PARTITION p5 VALUES LESS THAN (500));
