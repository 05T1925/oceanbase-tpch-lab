-- t11_lockwait_default · T11 锁等待超时：默认参数（ob_trx_lock_timeout = -1，语句超时 10 s） —— mon（窗口3（监控））：监控：SQL 审计与事务表
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t11_lockwait_default.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 3] 监控窗口身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 10] 等待前
SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;
-- [步骤 15] T2 的 tx_id 不变 → 事务存活
SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;
-- [步骤 16] 服务端 SQL 审计：被拒语句的耗时与内部错误码
SELECT sid, ret_code, ROUND(elapsed_time/1000000, 6) AS elapsed_s, retry_cnt, SUBSTR(query_sql,1,70) q FROM oceanbase.GV$OB_SQL_AUDIT WHERE sid = <窗口2 ID> AND query_sql LIKE 'UPDATE%' ORDER BY request_time DESC LIMIT 2;
-- [步骤 19] 最终：1 号 5756.94（T1 +1）、2 号 4034.68（T2 +2）
SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;
