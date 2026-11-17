SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- ============================================================================
-- T5 保存点（指导书 08 §2.1.5）—— 单会话，run_sql.sh -f 运行（含预期报错）
-- 表：e09_part。新行用 p_partkey 40001～40006 作为标记（金表最大 40000），查询条件 p_partkey > 40000。
-- 指导书以 P_SIZE = 300 作标记，但它在 §2.1.6 自己规定 p_size ∈ [1, 50]，300 本身是非法数据；这里改用新主键作标记，
-- p_size 取合法值 30。
-- ============================================================================
SELECT 'A0 事务前' AS step, COUNT(*) AS n FROM e09_part WHERE p_partkey > 40000;

-- (A) 指导书的事务结构：查询 → 插入 → SAVEPOINT sp → 删除 → ROLLBACK TO sp → COMMIT → 查询
START TRANSACTION;
SELECT 'A1 Step1' AS step, COUNT(*) AS n FROM e09_part WHERE p_partkey > 40000;
INSERT INTO e09_part VALUES (40001, 'p4 savepoint part', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 30, 'SM BOX', 901.00, 'T5-A inserted');
SAVEPOINT sp;
DELETE FROM e09_part WHERE p_partkey = 40001;
SELECT 'A4 删除后' AS step, COUNT(*) AS n FROM e09_part WHERE p_partkey > 40000;
ROLLBACK TO SAVEPOINT sp;
SELECT 'A5 回滚到 sp 后' AS step, p_partkey, p_size, p_comment FROM e09_part WHERE p_partkey > 40000;
COMMIT;
SELECT 'A7 提交后' AS step, p_partkey, p_size, p_comment FROM e09_part WHERE p_partkey > 40000;

-- (B) 三个位置的保存点：插入前 sp0 / 插入后 sp1 / 删除后 sp2，依次回滚到不同点
START TRANSACTION;
SAVEPOINT sp0;
INSERT INTO e09_part VALUES (40002, 'p4 savepoint part', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 30, 'SM BOX', 902.00, 'T5-B inserted');
INSERT INTO e09_part VALUES (40003, 'p4 savepoint part', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 30, 'SM BOX', 903.00, 'T5-B inserted');
SAVEPOINT sp1;
DELETE FROM e09_part WHERE p_partkey = 40001;
SAVEPOINT sp2;
UPDATE e09_part SET p_retailprice = p_retailprice + 1000 WHERE p_partkey = 40002;
SELECT 'B1 全部执行后' AS step, p_partkey, p_retailprice FROM e09_part WHERE p_partkey > 40000 ORDER BY p_partkey;
ROLLBACK TO SAVEPOINT sp2;
SELECT 'B2 回滚到 sp2（撤销 UPDATE）' AS step, p_partkey, p_retailprice FROM e09_part WHERE p_partkey > 40000 ORDER BY p_partkey;
ROLLBACK TO SAVEPOINT sp1;
SELECT 'B3 回滚到 sp1（撤销 DELETE）' AS step, p_partkey, p_retailprice FROM e09_part WHERE p_partkey > 40000 ORDER BY p_partkey;
ROLLBACK TO SAVEPOINT sp2;
SELECT 'B4 sp2 已随回滚到 sp1 被删除（上一句应报 1305）' AS step;
ROLLBACK TO SAVEPOINT sp0;
SELECT 'B5 回滚到 sp0（撤销两条 INSERT）' AS step, p_partkey, p_retailprice FROM e09_part WHERE p_partkey > 40000 ORDER BY p_partkey;
INSERT INTO e09_part VALUES (40004, 'p4 savepoint part', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 30, 'SM BOX', 904.00, 'T5-B after sp0');
COMMIT;
SELECT 'B7 提交后' AS step, p_partkey, p_retailprice, p_comment FROM e09_part WHERE p_partkey > 40000 ORDER BY p_partkey;

-- (C) RELEASE SAVEPOINT：只删除保存点本身，不撤销任何修改
START TRANSACTION;
INSERT INTO e09_part VALUES (40005, 'p4 savepoint part', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 30, 'SM BOX', 905.00, 'T5-C');
SAVEPOINT sp_r;
INSERT INTO e09_part VALUES (40006, 'p4 savepoint part', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 30, 'SM BOX', 906.00, 'T5-C');
RELEASE SAVEPOINT sp_r;
ROLLBACK TO SAVEPOINT sp_r;
SELECT 'C1 RELEASE 后再回滚到 sp_r（上一句应报 1305）' AS step, p_partkey FROM e09_part WHERE p_partkey > 40000 ORDER BY p_partkey;
COMMIT;
SELECT 'C2 提交后：40005、40006 都在' AS step, p_partkey FROM e09_part WHERE p_partkey > 40000 ORDER BY p_partkey;

-- (D) 指导书写法：SAVE TRANSACTION savepoint_name / ROLLBACK savepoint_name（SQL Server 语法）
START TRANSACTION;
SAVE TRANSACTION sp_x;
INSERT INTO e09_part VALUES (40007, 'p4 savepoint part', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 30, 'SM BOX', 907.00, 'T5-D');
ROLLBACK sp_x;
SELECT 'D1 两句都报 1064 后，事务仍在、40007 仍可见' AS step, p_partkey FROM e09_part WHERE p_partkey = 40007;
ROLLBACK;
SELECT 'D2 ROLLBACK 后' AS step, COUNT(*) AS n FROM e09_part WHERE p_partkey = 40007;

-- (E) 回滚到保存点会释放保存点之后加的行锁（指导书 §1.2.5.5）：本会话自查 GV$OB_LOCKS
START TRANSACTION;
UPDATE e09_part SET p_retailprice = p_retailprice + 1 WHERE p_partkey = 1;
SAVEPOINT sp_lock;
UPDATE e09_part SET p_retailprice = p_retailprice + 1 WHERE p_partkey = 2;
SELECT 'E1 两行都被锁' AS step, l.type, l.id2, l.lmode FROM oceanbase.GV$OB_LOCKS l
  JOIN oceanbase.GV$OB_TRANSACTION_SCHEDULERS s ON s.tx_id = l.trans_id
 WHERE s.session_id = CONNECTION_ID() AND l.type = 'TR' ORDER BY l.id2;
ROLLBACK TO SAVEPOINT sp_lock;
SELECT 'E2 回滚到 sp_lock 后' AS step, l.type, l.id2, l.lmode FROM oceanbase.GV$OB_LOCKS l
  JOIN oceanbase.GV$OB_TRANSACTION_SCHEDULERS s ON s.tx_id = l.trans_id
 WHERE s.session_id = CONNECTION_ID() AND l.type = 'TR' ORDER BY l.id2;
ROLLBACK;

-- (F) COMMIT / ROLLBACK 删除所有保存点（指导书 §1.2.1 (5)）
START TRANSACTION;
SAVEPOINT sp_f;
COMMIT;
START TRANSACTION;
ROLLBACK TO SAVEPOINT sp_f;
ROLLBACK;

-- 清理并核对 e09_part 与金表一致
DELETE FROM e09_part WHERE p_partkey > 40000;
SELECT 'Z 清理后与金表比较' AS step,
       (SELECT SUM(CRC32(CONCAT_WS('|', p_partkey, p_name, p_mfgr, p_brand, p_type, p_size, p_container, p_retailprice, p_comment))) FROM e09_part) AS copy_crc,
       (SELECT SUM(CRC32(CONCAT_WS('|', p_partkey, p_name, p_mfgr, p_brand, p_type, p_size, p_container, p_retailprice, p_comment))) FROM part) AS gold_crc;
