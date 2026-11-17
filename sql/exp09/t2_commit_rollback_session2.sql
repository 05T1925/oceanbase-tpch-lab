-- t2_commit_rollback · T2 两种模式下的 COMMIT / ROLLBACK（指导书 §2.1.2） —— s2（窗口2）：独立会话：在 T1 之外查询验证
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t2_commit_rollback.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 7] 提交前，独立会话看不到
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;
-- [步骤 9] 提交后，独立会话看到 +1000
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;
-- [步骤 16] 回滚后独立会话：仍是 (a) 提交后的值
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;
-- [步骤 18] 立即可见（已自动提交）
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;
-- [步骤 20] ROLLBACK 无效果
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;
-- [步骤 25] 独立会话看不到（未提交）
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;
-- [步骤 26] 服务端：窗口1 有一个活动事务
SELECT session_id, tx_id, state FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = <窗口1的CONNECTION_ID>;
-- [步骤 28] 断开后：修改丢失
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;
-- [步骤 29] 断开后立刻查（服务端清理会话是异步的，十几毫秒内可能仍为 1）
SELECT COUNT(*) AS tx_rows FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = <窗口1的CONNECTION_ID>;
-- [步骤 31] 预期：= 0；1 s 后：事务已随连接回滚
SELECT COUNT(*) AS tx_rows FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = <窗口1的CONNECTION_ID>;
-- [步骤 32] 再确认：修改不在
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;
