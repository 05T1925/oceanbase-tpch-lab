-- t7_ru_dirty · T7 读未提交（READ UNCOMMITTED）× 脏读 —— s2（窗口2）：事务 T2（读者）
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t7_ru_dirty.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 5] 预期：报错 1235；RU 不被支持：报 1235
SET SESSION TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;
-- [步骤 7] 预期：= READ-COMMITTED；SET 失败，保持连接时的默认 RC
SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;
-- [步骤 8] 预期：= 5755.94；Step1 隐式独立事务读原值
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 10] Step2 创建并发事务 T1、T2
START TRANSACTION;
-- [步骤 13] 预期：= 5755.94；Step4 T2 读：若为 6755.94 则发生脏读
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
-- [步骤 15] Step4 T2 提交
COMMIT;
-- [步骤 17] 预期：= 5755.94；回滚后
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
