-- 第 4 章 · T5-2a 发货日期校验触发器：建子集副本、统计存量违规、建立 BEFORE INSERT / BEFORE UPDATE 两个触发器 —— 指导书 04 §2.5 实验 2
--   规则：发货日期必须不晚于预计到达日期和实际到达日期（l_shipdate <= l_commitdate AND l_shipdate <= l_receiptdate），否则拒绝
--   副本只取 l_orderkey <= 3000 的子集（3030 行）：触发器只作用于增量，没有必要复制 120 万行
--   UPDATE 触发器只在三个日期之一被修改时检查（题目："修改现有订单的发货日期时"）；这样不会挡住对存量违规行其他列的修改（见 t5d_lineitem_err L07）
-- 运行：bash scripts/run_sql.sh sql/exp04/t5d_lineitem_setup.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- ① 存量违规（读金表 lineitem）：基线 A8 / A9 预期 903703 行（75.31%）/ 0 行
SELECT COUNT(*) AS line_rows,
       SUM(l_shipdate > l_commitdate) AS ship_after_commit, ROUND(SUM(l_shipdate > l_commitdate) / COUNT(*) * 100, 2) AS pct,
       SUM(l_shipdate > l_receiptdate) AS ship_after_receipt,
       SUM(NOT (l_shipdate <= l_commitdate AND l_shipdate <= l_receiptdate)) AS violate_rule
  FROM lineitem;

-- ② 子集副本
DROP TABLE IF EXISTS e04_lineitem;
CREATE TABLE e04_lineitem LIKE lineitem;
INSERT INTO e04_lineitem SELECT * FROM lineitem WHERE l_orderkey <= 3000;
SELECT COUNT(*) AS subset_rows, COUNT(DISTINCT l_orderkey) AS subset_orders,
       SUM(l_shipdate > l_commitdate) AS ship_after_commit, SUM(l_shipdate > l_receiptdate) AS ship_after_receipt
  FROM e04_lineitem;

-- ③ 两个触发器（SIGNAL 的消息里带上主键与三个日期，便于定位）
DROP TRIGGER IF EXISTS trg_e04_lineitem_bi_dates;
DROP TRIGGER IF EXISTS trg_e04_lineitem_bu_dates;
DELIMITER $$
CREATE TRIGGER trg_e04_lineitem_bi_dates BEFORE INSERT ON e04_lineitem FOR EACH ROW
BEGIN
  DECLARE msg VARCHAR(200);
  IF NOT (NEW.l_shipdate <= NEW.l_commitdate AND NEW.l_shipdate <= NEW.l_receiptdate) THEN
    SET msg = CONCAT('insert rejected (key ', NEW.l_orderkey, ',', NEW.l_linenumber, '): need ship<=commit and ship<=receipt, got ship=',
                     NEW.l_shipdate, ' commit=', NEW.l_commitdate, ' receipt=', NEW.l_receiptdate);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = msg;
  END IF;
END$$
CREATE TRIGGER trg_e04_lineitem_bu_dates BEFORE UPDATE ON e04_lineitem FOR EACH ROW
BEGIN
  DECLARE msg VARCHAR(200);
  IF (NOT (NEW.l_shipdate <=> OLD.l_shipdate) OR NOT (NEW.l_commitdate <=> OLD.l_commitdate) OR NOT (NEW.l_receiptdate <=> OLD.l_receiptdate))
     AND NOT (NEW.l_shipdate <= NEW.l_commitdate AND NEW.l_shipdate <= NEW.l_receiptdate) THEN
    SET msg = CONCAT('update rejected (key ', NEW.l_orderkey, ',', NEW.l_linenumber, '): need ship<=commit and ship<=receipt, got ship=',
                     NEW.l_shipdate, ' commit=', NEW.l_commitdate, ' receipt=', NEW.l_receiptdate);
    SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = msg;
  END IF;
END$$
DELIMITER ;

-- ④ 建立证据：两个触发器都建成了（存量里有大量违规行，触发器照样能建——它不回溯存量）
SHOW TRIGGERS LIKE 'e04_lineitem';
SELECT trigger_name, event_manipulation, action_timing, character_set_client, collation_connection
  FROM information_schema.TRIGGERS WHERE trigger_schema = DATABASE() AND event_object_table = 'e04_lineitem' ORDER BY trigger_name;
