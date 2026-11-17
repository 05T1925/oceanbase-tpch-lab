-- t10_lock_tables · T10 加做：LOCK TABLES 是否真的锁表；LOCK IN SHARE MODE 是共享锁还是互斥锁；NOWAIT / WAIT n —— mon（窗口3（监控））：监控
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t10_lock_tables.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 3] 监控窗口身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 7] 锁视图
SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;
-- [步骤 12] T1 持有的锁模式
SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;
-- [步骤 20] 
SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (5, 6) ORDER BY s_suppkey;
