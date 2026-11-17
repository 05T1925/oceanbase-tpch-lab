-- t11_case1_rr_forupdate_insert · T11 选做：指导书 §2.3.1 情况(1)——RR 下 FOR UPDATE 不存在的行后双方插入 —— s2（窗口2）：RR 事务 T2
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t11_case1_rr_forupdate_insert.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 5] 整个会话生效
SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;
-- [步骤 7] 预期：= REPEATABLE-READ；隔离级别取证（窗口2）
SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;
-- [步骤 9] 
SET ob_query_timeout = 120000000;
-- [步骤 11] 
START TRANSACTION;
-- [步骤 13] 预期：0 行；不阻塞
SELECT * FROM e09_supplier WHERE s_suppkey = 2100 FOR UPDATE;
-- [步骤 16] 预期阻塞；同主键：等 T1
INSERT INTO e09_supplier VALUES (2100, 'Supplier#000002100', 'p4 case1', 3, '13-000-000-2100', 0.00, 'T2');
-- [步骤 20] 
SELECT COUNT(*) FROM e09_supplier WHERE s_suppkey = 2100;
-- [步骤 21] 
ROLLBACK;
