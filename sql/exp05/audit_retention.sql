SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 5 章 · SQL 审计的保留范围（解释 run_oceanbase_20261117_142304.log 第 1 轮 ② 的服务端审计只剩 111 条 INSERT）。
-- GV$OB_SQL_AUDIT 是内存中的环形队列（租户内存的 ob_sql_audit_percentage %），满了以后从最旧的记录开始成批淘汰。
-- 若最早一条记录的时间晚于某次运行的开始时间，说明那次运行更早的记录已被淘汰。
SHOW VARIABLES LIKE 'ob_sql_audit_percentage';
SHOW VARIABLES LIKE 'ob_enable_sql_audit';
SELECT COUNT(*) AS records, USEC_TO_TIME(MIN(request_time)) AS oldest, USEC_TO_TIME(MAX(request_time)) AS newest
FROM oceanbase.GV$OB_SQL_AUDIT;
-- OceanBase 驱动那次运行（14:23:04 开始）各会话的 INSERT INTO e05_batch 记录：最早一条的时间
SELECT sid, COUNT(*) AS stmts, SUM(affected_rows) AS rows_affected, USEC_TO_TIME(MIN(request_time)) AS first_seen, USEC_TO_TIME(MAX(request_time)) AS last_seen
FROM oceanbase.GV$OB_SQL_AUDIT WHERE query_sql LIKE 'INSERT INTO e05_batch%' GROUP BY sid ORDER BY MIN(request_time);
