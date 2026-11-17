-- t3_create_drop_table · T3 显式事务中 CREATE TABLE / DROP TABLE + ROLLBACK（指导书 §2.1.3 扩展） —— s1（窗口1）：执行 DDL 事务
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t3_create_drop_table.md 末尾表格的步骤号，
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
-- [步骤 4] 
CREATE TABLE e09_t3_tmp (id INT PRIMARY KEY, note VARCHAR(20));
-- [步骤 5] 预期：影响 1 行
INSERT INTO e09_t3_tmp VALUES (1, 'row in txn');
-- [步骤 6] 
ROLLBACK;
-- [步骤 9] 
START TRANSACTION;
-- [步骤 10] 
DROP TABLE e09_t3_tmp;
-- [步骤 11] 
ROLLBACK;
-- [收尾] 清理
DROP TABLE IF EXISTS e09_t3_tmp;
DROP TABLE IF EXISTS e09_nation;
CREATE TABLE e09_nation LIKE nation;
INSERT INTO e09_nation SELECT * FROM nation;
