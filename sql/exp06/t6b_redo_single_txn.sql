SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- ============================================================================
-- 第 6 章 · T6-② A：用 LSN 增量证明"先写日志"——一个事务插入 1 万行（test 租户，副本 e06_redo_test）
--   bash scripts/run_sql.sh sql/exp06/t6b_redo_single_txn.sql
--   快照 = 同一会话内读 GV$OB_LOG_STAT（LS 1001 / LS 1 的 end_lsn、begin_lsn、base_lsn）+ GV$OB_UNITS（日志盘已用）
--        + GV$OB_MEMSTORE。clog 文件是预分配的，du 不会变，只能看 LSN。
--   S0 → SLEEP(10)（空闲对照：后台每秒写多少日志）→ S1 → 一个事务 INSERT … SELECT 1 万行 → COMMIT → S2 → 再空闲 10 s → S3
--   行内容：id = o_orderkey（前 1 万个订单号，只读金表 orders）、k = id % 100、v = RPAD(id, 100, 'x')（恰 100 字符）、d 固定日期。
--   B / C（1 万条单行 INSERT：一个事务 vs 逐条自动提交）见 sql/exp06/t6c_row_inserts.sh。
-- ============================================================================
SET ob_query_timeout = 600000000;
DROP TABLE IF EXISTS e06_redo_test;
CREATE TABLE e06_redo_test (id INT PRIMARY KEY, k INT NOT NULL, v VARCHAR(100) NOT NULL, d DATE NOT NULL);

SELECT 'S0 idle-start' AS snap, NOW(6) AS t_bj,
       (SELECT end_lsn FROM oceanbase.GV$OB_LOG_STAT WHERE ls_id = 1001) AS ls1001_end,
       (SELECT end_lsn FROM oceanbase.GV$OB_LOG_STAT WHERE ls_id = 1) AS ls1_end,
       (SELECT begin_lsn FROM oceanbase.GV$OB_LOG_STAT WHERE ls_id = 1001) AS ls1001_begin,
       (SELECT base_lsn FROM oceanbase.GV$OB_LOG_STAT WHERE ls_id = 1001) AS ls1001_base,
       (SELECT log_disk_in_use FROM oceanbase.GV$OB_UNITS) AS in_use,
       (SELECT ROUND(100 * log_disk_in_use / log_disk_size, 2) FROM oceanbase.GV$OB_UNITS) AS used_pct,
       (SELECT memstore_used FROM oceanbase.GV$OB_MEMSTORE) AS memstore_used,
       (SELECT freeze_cnt FROM oceanbase.GV$OB_MEMSTORE) AS freeze_cnt;
SELECT SLEEP(10) AS idle_10s;
SELECT 'S1 idle-end/A-start' AS snap, NOW(6) AS t_bj,
       (SELECT end_lsn FROM oceanbase.GV$OB_LOG_STAT WHERE ls_id = 1001) AS ls1001_end,
       (SELECT end_lsn FROM oceanbase.GV$OB_LOG_STAT WHERE ls_id = 1) AS ls1_end,
       (SELECT begin_lsn FROM oceanbase.GV$OB_LOG_STAT WHERE ls_id = 1001) AS ls1001_begin,
       (SELECT base_lsn FROM oceanbase.GV$OB_LOG_STAT WHERE ls_id = 1001) AS ls1001_base,
       (SELECT log_disk_in_use FROM oceanbase.GV$OB_UNITS) AS in_use,
       (SELECT ROUND(100 * log_disk_in_use / log_disk_size, 2) FROM oceanbase.GV$OB_UNITS) AS used_pct,
       (SELECT memstore_used FROM oceanbase.GV$OB_MEMSTORE) AS memstore_used,
       (SELECT freeze_cnt FROM oceanbase.GV$OB_MEMSTORE) AS freeze_cnt;
START TRANSACTION;
INSERT INTO e06_redo_test (id, k, v, d)
SELECT o_orderkey, o_orderkey % 100, RPAD(o_orderkey, 100, 'x'), DATE '2020-01-01'
  FROM orders ORDER BY o_orderkey LIMIT 10000;
SELECT 'A in-txn (before COMMIT)' AS snap, NOW(6) AS t_bj,
       (SELECT end_lsn FROM oceanbase.GV$OB_LOG_STAT WHERE ls_id = 1001) AS ls1001_end;
COMMIT;
SELECT 'S2 A-end' AS snap, NOW(6) AS t_bj,
       (SELECT end_lsn FROM oceanbase.GV$OB_LOG_STAT WHERE ls_id = 1001) AS ls1001_end,
       (SELECT end_lsn FROM oceanbase.GV$OB_LOG_STAT WHERE ls_id = 1) AS ls1_end,
       (SELECT begin_lsn FROM oceanbase.GV$OB_LOG_STAT WHERE ls_id = 1001) AS ls1001_begin,
       (SELECT base_lsn FROM oceanbase.GV$OB_LOG_STAT WHERE ls_id = 1001) AS ls1001_base,
       (SELECT log_disk_in_use FROM oceanbase.GV$OB_UNITS) AS in_use,
       (SELECT ROUND(100 * log_disk_in_use / log_disk_size, 2) FROM oceanbase.GV$OB_UNITS) AS used_pct,
       (SELECT memstore_used FROM oceanbase.GV$OB_MEMSTORE) AS memstore_used,
       (SELECT freeze_cnt FROM oceanbase.GV$OB_MEMSTORE) AS freeze_cnt;
SELECT SLEEP(10) AS idle_10s;
SELECT 'S3 idle-end' AS snap, NOW(6) AS t_bj,
       (SELECT end_lsn FROM oceanbase.GV$OB_LOG_STAT WHERE ls_id = 1001) AS ls1001_end,
       (SELECT end_lsn FROM oceanbase.GV$OB_LOG_STAT WHERE ls_id = 1) AS ls1_end,
       (SELECT begin_lsn FROM oceanbase.GV$OB_LOG_STAT WHERE ls_id = 1001) AS ls1001_begin,
       (SELECT base_lsn FROM oceanbase.GV$OB_LOG_STAT WHERE ls_id = 1001) AS ls1001_base,
       (SELECT log_disk_in_use FROM oceanbase.GV$OB_UNITS) AS in_use,
       (SELECT ROUND(100 * log_disk_in_use / log_disk_size, 2) FROM oceanbase.GV$OB_UNITS) AS used_pct,
       (SELECT memstore_used FROM oceanbase.GV$OB_MEMSTORE) AS memstore_used,
       (SELECT freeze_cnt FROM oceanbase.GV$OB_MEMSTORE) AS freeze_cnt;
SELECT COUNT(*) AS rows_a, MIN(id), MAX(id), SUM(LENGTH(v)) AS v_bytes, AVG(LENGTH(v)) AS v_avg FROM e06_redo_test;
