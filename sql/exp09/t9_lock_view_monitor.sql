-- t9_lock_view · T9 观察加锁信息：GV$OB_LOCKS 在持锁、等待、提交三个时刻 —— mon（窗口3（监控））：监控（test 租户，自动提交）
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t9_lock_view.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 3] 监控窗口身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 6] ① 实验前：无锁
SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;
-- [步骤 7] e09_supplier 的 tablet_id
SELECT table_name, table_id, tablet_id FROM oceanbase.DBA_OB_TABLE_LOCATIONS WHERE database_name = DATABASE() AND table_name = 'e09_supplier';
-- [步骤 10] ② T1 持锁
SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;
-- [步骤 11] trans_id ↔ 会话
SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;
-- [步骤 14] ③ T2 等待中（全部）
SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;
-- [步骤 15] ③ 任务卡给出的阻塞现场查询
SELECT tenant_id, trans_id, type, id1, id2, lmode, request, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS WHERE block = 1 ORDER BY trans_id;
-- [步骤 16] 
SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;
-- [步骤 19] ④ T1 提交后：T2 持锁
SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;
-- [步骤 21] ⑤ 全部提交：锁消失
SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;
-- [步骤 22] 预期：= 4195.40
SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 3;
