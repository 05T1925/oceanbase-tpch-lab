-- t8_fix_for_update · T8 修复一：SELECT … FOR UPDATE 加锁读（RC） —— s1（窗口1）：事务 T1
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t8_fix_for_update.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 0] 准备数据（自动提交）
DELETE FROM e09_customer WHERE c_custkey > 30000;
UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment;
-- [步骤 1] 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 3] 
SET ob_query_timeout = 120000000;
-- [步骤 5] 预期：= READ-COMMITTED
SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;
-- [步骤 7] 
START TRANSACTION;
-- [步骤 9] 预期：= 9889.89；T1 加锁读
SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100 FOR UPDATE;
-- [步骤 11] 预期：影响 1 行
UPDATE e09_customer SET c_acctbal = 9889.89 - 100 WHERE c_custkey = 100;
-- [步骤 12] 
COMMIT;
-- [步骤 16] 预期：= 9689.89；两次扣款都生效
SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100;
-- [收尾] 清理
DELETE FROM e09_customer WHERE c_custkey > 30000;
UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment;
