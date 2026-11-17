-- t11_case1_rr_forupdate_insert · T11 选做：指导书 §2.3.1 情况(1)——RR 下 FOR UPDATE 不存在的行后双方插入 —— mon（窗口3（监控））：监控
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t11_case1_rr_forupdate_insert.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 3] 监控窗口身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 14] 两次 FOR UPDATE 后锁视图：不存在的行没有锁（无间隙锁）
SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;
-- [步骤 17] T2 等待 T1 新插入的行
SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;
-- [步骤 22] 
SELECT s_suppkey, s_comment FROM e09_supplier WHERE s_suppkey = 2100;
