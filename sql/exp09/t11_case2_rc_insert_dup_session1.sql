-- t11_case2_rc_insert_dup · T11 选做：指导书 §2.3.1 情况(2)——RC 下 FOR UPDATE 判空后双方插入同一主键 —— s1（窗口1）：RC 事务 T1
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t11_case2_rc_insert_dup.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 0] 准备数据（自动提交）
DELETE FROM e09_supplier WHERE s_suppkey > 2000;
UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;
-- [步骤 1] 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 4] 整个会话生效
SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED;
-- [步骤 6] 预期：= READ-COMMITTED；隔离级别取证（窗口1）
SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;
-- [步骤 8] 
SET ob_query_timeout = 120000000;
-- [步骤 10] 
START TRANSACTION;
-- [步骤 12] 预期：0 行
SELECT * FROM e09_supplier WHERE s_suppkey = 2100 FOR UPDATE;
-- [步骤 14] 预期：影响 1 行
INSERT INTO e09_supplier VALUES (2100, 'Supplier#000002100', 'p4 case2', 3, '13-000-000-2100', 0.00, 'T1');
-- [步骤 16] 
COMMIT;
-- [步骤 20] 第三个请求者（复用窗口1）
START TRANSACTION;
-- [步骤 21] 
SET ob_trx_lock_timeout = 2000000;
-- [步骤 22] 预期阻塞；若 T2 持有锁则 2 s 后 1205
SELECT s_suppkey FROM e09_supplier WHERE s_suppkey = 2100 FOR UPDATE;
-- [步骤 23] 
ROLLBACK;
-- [收尾] 清理
DELETE FROM e09_supplier WHERE s_suppkey > 2000;
UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;
