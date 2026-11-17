-- 第 4 章 · T5-1c 原生"插入查重"语句对照：INSERT … ON DUPLICATE KEY UPDATE（改已有行）vs REPLACE INTO（先删后插）
--   用 e04_part 上的三个审计触发器（AFTER INSERT / UPDATE / DELETE → e04_part_audit）看每条语句实际做了什么；
--   再用两张引用 e04_part 的子表看外键的反应：e04_part_child_r（RESTRICT）、e04_part_child_c（ON DELETE CASCADE）
-- 运行：bash scripts/run_sql.sh -f sql/exp04/t5c_odku_vs_replace_err.sql（前置：t5b；-f：R03 预期报 1451）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

DROP TABLE IF EXISTS e04_part_child_r;
DROP TABLE IF EXISTS e04_part_child_c;
DROP TABLE IF EXISTS e04_part_audit;
CREATE TABLE e04_part_audit (audit_id BIGINT NOT NULL AUTO_INCREMENT PRIMARY KEY, op CHAR(1) NOT NULL, p_partkey INT NOT NULL, note VARCHAR(30));
CREATE TABLE e04_part_child_r (id INT PRIMARY KEY, p_partkey INT NOT NULL,
  CONSTRAINT fk_e04_part_child_r FOREIGN KEY (p_partkey) REFERENCES e04_part (p_partkey));
CREATE TABLE e04_part_child_c (id INT PRIMARY KEY, p_partkey INT NOT NULL,
  CONSTRAINT fk_e04_part_child_c FOREIGN KEY (p_partkey) REFERENCES e04_part (p_partkey) ON DELETE CASCADE);
INSERT INTO e04_part_child_r VALUES (1, 5);
INSERT INTO e04_part_child_c VALUES (1, 6), (2, 6);

DROP TRIGGER IF EXISTS trg_e04_part_audit_ai;
DROP TRIGGER IF EXISTS trg_e04_part_audit_au;
DROP TRIGGER IF EXISTS trg_e04_part_audit_ad;
DELIMITER $$
CREATE TRIGGER trg_e04_part_audit_ai AFTER INSERT ON e04_part FOR EACH ROW
BEGIN
  INSERT INTO e04_part_audit (op, p_partkey, note) VALUES ('I', NEW.p_partkey, NEW.p_comment);
END$$
CREATE TRIGGER trg_e04_part_audit_au AFTER UPDATE ON e04_part FOR EACH ROW
BEGIN
  INSERT INTO e04_part_audit (op, p_partkey, note) VALUES ('U', NEW.p_partkey, NEW.p_comment);
END$$
CREATE TRIGGER trg_e04_part_audit_ad AFTER DELETE ON e04_part FOR EACH ROW
BEGIN
  INSERT INTO e04_part_audit (op, p_partkey, note) VALUES ('D', OLD.p_partkey, OLD.p_comment);
END$$
DELIMITER ;
SHOW TRIGGERS LIKE 'e04_part';

-- ===== INSERT … ON DUPLICATE KEY UPDATE =====
SELECT 'O01 ODKU existing key 3 (update in place)' AS case_id;
INSERT INTO e04_part VALUES (3, 'odku name', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 3, 'SM BOX', 903.00, 'o01')
  ON DUPLICATE KEY UPDATE p_retailprice = VALUES(p_retailprice), p_comment = VALUES(p_comment);
SELECT 'O02 ODKU new key 40003 (plain insert)' AS case_id;
INSERT INTO e04_part VALUES (40003, 'odku new', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 3, 'SM BOX', 903.00, 'o02')
  ON DUPLICATE KEY UPDATE p_retailprice = VALUES(p_retailprice), p_comment = VALUES(p_comment);
SELECT 'O03 ODKU existing key 3 with identical values (no change)' AS case_id;
INSERT INTO e04_part VALUES (3, 'odku name', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 3, 'SM BOX', 903.00, 'o01')
  ON DUPLICATE KEY UPDATE p_retailprice = VALUES(p_retailprice), p_comment = VALUES(p_comment);
SELECT 'O04 ODKU on key 5 referenced by RESTRICT child (update in place, allowed)' AS case_id;
INSERT INTO e04_part VALUES (5, 'odku name', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 3, 'SM BOX', 905.00, 'o04')
  ON DUPLICATE KEY UPDATE p_retailprice = VALUES(p_retailprice), p_comment = VALUES(p_comment);

-- ===== REPLACE INTO =====
SELECT 'R01 REPLACE existing key 4 (delete + insert)' AS case_id;
REPLACE INTO e04_part VALUES (4, 'replace name', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 4, 'SM BOX', 904.00, 'r01');
SELECT 'R02 REPLACE new key 40004 (plain insert)' AS case_id;
REPLACE INTO e04_part VALUES (40004, 'replace new', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 4, 'SM BOX', 904.00, 'r02');
SELECT 'R03 REPLACE key 5 referenced by RESTRICT child (delete part is blocked)' AS case_id;
REPLACE INTO e04_part VALUES (5, 'replace name', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 5, 'SM BOX', 905.00, 'r03');
SELECT 'R04 REPLACE key 6 referenced by CASCADE child (child rows silently deleted)' AS case_id;
SELECT COUNT(*) AS child_c_rows_before FROM e04_part_child_c WHERE p_partkey = 6;
REPLACE INTO e04_part VALUES (6, 'replace name', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 6, 'SM BOX', 906.00, 'r04');
SELECT COUNT(*) AS child_c_rows_after FROM e04_part_child_c WHERE p_partkey = 6;

-- 审计记录：每条语句实际执行的是插入、更新，还是删除 + 插入
SELECT audit_id, op, p_partkey, note FROM e04_part_audit ORDER BY audit_id;
SELECT p_partkey, p_retailprice, p_comment FROM e04_part WHERE p_partkey IN (3, 4, 5, 6, 40003, 40004) ORDER BY p_partkey;
SELECT (SELECT COUNT(*) FROM e04_part_child_r) AS child_r_rows, (SELECT COUNT(*) FROM e04_part_child_c) AS child_c_rows;
