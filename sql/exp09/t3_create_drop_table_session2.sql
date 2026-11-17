-- t3_create_drop_table · T3 显式事务中 CREATE TABLE / DROP TABLE + ROLLBACK（指导书 §2.1.3 扩展） —— s2（窗口2）：独立会话：查看表是否存在
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t3_create_drop_table.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 7] 预期：= 1；CREATE TABLE 未被回滚
SELECT COUNT(*) AS tbl FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name = 'e09_t3_tmp';
-- [步骤 8] CREATE 隐式提交后事务已结束，INSERT 在自动提交下执行——ROLLBACK 撤不掉它？
SELECT * FROM e09_t3_tmp;
-- [步骤 12] 预期：= 0；DROP TABLE 未被回滚（recyclebin=0，表彻底删除）
SELECT COUNT(*) AS tbl FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name = 'e09_t3_tmp';
