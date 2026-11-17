SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT CONNECTION_ID(), @@autocommit, @@transaction_isolation;
-- ============================================================================
-- T6 事务内某条语句失败对其余语句的影响（指导书 08 §2.1.6）—— 单会话，run_sql.sh -f 运行
-- 表：e09_part，约束 CHECK (p_size BETWEEN 1 AND 50)。新行主键 40011～40018。
-- 事务是否存活：GV$OB_TRANSACTION_SCHEDULERS 中本会话的 tx_id 在失败前后不变。
-- 锁等待超时 1205、死锁 1213、语句超时 4012、事务超时、空闲超时等需要两个会话的失败类型见 logs/exp09/t11_*.md、t6_*.md。
-- ============================================================================
ALTER TABLE e09_part ADD CONSTRAINT ck_e09_part_size CHECK (p_size BETWEEN 1 AND 50);
SELECT constraint_name, check_clause FROM information_schema.CHECK_CONSTRAINTS WHERE constraint_schema = DATABASE() AND constraint_name = 'ck_e09_part_size';
SELECT 'A0 事务前' AS step, COUNT(*) AS n FROM e09_part WHERE p_partkey > 40000;

-- (A) 指导书要求：一个显式事务里依次插入 p_size = 30 与 60，再 COMMIT
START TRANSACTION;
INSERT INTO e09_part VALUES (40011, 'p4 t6 part', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 30, 'SM BOX', 911.00, 'T6-A size 30');
SELECT 'A1 插入 30 之后' AS step, tx_id, state FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = CONNECTION_ID();
INSERT INTO e09_part VALUES (40012, 'p4 t6 part', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 60, 'SM BOX', 912.00, 'T6-A size 60');
SELECT 'A2 插入 60 失败之后' AS step, tx_id, state FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = CONNECTION_ID();
SELECT 'A2 事务内可见' AS step, p_partkey, p_size FROM e09_part WHERE p_partkey > 40000 ORDER BY p_partkey;
COMMIT;
SELECT 'A3 COMMIT 后' AS step, p_partkey, p_size, p_comment FROM e09_part WHERE p_partkey > 40000 ORDER BY p_partkey;

-- (B) 变体：主键重复 1062 —— 失败后继续执行下一条
START TRANSACTION;
INSERT INTO e09_part VALUES (40013, 'p4 t6 part', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 20, 'SM BOX', 913.00, 'T6-B');
INSERT INTO e09_part VALUES (40011, 'p4 t6 part', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 20, 'SM BOX', 911.00, 'T6-B duplicate');
INSERT INTO e09_part VALUES (40014, 'p4 t6 part', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 20, 'SM BOX', 914.00, 'T6-B after 1062');
SELECT 'B1 失败后继续' AS step, tx_id, state FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = CONNECTION_ID();
COMMIT;
SELECT 'B2 COMMIT 后' AS step, p_partkey, p_size, p_comment FROM e09_part WHERE p_partkey > 40000 ORDER BY p_partkey;

-- (C) 一条多行 INSERT 中只有一行违规：整条语句的所有行都不写入，但事务继续
START TRANSACTION;
INSERT INTO e09_part VALUES (40015, 'p4 t6 part', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 20, 'SM BOX', 915.00, 'T6-C ok row'),
                            (40016, 'p4 t6 part', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 70, 'SM BOX', 916.00, 'T6-C bad row');
SELECT 'C1 多行语句失败后' AS step, COUNT(*) AS n_40015_40016 FROM e09_part WHERE p_partkey IN (40015, 40016);
COMMIT;

-- (D) 语句失败后由应用选择 ROLLBACK：之前成功的语句也一并撤销
START TRANSACTION;
INSERT INTO e09_part VALUES (40017, 'p4 t6 part', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 30, 'SM BOX', 917.00, 'T6-D');
INSERT INTO e09_part VALUES (40018, 'p4 t6 part', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 60, 'SM BOX', 918.00, 'T6-D bad');
ROLLBACK;
SELECT 'D1 ROLLBACK 后' AS step, COUNT(*) AS n_40017 FROM e09_part WHERE p_partkey = 40017;

-- (E) 指导书的示例语义在 e09_part 上：插入一行 + 对一批行做会越界的 UPDATE，再 COMMIT
START TRANSACTION;
INSERT INTO e09_part VALUES (40019, 'p4 t6 part', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 7, 'SM BOX', 919.00, 'T6-E');
SELECT 'E0 将被 UPDATE 的行' AS step, COUNT(*) AS n, SUM(p_size - 8 < 1) AS would_violate FROM e09_part WHERE p_size < 10;
UPDATE e09_part SET p_size = p_size - 8 WHERE p_size < 10;
COMMIT;
SELECT 'E1 COMMIT 后' AS step, (SELECT COUNT(*) FROM e09_part WHERE p_partkey = 40019) AS inserted_row, (SELECT COUNT(*) FROM e09_part WHERE p_size < 10) AS size_lt_10;

-- 清理：删除新行与约束，核对与金表一致
DELETE FROM e09_part WHERE p_partkey > 40000;
ALTER TABLE e09_part DROP CONSTRAINT ck_e09_part_size;
SELECT 'Z 清理后' AS step, (SELECT COUNT(*) FROM information_schema.CHECK_CONSTRAINTS WHERE constraint_schema = DATABASE() AND constraint_name = 'ck_e09_part_size') AS ck_left,
       (SELECT SUM(CRC32(CONCAT_WS('|', p_partkey, p_name, p_mfgr, p_brand, p_type, p_size, p_container, p_retailprice, p_comment))) FROM e09_part) AS copy_crc,
       (SELECT SUM(CRC32(CONCAT_WS('|', p_partkey, p_name, p_mfgr, p_brand, p_type, p_size, p_container, p_retailprice, p_comment))) FROM part) AS gold_crc;
