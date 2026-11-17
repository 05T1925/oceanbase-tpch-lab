-- t4_insert_delete · T4 多条 insert/delete：自动提交 vs 显式事务（指导书 §2.1.4） —— s2（窗口2）：独立会话：观察中间状态
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t4_insert_delete.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 5] 预期：= 24；中间状态对外可见
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990;
-- [步骤 12] 预期：= 23；中间状态对外不可见（隔离性）
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990;
-- [步骤 16] 预期：= 23；提交后
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990;
