-- t10_row_lock · T10 锁粒度：FOR UPDATE 只锁满足条件的行；同行不同列也互斥 —— mon（窗口3（监控））：监控
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t10_row_lock.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 3] 监控窗口身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 6] 两组行的规模
SELECT s_nationkey, COUNT(*) AS n, MIN(s_suppkey) AS min_key, MAX(s_suppkey) AS max_key FROM e09_supplier WHERE s_nationkey IN (5, 6) GROUP BY s_nationkey ORDER BY s_nationkey;
-- [步骤 9] T1 持有的锁：TR 行锁的个数
SELECT trans_id, type, lmode, COUNT(*) AS n, MIN(id2) AS sample_rowkey FROM oceanbase.GV$OB_LOCKS GROUP BY trans_id, type, lmode;
