-- t7_global_isolation · T7 指导书称'数据库的默认隔离级别无法更改'：SET GLOBAL transaction_isolation 的实测（随即恢复） —— s1（窗口1）：改 GLOBAL 的会话
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t7_global_isolation.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 1] 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 3] 预期：= READ-COMMITTED
SELECT @@global.transaction_isolation AS glob, @@session.transaction_isolation AS sess;
-- [步骤 4] 预期：成功；修改租户级默认值
SET GLOBAL transaction_isolation = 'REPEATABLE-READ';
-- [步骤 5] 预期：= REPEATABLE-READ；GLOBAL 变了，当前会话不变
SELECT @@global.transaction_isolation AS glob, @@session.transaction_isolation AS sess;
-- [步骤 9] 预期：成功；立即恢复
SET GLOBAL transaction_isolation = 'READ-COMMITTED';
-- [步骤 10] 预期：= READ-COMMITTED
SELECT @@global.transaction_isolation AS glob;
-- [收尾] 清理
SET GLOBAL transaction_isolation = 'READ-COMMITTED';
