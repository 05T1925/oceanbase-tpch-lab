-- t4_insert_delete · T4 多条 insert/delete：自动提交 vs 显式事务（指导书 §2.1.4） —— s1（窗口1）：执行 查询→插入→删除→查询
-- 由 scripts/txn_harness.py 生成，勿手改。人工复现：按 logs/exp09/t4_insert_delete.md 末尾表格的步骤号，
-- 在对应窗口逐条粘贴执行（不要整份粘贴）；阻塞的语句会停住，按表格切到另一窗口继续。
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- [步骤 0] 准备数据（自动提交）
DELETE FROM e09_customer WHERE c_custkey > 30000;
UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment;
-- [步骤 1] 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别
SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;
-- [步骤 3] 预期：= 23；(1) 自动提交模式 Step1
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990;
-- [步骤 4] 预期：影响 1 行；Step2 插入（立即提交）
INSERT INTO e09_customer (c_custkey, c_name, c_address, c_nationkey, c_phone, c_acctbal, c_mktsegment, c_comment) VALUES (30001, 'Customer#000030001', 'p4 t4 addr', 0, '10-000-000-0001', -995.00, 'BUILDING', 'p4 t4 insert/delete');
-- [步骤 6] 预期：影响 1 行；Step3 删除（立即提交）
DELETE FROM e09_customer WHERE c_custkey = 30001;
-- [步骤 7] 预期：= 23；Step4
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990;
-- [步骤 8] (2) 显式事务
START TRANSACTION;
-- [步骤 9] 预期：= 23；Step1
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990;
-- [步骤 10] 预期：影响 1 行；Step2 插入（未提交）
INSERT INTO e09_customer (c_custkey, c_name, c_address, c_nationkey, c_phone, c_acctbal, c_mktsegment, c_comment) VALUES (30001, 'Customer#000030001', 'p4 t4 addr', 0, '10-000-000-0001', -995.00, 'BUILDING', 'p4 t4 insert/delete');
-- [步骤 11] 预期：= 24；本事务内看得到
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990;
-- [步骤 13] 预期：影响 1 行；Step3 删除
DELETE FROM e09_customer WHERE c_custkey = 30001;
-- [步骤 14] 预期：= 23；Step4
SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990;
-- [步骤 15] 
COMMIT;
-- [收尾] 清理
DELETE FROM e09_customer WHERE c_custkey > 30000;
UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment;
