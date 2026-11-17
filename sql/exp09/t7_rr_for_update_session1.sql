-- t7_rr_for_update · T7 加做：可重复读下 快照读 vs 当前读（SELECT … FOR UPDATE / UPDATE） —— s1（窗口1）：RR 事务 T1
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t7_rr_for_update.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 0] 准备数据（自动提交）
DELETE FROM e09_supplier WHERE s_suppkey > 2000;
UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;
-- [步骤 1] 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 4] 
SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;
-- [步骤 5] 预期：= REPEATABLE-READ
SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;
-- [步骤 6] 
START TRANSACTION;
-- [步骤 7] 预期：= 5755.94；快照读（建立快照）
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 9] 预期：= 5755.94；快照读：仍是旧值
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 10] 当前读：读最新已提交版本并加锁？
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1 FOR UPDATE;
-- [步骤 11] FOR UPDATE 之后再普通读
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 12] 基于当前值更新
UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1;
-- [步骤 13] 更新后本事务读
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 15] 
COMMIT;
-- [收尾] 清理
DELETE FROM e09_supplier WHERE s_suppkey > 2000;
UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;
