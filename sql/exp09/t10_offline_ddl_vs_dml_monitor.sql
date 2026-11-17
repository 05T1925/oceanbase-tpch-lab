-- t10_offline_ddl_vs_dml · T10 加做（对照）：T1 持有行锁时另一会话执行离线 DDL（DROP COLUMN） —— mon（窗口3（监控））：监控
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t10_offline_ddl_vs_dml.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 3] 监控窗口身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 8] DDL 之前
SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;
-- [步骤 10] DDL 发出后
SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;
-- [步骤 11] 
SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;
-- [步骤 15] T1 的两次修改是否都在
SELECT n_nationkey, n_name FROM e09_nation WHERE n_nationkey IN (1, 2) ORDER BY n_nationkey;
-- [步骤 16] DDL 是否完成
SELECT COUNT(*) AS has_n_comment FROM information_schema.COLUMNS WHERE table_schema = DATABASE() AND table_name = 'e09_nation' AND column_name = 'n_comment';
