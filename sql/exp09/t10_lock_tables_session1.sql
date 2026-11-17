-- t10_lock_tables · T10 加做：LOCK TABLES 是否真的锁表；LOCK IN SHARE MODE 是共享锁还是互斥锁；NOWAIT / WAIT n —— s1（窗口1）：T1
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t10_lock_tables.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 0] 准备数据（自动提交）
DELETE FROM e09_supplier WHERE s_suppkey > 2000;
UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;
-- [步骤 1] 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 4] 
SET ob_query_timeout = 120000000;
-- [步骤 6] ① MySQL 表写锁
LOCK TABLES e09_supplier WRITE;
-- [步骤 9] 
UNLOCK TABLES;
-- [步骤 10] ② 共享锁读 × 2
START TRANSACTION;
-- [步骤 11] 
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 6 LOCK IN SHARE MODE;
-- [步骤 19] 
ROLLBACK;
-- [收尾] 清理
DELETE FROM e09_supplier WHERE s_suppkey > 2000;
UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;
