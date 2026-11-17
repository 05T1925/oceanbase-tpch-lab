SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- ============================================================================
-- T10 用户可用的锁语法探针 —— 单会话，run_sql.sh -f 运行
-- 指导书 §1.2.5.2："OceanBase 不支持表锁，只支持行锁，且只存在互斥行锁"。逐条试 MySQL / Oracle 风格的锁语句，
-- 能执行的再查本会话在 GV$OB_LOCKS 中的锁（会话 → tx_id 经 GV$OB_TRANSACTION_SCHEDULERS 对应）。
-- 是否真正阻塞其他会话见 logs/exp09/t10_lock_tables.md。
-- ============================================================================
-- ① MySQL 表锁
LOCK TABLES e09_supplier WRITE;
SELECT 'L1 LOCK TABLES 之后' AS step, COUNT(*) AS my_locks FROM oceanbase.GV$OB_LOCKS l JOIN oceanbase.GV$OB_TRANSACTION_SCHEDULERS s ON s.tx_id = l.trans_id WHERE s.session_id = CONNECTION_ID();
UNLOCK TABLES;
LOCK TABLES e09_supplier READ;
UNLOCK TABLES;
-- ② Oracle 风格表锁
LOCK TABLE e09_supplier IN EXCLUSIVE MODE;
-- ③ 共享锁读：FOR SHARE（MySQL 8.0）、LOCK IN SHARE MODE（MySQL 5.7）
START TRANSACTION;
SELECT 'S1 FOR SHARE' AS step, s_acctbal FROM e09_supplier WHERE s_suppkey = 1 FOR SHARE;
SELECT 'S2 LOCK IN SHARE MODE' AS step, s_acctbal FROM e09_supplier WHERE s_suppkey = 1 LOCK IN SHARE MODE;
SELECT 'S3 本会话持有的锁' AS step, l.type, l.id2, l.lmode FROM oceanbase.GV$OB_LOCKS l JOIN oceanbase.GV$OB_TRANSACTION_SCHEDULERS s ON s.tx_id = l.trans_id WHERE s.session_id = CONNECTION_ID();
ROLLBACK;
-- ④ FOR UPDATE 的变体：NOWAIT / WAIT n / SKIP LOCKED
START TRANSACTION;
SELECT 'U1 FOR UPDATE' AS step, s_acctbal FROM e09_supplier WHERE s_suppkey = 1 FOR UPDATE;
SELECT 'U2 FOR UPDATE NOWAIT' AS step, s_acctbal FROM e09_supplier WHERE s_suppkey = 2 FOR UPDATE NOWAIT;
SELECT 'U3 FOR UPDATE WAIT 1' AS step, s_acctbal FROM e09_supplier WHERE s_suppkey = 3 FOR UPDATE WAIT 1;
SELECT 'U4 FOR UPDATE SKIP LOCKED' AS step, s_acctbal FROM e09_supplier WHERE s_suppkey = 4 FOR UPDATE SKIP LOCKED;
SELECT 'U5 本会话持有的锁' AS step, l.type, l.id2, l.lmode FROM oceanbase.GV$OB_LOCKS l JOIN oceanbase.GV$OB_TRANSACTION_SCHEDULERS s ON s.tx_id = l.trans_id WHERE s.session_id = CONNECTION_ID() ORDER BY l.type, l.id2;
ROLLBACK;
