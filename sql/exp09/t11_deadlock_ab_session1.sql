-- t11_deadlock_ab · T11 真死锁①：A 先开始（复现 E18） —— s1（窗口1）：事务 A
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t11_deadlock_ab.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 0] 准备数据（自动提交）
DELETE FROM e09_supplier WHERE s_suppkey > 2000;
UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;
-- [步骤 1] 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 4] 双方都调大语句超时，排除超时干扰
SET ob_query_timeout = 120000000;
-- [步骤 6] A 先开始
START TRANSACTION;
-- [步骤 7] 预期：影响 1 行；A 锁 1 号
UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1;
-- [步骤 12] 预期阻塞；A 请求 2 号：阻塞
UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 2;
-- [步骤 16] 牺牲者的 COMMIT 预期 6002
COMMIT;
-- [收尾] 清理
DELETE FROM e09_supplier WHERE s_suppkey > 2000;
UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;
