-- t7_rr_snapshot_point · T7 加做：可重复读的快照在何时建立（START TRANSACTION 还是第一条读） —— s1（窗口1）：RR 事务 T1
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t7_rr_snapshot_point.md 末尾表格的步骤号，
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
-- [步骤 6] ① 普通 START TRANSACTION
START TRANSACTION;
-- [步骤 9] 第一次读：6755.94 → 快照在第一条读时建立；5755.94 → 在 START 时建立
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 12] 第二次读（应与第一次相同）
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 13] 
COMMIT;
-- [步骤 14] ② 立即建立快照
START TRANSACTION WITH CONSISTENT SNAPSHOT;
-- [步骤 17] 第一次读：若为 7755.94 → WITH CONSISTENT SNAPSHOT 生效
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 18] 
COMMIT;
-- [步骤 19] 事务外
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [收尾] 清理
DELETE FROM e09_supplier WHERE s_suppkey > 2000;
UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;
