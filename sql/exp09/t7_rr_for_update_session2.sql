-- t7_rr_for_update · T7 加做：可重复读下 快照读 vs 当前读（SELECT … FOR UPDATE / UPDATE） —— s2（窗口2）：自动提交的修改者
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t7_rr_for_update.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 8] 预期：影响 1 行；自动提交
UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1;
-- [步骤 16] 最终值：6756.94 表示 T2 的 +1000 与 T1 的 +1 都在
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
