SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- ============================================================================
-- T1 违反 CHECK 的 UPDATE（指导书 08 §2.1.1）—— 单会话，run_sql.sh -f 运行（含预期报错）
-- 表：e09_supplier（2000 行，余额 s_acctbal）。约束：s_acctbal >= -1000。
-- Step1 查 s_acctbal < 0（198 行）→ Step2 这些行减 100（其中 21 行会低于 -1000）→ Step3 再查。
-- (1) 自动提交模式；(2) 显式事务：失败语句前有一条合法修改，之后再改一行，分别以 COMMIT / ROLLBACK 结束。
-- 事务是否"存活"的证据：oceanbase.GV$OB_TRANSACTION_SCHEDULERS 中本会话（SESSION_ID = CONNECTION_ID()）的 TX_ID 前后不变。
-- ============================================================================
ALTER TABLE e09_supplier ADD CONSTRAINT ck_e09_supplier_acctbal CHECK (s_acctbal >= -1000);
SELECT constraint_name, check_clause FROM information_schema.CHECK_CONSTRAINTS WHERE constraint_schema = DATABASE() AND constraint_name = 'ck_e09_supplier_acctbal';

-- 观察用的三个量：负余额行（198 行）的计数/合计/校验和；1 号、2 号供应商的余额（作为"其他语句"的修改对象）
SELECT 'A0 基准' AS step, COUNT(*) AS neg_rows, SUM(s_acctbal) AS neg_sum, SUM(CRC32(CONCAT_WS('|', s_suppkey, s_acctbal))) AS neg_crc,
       SUM(s_acctbal < -900) AS will_violate FROM e09_supplier WHERE s_acctbal < 0;
SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;
SELECT s_suppkey, s_acctbal, s_acctbal - 100 AS after_minus_100 FROM e09_supplier WHERE s_acctbal < -900 ORDER BY s_acctbal;

-- ---------------------------------------------------------------------------
-- (1) 自动提交模式：三条普通语句
-- ---------------------------------------------------------------------------
SELECT 'A1 Step1（自动提交）' AS step, COUNT(*) AS neg_rows, SUM(s_acctbal) AS neg_sum, SUM(CRC32(CONCAT_WS('|', s_suppkey, s_acctbal))) AS neg_crc FROM e09_supplier WHERE s_acctbal < 0;
UPDATE e09_supplier SET s_acctbal = s_acctbal - 100 WHERE s_acctbal < 0;
SELECT 'A3 Step3（自动提交）' AS step, COUNT(*) AS neg_rows, SUM(s_acctbal) AS neg_sum, SUM(CRC32(CONCAT_WS('|', s_suppkey, s_acctbal))) AS neg_crc FROM e09_supplier WHERE s_acctbal < 0;
-- 对照：只改不越界的 177 行（在事务中，随后回滚）
START TRANSACTION;
UPDATE e09_supplier SET s_acctbal = s_acctbal - 100 WHERE s_acctbal < 0 AND s_acctbal >= -900;
SELECT 'A4 对照（未提交）' AS step, COUNT(*) AS neg_rows, SUM(s_acctbal) AS neg_sum FROM e09_supplier WHERE s_acctbal < 0;
ROLLBACK;

-- ---------------------------------------------------------------------------
-- (2a) 显式事务，以 COMMIT 结束
--   B1 合法修改：1 号 +1  → B2 越界 UPDATE（3819）→ B3 查：B1 的修改是否还在、负余额行是否被改
--   → B4 事务是否存活：同一 TX_ID；再改 2 号 +2 → COMMIT → B6 提交后的数据库状态
-- ---------------------------------------------------------------------------
START TRANSACTION;
SELECT 'B0 事务开始' AS step, @@autocommit, @@transaction_isolation;
UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1;
SELECT 'B1 合法修改之后' AS step, tx_id, state, isolation_level FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = CONNECTION_ID();
SELECT 'B1 Step1（事务中）' AS step, COUNT(*) AS neg_rows, SUM(s_acctbal) AS neg_sum, SUM(CRC32(CONCAT_WS('|', s_suppkey, s_acctbal))) AS neg_crc FROM e09_supplier WHERE s_acctbal < 0;
UPDATE e09_supplier SET s_acctbal = s_acctbal - 100 WHERE s_acctbal < 0;
SELECT 'B3 Step3（失败语句之后）' AS step, COUNT(*) AS neg_rows, SUM(s_acctbal) AS neg_sum, SUM(CRC32(CONCAT_WS('|', s_suppkey, s_acctbal))) AS neg_crc FROM e09_supplier WHERE s_acctbal < 0;
SELECT 'B3 1/2 号' AS step, s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;
SELECT 'B4 事务仍在？' AS step, tx_id, state, isolation_level FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = CONNECTION_ID();
UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 2;
SELECT 'B5 继续修改之后' AS step, s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;
COMMIT;
SELECT 'B6 COMMIT 之后（已无事务）' AS step, COUNT(*) AS sched_rows FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = CONNECTION_ID();
SELECT 'B6 1/2 号' AS step, s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;
SELECT 'B6 负余额行' AS step, COUNT(*) AS neg_rows, SUM(s_acctbal) AS neg_sum, SUM(CRC32(CONCAT_WS('|', s_suppkey, s_acctbal))) AS neg_crc FROM e09_supplier WHERE s_acctbal < 0;

-- ---------------------------------------------------------------------------
-- (2b) 显式事务，以 ROLLBACK 结束（起点为 2a 提交后的状态：1 号 5756.94、2 号 4034.68）
-- ---------------------------------------------------------------------------
START TRANSACTION;
UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 1;
UPDATE e09_supplier SET s_acctbal = s_acctbal - 100 WHERE s_acctbal < 0;
UPDATE e09_supplier SET s_acctbal = s_acctbal + 20 WHERE s_suppkey = 2;
SELECT 'C3 ROLLBACK 之前' AS step, s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;
ROLLBACK;
SELECT 'C4 ROLLBACK 之后' AS step, s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;
SELECT 'C4 负余额行' AS step, COUNT(*) AS neg_rows, SUM(s_acctbal) AS neg_sum, SUM(CRC32(CONCAT_WS('|', s_suppkey, s_acctbal))) AS neg_crc FROM e09_supplier WHERE s_acctbal < 0;

-- ---------------------------------------------------------------------------
-- (2c) 指导书写法：start transaction; … end;   —— END 不是 MySQL/OB 的事务语句
-- ---------------------------------------------------------------------------
START TRANSACTION;
UPDATE e09_supplier SET s_acctbal = s_acctbal + 100 WHERE s_suppkey = 1;
END;
SELECT 'D1 END 之后：事务还在吗' AS step, COUNT(*) AS sched_rows FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = CONNECTION_ID();
SELECT 'D1 1 号（本会话可见）' AS step, s_acctbal FROM e09_supplier WHERE s_suppkey = 1;
ROLLBACK;
SELECT 'D2 ROLLBACK 之后' AS step, s_acctbal FROM e09_supplier WHERE s_suppkey = 1;

-- 复原 1、2 号（按金表），整表与金表一致
UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal WHERE e.s_suppkey IN (1, 2);
SELECT 'Z 复原后与金表比较' AS step, (SELECT SUM(CRC32(CONCAT_WS('|', s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment))) FROM e09_supplier) AS copy_crc,
       (SELECT SUM(CRC32(CONCAT_WS('|', s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment))) FROM supplier) AS gold_crc;
