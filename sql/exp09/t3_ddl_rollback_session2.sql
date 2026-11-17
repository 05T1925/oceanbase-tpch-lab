-- t3_ddl_rollback · T3 显式事务中 DROP + ADD COLUMN，以 ROLLBACK 结束（指导书 §2.1.3） —— s2（窗口2）：独立会话：查看表结构与数据
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t3_ddl_rollback.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 3] 原始数据
SELECT n_nationkey, n_name, n_comment FROM e09_nation WHERE n_nationkey <= 1 ORDER BY n_nationkey;
-- [步骤 6] 预期：= 0；另一会话：列已不存在
SELECT COUNT(*) AS has_n_comment FROM information_schema.COLUMNS WHERE table_schema = DATABASE() AND table_name = 'e09_nation' AND column_name = 'n_comment';
-- [步骤 7] 预期：报错 1054；查被删的列
SELECT n_nationkey, n_name, n_comment FROM e09_nation WHERE n_nationkey <= 1 ORDER BY n_nationkey;
-- [步骤 10] 预期：= 1；ROLLBACK 之后：列存在
SELECT COUNT(*) AS has_n_comment FROM information_schema.COLUMNS WHERE table_schema = DATABASE() AND table_name = 'e09_nation' AND column_name = 'n_comment';
-- [步骤 11] 原 n_comment 内容已丢失（新列为 NULL）
SELECT n_nationkey, n_name, n_comment FROM e09_nation WHERE n_nationkey <= 1 ORDER BY n_nationkey;
-- [步骤 12] 
SELECT COUNT(*) AS rows_total, COUNT(n_comment) AS non_null_comment FROM e09_nation;
