-- t8_fix_atomic_rr · T8 修复二：原子 UPDATE … SET c_acctbal = c_acctbal - 100（可重复读 REPEATABLE READ） —— s1（窗口1）：事务 T1
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t8_fix_atomic_rr.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 0] 准备数据（自动提交）
DELETE FROM e09_customer WHERE c_custkey > 30000;
UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment;
-- [步骤 1] 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 3] 整个会话生效
SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;
-- [步骤 5] 预期：= REPEATABLE-READ；隔离级别取证（窗口1）
SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;
-- [步骤 7] 
SET ob_query_timeout = 120000000;
-- [步骤 9] 
START TRANSACTION;
-- [步骤 12] 预期：影响 1 行
UPDATE e09_customer SET c_acctbal = c_acctbal - 100 WHERE c_custkey = 100;
-- [步骤 14] 
COMMIT;
-- [步骤 18] 最终值：9689.89 = 两次扣款都生效；9789.89 = 只有 T1 的扣款生效
SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100;
-- [收尾] 清理
DELETE FROM e09_customer WHERE c_custkey > 30000;
UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment;
