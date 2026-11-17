-- t7_set_txn_vs_session · T7 SET TRANSACTION（仅下一个事务）与 SET SESSION（整个会话）的区别 —— s1（窗口1）：被测会话（初始 RC）
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t7_set_txn_vs_session.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 0] 准备数据（自动提交）
DELETE FROM e09_supplier WHERE s_suppkey > 2000;
UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;
-- [步骤 1] 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 4] 初始
SELECT @@transaction_isolation AS iso, @@session.transaction_isolation AS sess_iso, @@global.transaction_isolation AS glob_iso;
-- [步骤 5] ① 只对下一个事务生效
SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;
-- [步骤 6] 变量能否看出下一个事务的级别？
SELECT @@transaction_isolation AS iso, @@session.transaction_isolation AS sess_iso;
-- [步骤 7] ①-第 1 个事务
START TRANSACTION;
-- [步骤 8] 预期：= 5755.94
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 11] 预期：= 5755.94；RR 生效则不变
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 12] 
COMMIT;
-- [步骤 13] ①-第 2 个事务（未再设置）
START TRANSACTION;
-- [步骤 14] 预期：= 6755.94
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 17] 预期：= 7755.94；回到 RC：变了
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 18] 
COMMIT;
-- [步骤 19] ② 整个会话生效
SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;
-- [步骤 20] 
SELECT @@transaction_isolation AS iso, @@session.transaction_isolation AS sess_iso;
-- [步骤 21] ②-第 1 个事务
START TRANSACTION;
-- [步骤 22] 预期：= 7755.94
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 24] 预期：= 7755.94；RR：不变
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 25] 
COMMIT;
-- [步骤 26] ②-第 2 个事务
START TRANSACTION;
-- [步骤 27] 预期：= 8755.94
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 30] 预期：= 8755.94；仍是 RR
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 31] 
COMMIT;
-- [步骤 32] ③ 事务内部再设置
START TRANSACTION;
-- [步骤 33] 
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 34] MySQL 会报 1568
SET TRANSACTION ISOLATION LEVEL READ COMMITTED;
-- [步骤 35] 
SELECT @@transaction_isolation AS iso;
-- [步骤 36] 
COMMIT;
-- [步骤 37] 复原
SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED;
-- [收尾] 清理
DELETE FROM e09_supplier WHERE s_suppkey > 2000;
UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;
