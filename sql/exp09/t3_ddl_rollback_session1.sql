-- t3_ddl_rollback · T3 显式事务中 DROP + ADD COLUMN，以 ROLLBACK 结束（指导书 §2.1.3） —— s1（窗口1）：执行 DDL 事务
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t3_ddl_rollback.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 0] 准备数据（自动提交）
DROP TABLE IF EXISTS e09_t3_tmp;
DROP TABLE IF EXISTS e09_nation;
CREATE TABLE e09_nation LIKE nation;
INSERT INTO e09_nation SELECT * FROM nation;
-- [步骤 1] 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 4] 
START TRANSACTION;
-- [步骤 5] Step1 删除列
ALTER TABLE e09_nation DROP COLUMN n_comment;
-- [步骤 8] Step2 加回同名列
ALTER TABLE e09_nation ADD COLUMN n_comment VARCHAR(152);
-- [步骤 9] 
ROLLBACK;
-- [收尾] 清理
DROP TABLE IF EXISTS e09_t3_tmp;
DROP TABLE IF EXISTS e09_nation;
CREATE TABLE e09_nation LIKE nation;
INSERT INTO e09_nation SELECT * FROM nation;
