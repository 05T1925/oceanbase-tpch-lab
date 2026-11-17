-- t2_lock_truncate_same · T2.3 可选：T1 在 p2 持有行锁时，另一会话 TRUNCATE PARTITION p2（同一分区）；DDL 等待期间第三个会话改 p4 —— mon（窗口3（监控））：监控：锁视图 / tablet / 事务
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp07/t2_lock_truncate_same.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 4] 监控窗口身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 5] 各分区的 tablet_id（锁视图 TM 行的 ID1 就是 tablet_id）
SELECT partition_name, tablet_id FROM oceanbase.DBA_OB_TABLE_LOCATIONS WHERE database_name = DATABASE() AND table_name = 'e07_plock' AND index_name IS NULL ORDER BY partition_name;
-- [步骤 10] DDL 之前：T1 持有的锁
SELECT trans_id, type, id1, id2, lmode, request, ROUND(ctime/1000000, 1) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;
-- [步骤 13] DDL 发出后：锁视图里有没有 DDL 的请求
SELECT trans_id, type, id1, id2, lmode, request, ROUND(ctime/1000000, 1) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;
-- [步骤 14] 
SELECT session_id, tx_id, state, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;
-- [步骤 18] DDL 之后的分区
SELECT GROUP_CONCAT(partition_name ORDER BY partition_ordinal_position) AS parts FROM information_schema.PARTITIONS WHERE table_schema = DATABASE() AND table_name = 'e07_plock';
-- [步骤 19] DDL 之后各分区行数、100 号的注释
SELECT SUM(o_orderkey < 100) AS k_0_99, SUM(o_orderkey BETWEEN 100 AND 199) AS k_100_199, SUM(o_orderkey BETWEEN 200 AND 299) AS k_200_299, SUM(o_orderkey BETWEEN 300 AND 399) AS k_300_399, COUNT(*) AS total, MAX(CASE WHEN o_orderkey = 100 THEN o_comment END) AS k100_comment, MAX(CASE WHEN o_orderkey = 320 THEN o_comment END) AS k320_comment FROM e07_plock;
