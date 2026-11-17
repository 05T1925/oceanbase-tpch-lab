-- t2_commit_rollback · T2 两种模式下的 COMMIT / ROLLBACK（指导书 §2.1.2） —— s1（窗口1）：执行事务 T1
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t2_commit_rollback.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 0] 准备数据（自动提交）
DELETE FROM e09_customer WHERE c_custkey > 30000;
UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment;
-- [步骤 1] 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 3] (a) 显式事务，以 COMMIT 结束
START TRANSACTION;
-- [步骤 4] Step1 查询（基准 10 行，合计 44429.76）
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;
-- [步骤 5] 预期：影响 10 行；Step2 更新
UPDATE e09_customer SET c_acctbal = c_acctbal + 100 WHERE c_custkey BETWEEN 100 AND 109;
-- [步骤 6] Step3 事务内再查（看得到自己的修改）
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;
-- [步骤 8] 
COMMIT;
-- [步骤 10] (b) 显式事务，以 ROLLBACK 结束
START TRANSACTION;
-- [步骤 11] 
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;
-- [步骤 12] 预期：影响 10 行
UPDATE e09_customer SET c_acctbal = c_acctbal + 100 WHERE c_custkey BETWEEN 100 AND 109;
-- [步骤 13] 事务内 +1000
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;
-- [步骤 14] 
ROLLBACK;
-- [步骤 15] 回滚后本会话
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;
-- [步骤 17] 预期：影响 10 行；(c) 自动提交模式：单条 UPDATE
UPDATE e09_customer SET c_acctbal = c_acctbal + 100 WHERE c_custkey BETWEEN 100 AND 109;
-- [步骤 19] 自动提交后再 ROLLBACK：无事务可回滚
ROLLBACK;
-- [步骤 21] (d) 关闭自动提交（指导书称'不再支持关闭'）
SET autocommit = 0;
-- [步骤 22] 预期：= 0
SELECT @@autocommit AS ac;
-- [步骤 23] 预期：影响 10 行；没有 START TRANSACTION，但隐式开启了事务
UPDATE e09_customer SET c_acctbal = c_acctbal + 100 WHERE c_custkey BETWEEN 100 AND 109;
-- [步骤 24] 本会话看到 +100×10
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;
-- [步骤 27] 输入 exit 退出（不提交），再重新运行 bash scripts/ob_sql.sh
-- [步骤 34] 新连接 autocommit 恢复为 1
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [收尾] 清理
DELETE FROM e09_customer WHERE c_custkey > 30000;
UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment;
