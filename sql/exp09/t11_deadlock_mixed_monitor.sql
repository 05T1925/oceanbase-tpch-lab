-- t11_deadlock_mixed · T11 真死锁③：A 先 START TRANSACTION、B 先执行第一条 DML —— mon（窗口3（监控））：监控：事务表与死锁历史
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t11_deadlock_mixed.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 3] 监控窗口身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 13] 两事务的 tx_id 与开始时间（active_time）
SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;
-- [步骤 22] 最终值：谁的修改留下了
SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;
-- [步骤 23] test 租户的死锁历史（最近一次事件）
SELECT event_id, detector_id, report_time, cycle_idx, cycle_size, role, priority_level, priority, create_time, start_delay_us, module, visitor, object, extra_name1, extra_value1, extra_name2, extra_value2 FROM oceanbase.DBA_OB_DEADLOCK_EVENT_HISTORY ORDER BY report_time DESC, cycle_idx LIMIT 2;
