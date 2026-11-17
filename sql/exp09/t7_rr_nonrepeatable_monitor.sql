-- t7_rr_nonrepeatable · T7 可重复读（REPEATABLE READ）× 不可重复读 —— mon（窗口3（监控））：监控：服务端登记的事务隔离级别与快照
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t7_rr_nonrepeatable.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 3] 监控窗口身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 14] T1 的服务端隔离级别与快照版本
SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;
