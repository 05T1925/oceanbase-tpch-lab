-- t7_rr_write_skew · T7 加做：可重复读（REPEATABLE READ）× 写偏斜 —— s2（窗口2）：事务 T2（扣 2 号）
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t7_rr_write_skew.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 5] 整个会话生效
SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;
-- [步骤 7] 预期：= REPEATABLE-READ；隔离级别取证（窗口2）
SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;
-- [步骤 9] 
START TRANSACTION;
-- [步骤 11] 预期：= 200.00；T2 检查：同样通过
SELECT SUM(s_acctbal) AS sum12 FROM e09_supplier WHERE s_suppkey IN (1, 2);
-- [步骤 13] T2 扣 2 号（不同行，无锁冲突）
UPDATE e09_supplier SET s_acctbal = s_acctbal - 150 WHERE s_suppkey = 2;
-- [步骤 16] 若成功则两事务都提交
COMMIT;
