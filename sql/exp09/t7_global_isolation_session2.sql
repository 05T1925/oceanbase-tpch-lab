-- t7_global_isolation · T7 指导书称'数据库的默认隔离级别无法更改'：SET GLOBAL transaction_isolation 的实测（随即恢复） —— s2（窗口2）：新连接：观察默认级别
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t7_global_isolation.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 6] 输入 exit 退出（不提交），再重新运行 bash scripts/ob_sql.sh
-- [步骤 8] 新连接的默认级别
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 11] 输入 exit 退出（不提交），再重新运行 bash scripts/ob_sql.sh
-- [步骤 13] 恢复后新连接
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
