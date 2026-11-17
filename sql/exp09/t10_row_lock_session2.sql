-- t10_row_lock · T10 锁粒度：FOR UPDATE 只锁满足条件的行；同行不同列也互斥 —— s2（窗口2）：事务 T2（自动提交的单条语句）
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t10_row_lock.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 2] 窗口2 身份
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 5] T2 用自动提交单条语句：其锁等待只受语句超时约束（见 t11_lockwait_autocommit），设 3 s 便于逐条观察
SET ob_query_timeout = 3000000;
-- [步骤 10] ① 锁另一组行（自动提交，语句结束即释放）：不阻塞
SELECT s_suppkey FROM e09_supplier WHERE s_nationkey = 6 FOR UPDATE;
-- [步骤 11] 取一个不在 nationkey=5 的行
SELECT s_suppkey FROM e09_supplier WHERE s_nationkey <> 5 ORDER BY s_suppkey LIMIT 1;
-- [步骤 12] 预期：影响 1 行；② 更新未被锁的行：不阻塞
UPDATE e09_supplier SET s_acctbal = s_acctbal + 0.01 WHERE s_suppkey = 1;
-- [步骤 13] 
SELECT MIN(s_suppkey) FROM e09_supplier WHERE s_nationkey = 5;
-- [步骤 14] 预期阻塞；预期：报错 1205；③ 更新被锁的行：阻塞约 3 s 后 1205
UPDATE e09_supplier SET s_acctbal = s_acctbal + 0.01 WHERE s_suppkey = <上一步的 MIN>;
-- [步骤 15] 预期阻塞；预期：报错 1205；④ 同一行的另一列：同样互斥
UPDATE e09_supplier SET s_comment = 'other column' WHERE s_suppkey = <同上>;
-- [步骤 16] ⑤ 普通读不加锁：不阻塞（MVCC）
SELECT s_acctbal, s_comment FROM e09_supplier WHERE s_suppkey = <同上>;
