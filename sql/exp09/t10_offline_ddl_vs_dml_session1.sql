-- t10_offline_ddl_vs_dml · T10 加做（对照）：T1 持有行锁时另一会话执行离线 DDL（DROP COLUMN） —— s1（窗口1）：事务 T1（DML）
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t10_offline_ddl_vs_dml.md 末尾表格的步骤号，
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
SET ob_query_timeout = 120000000;
-- [步骤 6] 
START TRANSACTION;
-- [步骤 7] 预期：影响 1 行
UPDATE e09_nation SET n_name = 'ARGENTINA-T10' WHERE n_nationkey = 1;
-- [步骤 12] T1 继续写
UPDATE e09_nation SET n_name = 'BRAZIL-T10' WHERE n_nationkey = 2;
-- [步骤 13] T1 提交
COMMIT;
-- [收尾] 清理
DROP TABLE IF EXISTS e09_t3_tmp;
DROP TABLE IF EXISTS e09_nation;
CREATE TABLE e09_nation LIKE nation;
INSERT INTO e09_nation SELECT * FROM nation;
