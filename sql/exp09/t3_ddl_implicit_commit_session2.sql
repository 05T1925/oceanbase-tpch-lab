-- t3_ddl_implicit_commit · T3 关键对照：事务中 UPDATE 后执行 ALTER TABLE，UPDATE 是否被隐式提交 —— s2（窗口2）：独立会话：观察 UPDATE 何时对外可见
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t3_ddl_implicit_commit.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 5] ALTER 之前：看不到未提交的修改
SELECT n_comment FROM e09_nation WHERE n_nationkey = 0;
-- [步骤 6] 预期：1 行；窗口1 有活动事务
SELECT session_id, tx_id, state FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = <窗口1的CONNECTION_ID>;
-- [步骤 8] 预期：= T3 uncommitted update；ALTER 之后：UPDATE 已对外可见 → 被隐式提交
SELECT n_comment FROM e09_nation WHERE n_nationkey = 0;
-- [步骤 9] 预期：= 0；窗口1 的事务已结束
SELECT COUNT(*) AS tx_rows FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = <窗口1的CONNECTION_ID>;
-- [步骤 11] 预期：= T3 uncommitted update；ROLLBACK 之后：修改仍在
SELECT n_comment FROM e09_nation WHERE n_nationkey = 0;
-- [步骤 12] 预期：= 1
SELECT COUNT(*) AS has_n_flag FROM information_schema.COLUMNS WHERE table_schema = DATABASE() AND table_name = 'e09_nation' AND column_name = 'n_flag';
