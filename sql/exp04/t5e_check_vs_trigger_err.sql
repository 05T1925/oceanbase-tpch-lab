-- 第 4 章 · T5-2c CHECK 与触发器对照：同一条日期规则能否声明成 CHECK？（基线 §9 E15 ①，A8）
--   ① 在已有存量违规的 e04_lineitem 上 ADD CHECK → 预期 ERROR 3819，约束不建立（CHECK 会校验全部存量）
--   ② 只取合法行建一张"已清洗"的副本 e04_lineitem_clean，再 ADD CHECK → 应成功；之后非法插入报 3819（不是 1644）
-- 运行：bash scripts/run_sql.sh -f sql/exp04/t5e_check_vs_trigger_err.sql（前置：t5d_lineitem_err；-f：① 预期报错）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 存量违规时加 CHECK
SELECT COUNT(*) AS rows_now, SUM(NOT (l_shipdate <= l_commitdate AND l_shipdate <= l_receiptdate)) AS violating_rows FROM e04_lineitem;
SELECT 'C01 ADD CHECK on e04_lineitem with violating stock' AS case_id;
ALTER TABLE e04_lineitem ADD CONSTRAINT ck_e04_lineitem_dates CHECK (l_shipdate <= l_commitdate AND l_shipdate <= l_receiptdate);
SELECT COUNT(*) AS ck_created FROM information_schema.CHECK_CONSTRAINTS
 WHERE constraint_schema = DATABASE() AND constraint_name = 'ck_e04_lineitem_dates';
SELECT trigger_name FROM information_schema.TRIGGERS WHERE trigger_schema = DATABASE() AND event_object_table = 'e04_lineitem' ORDER BY trigger_name;

-- ② 先清洗存量（这里只保留合法行），CHECK 才能加上
DROP TABLE IF EXISTS e04_lineitem_clean;
CREATE TABLE e04_lineitem_clean LIKE lineitem;
INSERT INTO e04_lineitem_clean SELECT * FROM e04_lineitem WHERE l_shipdate <= l_commitdate AND l_shipdate <= l_receiptdate;
SELECT COUNT(*) AS clean_rows FROM e04_lineitem_clean;
--   LIKE 不复制触发器
SELECT COUNT(*) AS triggers_on_clean FROM information_schema.TRIGGERS WHERE trigger_schema = DATABASE() AND event_object_table = 'e04_lineitem_clean';
SELECT 'C02 ADD CHECK on cleaned copy' AS case_id;
ALTER TABLE e04_lineitem_clean ADD CONSTRAINT ck_e04_lineitem_clean_dates CHECK (l_shipdate <= l_commitdate AND l_shipdate <= l_receiptdate);
SELECT constraint_name, check_clause FROM information_schema.CHECK_CONSTRAINTS
 WHERE constraint_schema = DATABASE() AND constraint_name = 'ck_e04_lineitem_clean_dates';

SELECT 'C03 invalid INSERT into cleaned copy (CHECK, not trigger)' AS case_id;
INSERT INTO e04_lineitem_clean (l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus,
                                l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment)
VALUES (3001, 1, 2, 2, 1.00, 901.00, 0.00, 0.00, 'N', 'O', '2020-01-02', '2020-01-01', '2020-01-01', 'DELIVER IN PERSON', 'TRUCK', 'c03');
SELECT 'C04 valid INSERT into cleaned copy' AS case_id;
INSERT INTO e04_lineitem_clean (l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, l_returnflag, l_linestatus,
                                l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment)
VALUES (3001, 1, 2, 2, 1.00, 901.00, 0.00, 0.00, 'N', 'O', '2020-01-02', '2020-01-03', '2020-01-04', 'DELIVER IN PERSON', 'TRUCK', 'c04');
SELECT COUNT(*) AS clean_rows_after FROM e04_lineitem_clean;
