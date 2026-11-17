-- t7_rr_snapshot_point · T7 加做：可重复读的快照在何时建立（START TRANSACTION 还是第一条读） —— s2（窗口2）：自动提交的修改者
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t7_rr_snapshot_point.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 8] 预期：影响 1 行
UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1;
-- [步骤 11] 预期：影响 1 行
UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1;
-- [步骤 16] 预期：影响 1 行
UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1;
