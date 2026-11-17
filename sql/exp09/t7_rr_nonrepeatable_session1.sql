-- t7_rr_nonrepeatable · T7 可重复读（REPEATABLE READ）× 不可重复读 —— s1（窗口1）：事务 T1（两次读）
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t7_rr_nonrepeatable.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 0] 准备数据（自动提交）
DELETE FROM e09_supplier WHERE s_suppkey > 2000;
UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;
-- [步骤 1] 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 4] 整个会话生效
SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;
-- [步骤 6] 预期：= REPEATABLE-READ；隔离级别取证（窗口1）
SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;
-- [步骤 8] 
START TRANSACTION;
-- [步骤 10] 预期：= 5755.94；Step2 T1 第一次读
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 13] 预期：= 5755.94；Step4 T1 第二次读：与第一次不同即不可重复读
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 15] Step4 T1 提交
COMMIT;
-- [步骤 16] 预期：= 6755.94；T1 结束后再读
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [收尾] 清理
DELETE FROM e09_supplier WHERE s_suppkey > 2000;
UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;
