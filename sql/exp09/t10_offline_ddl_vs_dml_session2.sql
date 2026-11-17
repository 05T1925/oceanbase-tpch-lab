-- t10_offline_ddl_vs_dml · T10 加做（对照）：T1 持有行锁时另一会话执行离线 DDL（DROP COLUMN） —— s2（窗口2）：DDL 会话
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t10_offline_ddl_vs_dml.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 5] DDL 最多等 30 s
SET ob_query_timeout = 30000000;
-- [步骤 9] 预期阻塞；离线 DDL：等待还是直接执行？
ALTER TABLE e09_nation DROP COLUMN n_comment;
