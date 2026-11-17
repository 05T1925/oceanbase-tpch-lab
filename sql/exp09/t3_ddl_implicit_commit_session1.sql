-- t3_ddl_implicit_commit · T3 关键对照：事务中 UPDATE 后执行 ALTER TABLE，UPDATE 是否被隐式提交 —— s1（窗口1）：事务：DML 后接 DDL
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t3_ddl_implicit_commit.md 末尾表格的步骤号，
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
-- [步骤 3] 
START TRANSACTION;
-- [步骤 4] 预期：影响 1 行
UPDATE e09_nation SET n_comment = 'T3 uncommitted update' WHERE n_nationkey = 0;
-- [步骤 7] DDL
ALTER TABLE e09_nation ADD COLUMN n_flag INT;
-- [步骤 10] 此时 ROLLBACK 已无事务可回滚
ROLLBACK;
-- [收尾] 清理
DROP TABLE IF EXISTS e09_t3_tmp;
DROP TABLE IF EXISTS e09_nation;
CREATE TABLE e09_nation LIKE nation;
INSERT INTO e09_nation SELECT * FROM nation;
