-- t7_rr_write_skew · T7 加做：可重复读（REPEATABLE READ）× 写偏斜 —— s1（窗口1）：事务 T1（扣 1 号）
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t7_rr_write_skew.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 0] 准备数据（自动提交）
DELETE FROM e09_supplier WHERE s_suppkey > 2000;
UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;
UPDATE e09_supplier SET s_acctbal = 100 WHERE s_suppkey IN (1, 2);
-- [步骤 1] 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 4] 整个会话生效
SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;
-- [步骤 6] 预期：= REPEATABLE-READ；隔离级别取证（窗口1）
SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;
-- [步骤 8] 
START TRANSACTION;
-- [步骤 10] 预期：= 200.00；T1 检查：和 = 200，扣 150 后 50 ≥ 0
SELECT SUM(s_acctbal) AS sum12 FROM e09_supplier WHERE s_suppkey IN (1, 2);
-- [步骤 12] T1 扣 1 号
UPDATE e09_supplier SET s_acctbal = s_acctbal - 150 WHERE s_suppkey = 1;
-- [步骤 15] 
COMMIT;
-- [收尾] 清理
DELETE FROM e09_supplier WHERE s_suppkey > 2000;
UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;
