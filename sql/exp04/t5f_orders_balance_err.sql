-- 第 4 章 · T5-3 余额 < 50 的客户不允许下新订单 —— 指导书 04 §2.5 实验 3
--   e04_orders：由 LIKE 建成的空副本（只有主键、没有外键，E14）；客户余额读金表 customer（只读）
--   用例客户：11（余额 -272.60，< 50 → 拒绝）、29181（50.28，≥ 50 中最接近 50 的 → 放行；数据中没有恰好 50 的客户）、99999（不存在）
--   v1 触发器：查不到余额时变量为 NULL，NULL < 50 不为真 → 放行，孤儿订单进入 e04_orders；v2 补上"客户不存在也拒绝"
-- 运行：bash scripts/run_sql.sh -f sql/exp04/t5f_orders_balance_err.sql（-f：用例故意报错）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

DROP TABLE IF EXISTS e04_orders;
CREATE TABLE e04_orders LIKE orders;
SELECT constraint_type, COUNT(*) AS n FROM information_schema.TABLE_CONSTRAINTS
 WHERE table_schema = DATABASE() AND table_name = 'e04_orders' GROUP BY constraint_type;
SELECT c_custkey, c_acctbal FROM customer WHERE c_custkey IN (11, 29181, 99999) ORDER BY c_custkey;
SELECT SUM(c_acctbal < 50) AS customers_below_50, SUM(c_acctbal = 50) AS exactly_50 FROM customer;

-- v1：只判断余额 < 50
DROP TRIGGER IF EXISTS trg_e04_orders_bi_balance;
DELIMITER $$
CREATE TRIGGER trg_e04_orders_bi_balance BEFORE INSERT ON e04_orders FOR EACH ROW
BEGIN
  DECLARE v_bal DECIMAL(15,2) DEFAULT NULL;
  DECLARE msg VARCHAR(128);
  SELECT c_acctbal INTO v_bal FROM customer WHERE c_custkey = NEW.o_custkey;
  IF v_bal < 50 THEN
    SET msg = CONCAT('order rejected: customer ', NEW.o_custkey, ' balance ', v_bal, ' < 50');
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = msg;
  END IF;
END$$
DELIMITER ;
SHOW TRIGGERS LIKE 'e04_orders';

SELECT 'B01 v1: customer 11, balance -272.60' AS case_id;
INSERT INTO e04_orders VALUES (1300001, 11, 'O', 1000.00, '2021-08-01', '3-MEDIUM', 'Clerk#000000001', 0, 'b01');
SELECT 'B02 v1: customer 29181, balance 50.28' AS case_id;
INSERT INTO e04_orders VALUES (1300002, 29181, 'O', 1000.00, '2021-08-01', '3-MEDIUM', 'Clerk#000000001', 0, 'b02');
SELECT 'B03 v1: customer 99999 does not exist' AS case_id;
INSERT INTO e04_orders VALUES (1300003, 99999, 'O', 1000.00, '2021-08-01', '3-MEDIUM', 'Clerk#000000001', 0, 'b03');
SHOW WARNINGS;
SELECT o.o_orderkey, o.o_custkey, (SELECT COUNT(*) FROM customer c WHERE c.c_custkey = o.o_custkey) AS customer_exists, o.o_comment
  FROM e04_orders o ORDER BY o.o_orderkey;

-- v2：客户不存在也拒绝（触发器与外键的分工：没有外键时，引用完整性也得由触发器补上）
DROP TRIGGER trg_e04_orders_bi_balance;
DELIMITER $$
CREATE TRIGGER trg_e04_orders_bi_balance BEFORE INSERT ON e04_orders FOR EACH ROW
BEGIN
  DECLARE v_bal DECIMAL(15,2) DEFAULT NULL;
  DECLARE msg VARCHAR(128);
  SELECT c_acctbal INTO v_bal FROM customer WHERE c_custkey = NEW.o_custkey;
  IF v_bal IS NULL THEN
    SET msg = CONCAT('order rejected: customer ', NEW.o_custkey, ' not found');
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = msg;
  ELSEIF v_bal < 50 THEN
    SET msg = CONCAT('order rejected: customer ', NEW.o_custkey, ' balance ', v_bal, ' < 50');
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = msg;
  END IF;
END$$
DELIMITER ;
SHOW TRIGGERS LIKE 'e04_orders';

SELECT 'B04 v2: customer 99998 does not exist' AS case_id;
INSERT INTO e04_orders VALUES (1300004, 99998, 'O', 1000.00, '2021-08-01', '3-MEDIUM', 'Clerk#000000001', 0, 'b04');
SELECT 'B05 v2: customer 11, balance -272.60' AS case_id;
INSERT INTO e04_orders VALUES (1300005, 11, 'O', 1000.00, '2021-08-01', '3-MEDIUM', 'Clerk#000000001', 0, 'b05');
SELECT 'B06 v2: customer 29181, balance 50.28' AS case_id;
INSERT INTO e04_orders VALUES (1300006, 29181, 'O', 1000.00, '2021-08-01', '3-MEDIUM', 'Clerk#000000001', 0, 'b06');
SELECT o_orderkey, o_custkey, o_comment FROM e04_orders ORDER BY o_orderkey;

-- 只改客户号的 UPDATE 不受 BEFORE INSERT 触发器约束（要管住就得再写 BEFORE UPDATE，或者用外键）
SELECT 'B07 UPDATE existing order to customer 11 (no UPDATE trigger)' AS case_id;
UPDATE e04_orders SET o_custkey = 11 WHERE o_orderkey = 1300002;
SELECT o_orderkey, o_custkey, o_comment FROM e04_orders ORDER BY o_orderkey;

-- 断言：SQL 标准的 CREATE ASSERTION（指导书 §1.1 提到"断言"）
SELECT 'A01 CREATE ASSERTION' AS case_id;
CREATE ASSERTION ck_customer_balance CHECK (NOT EXISTS (SELECT * FROM customer WHERE c_acctbal < -1000));
