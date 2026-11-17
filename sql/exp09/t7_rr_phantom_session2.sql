-- t7_rr_phantom · T7 可重复读（REPEATABLE READ）× 幻读 —— s2（窗口2）：事务 T2（插入并提交）
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t7_rr_phantom.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 5] 整个会话生效
SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;
-- [步骤 7] 预期：= REPEATABLE-READ；隔离级别取证（窗口2）
SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;
-- [步骤 9] Step1 创建并发事务 T1、T2
START TRANSACTION;
-- [步骤 11] 预期：影响 1 行；Step3 T2 插入范围内的新行
INSERT INTO e09_supplier (s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment) VALUES (2005, 'Supplier#000002005', 'p4 phantom', 3, '13-000-000-2005', 100.00, 'inserted by T2');
-- [步骤 12] Step3 T2 提交
COMMIT;
