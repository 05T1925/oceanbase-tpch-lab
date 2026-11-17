-- 第 4 章 · T2 主键 / 候选键 / 空值 / CHECK / 默认值 / 外键 约束验证（合并成一个实验，表 e04_supplier1）—— 指导书 04 §2.2
--   原则：每条测试语句只违反一种约束（C19 例外：故意复现指导书"一条语句同时违反两种约束"的写法，看先报哪个）
--   每条用例前有一行 SELECT 'Cnn …' 作标记；obclient 的 ERROR 行可能出现在该语句回显的上方
--   新行的合法模板：(20xx, 'Supplier#0000020xx', 'addr', 3, '13-111-222-3333', 100.00, '…')——国家 3 的电话前缀必须是 13（ck_phone_cc）
-- 运行：bash scripts/run_sql.sh -f sql/exp04/t2_violations_err.sql（前置：t1b；-f 下退出码恒 0，以日志 ERROR 行为准）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ===== 0 指导书 §2.2.1(1)：用分组聚集判断是否满足主键约束——在已有主键的表上，这条语句被优化器短路 =====
SELECT s_suppkey, COUNT(*) FROM e04_supplier1 GROUP BY s_suppkey HAVING COUNT(*) > 1;
EXPLAIN SELECT s_suppkey, COUNT(*) FROM e04_supplier1 GROUP BY s_suppkey HAVING COUNT(*) > 1;
--   真正核验要阻止改写（只用于核验）
EXPLAIN SELECT s_suppkey + 0, COUNT(*) FROM e04_supplier1 GROUP BY s_suppkey + 0 HAVING COUNT(*) > 1;
SELECT s_suppkey + 0 AS k, COUNT(*) FROM e04_supplier1 GROUP BY s_suppkey + 0 HAVING COUNT(*) > 1;
--   指导书判断"主键为空"用 AND（两列同时为空），应为 OR；且主键列 NOT NULL，优化器同样直接判为空集
EXPLAIN SELECT * FROM e04_supplier1 WHERE s_suppkey IS NULL;

-- 基线：测试前的行数与余额合计
SELECT COUNT(*) AS rows_before, SUM(s_acctbal) AS sum_bal_before, MAX(s_suppkey) AS max_key FROM e04_supplier1;

-- ===== 1 主键 =====
SELECT 'C01 PK=NULL insert' AS case_id;
INSERT INTO e04_supplier1 VALUES (NULL, 'Supplier#000002001', 'addr', 3, '13-111-222-3333', 100.00, 'c01');
SELECT 'C02 PK duplicate insert (key 1)' AS case_id;
INSERT INTO e04_supplier1 VALUES (1, 'Supplier#000002001', 'addr', 3, '13-111-222-3333', 100.00, 'c02');
SELECT 'C03 PK duplicate update (1 -> 2)' AS case_id;
UPDATE e04_supplier1 SET s_suppkey = 2 WHERE s_suppkey = 1;
SELECT 'C04 PK update to NULL' AS case_id;
UPDATE e04_supplier1 SET s_suppkey = NULL WHERE s_suppkey = 1;

-- ===== 2 候选键 s_name（UNIQUE，此时允许 NULL）=====
SELECT 'C05 UK duplicate insert' AS case_id;
INSERT INTO e04_supplier1 VALUES (2001, 'Supplier#000000001', 'addr', 3, '13-111-222-3333', 100.00, 'c05');
SELECT 'C06 UK duplicate update' AS case_id;
UPDATE e04_supplier1 SET s_name = 'Supplier#000000002' WHERE s_suppkey = 1;
SELECT 'C07 UK NULL insert x2 (expected: both succeed)' AS case_id;
INSERT INTO e04_supplier1 VALUES (2002, NULL, 'addr', 3, '13-111-222-3333', 100.00, 'c07a');
INSERT INTO e04_supplier1 VALUES (2003, NULL, 'addr', 3, '13-111-222-3333', 100.00, 'c07b');
SELECT s_suppkey, s_name, s_comment FROM e04_supplier1 WHERE s_name IS NULL ORDER BY s_suppkey;

-- ===== 3 非空 =====
SELECT 'C08 NOT NULL column insert NULL (s_address)' AS case_id;
INSERT INTO e04_supplier1 VALUES (2004, 'Supplier#000002004', NULL, 3, '13-111-222-3333', 100.00, 'c08');
SELECT 'C09 NOT NULL column update to NULL (s_address)' AS case_id;
UPDATE e04_supplier1 SET s_address = NULL WHERE s_suppkey = 3;
SELECT 'C18 omit NOT NULL column without DEFAULT (s_phone)' AS case_id;
INSERT INTO e04_supplier1 (s_suppkey, s_name, s_address, s_nationkey) VALUES (2004, 'Supplier#000002004', 'addr', 3);

-- ===== 4 CHECK =====
SELECT 'C10 CHECK acctbal insert -1000.01' AS case_id;
INSERT INTO e04_supplier1 VALUES (2005, 'Supplier#000002005', 'addr', 3, '13-111-222-3333', -1000.01, 'c10');
SELECT 'C11 CHECK acctbal update single row -> -1500' AS case_id;
UPDATE e04_supplier1 SET s_acctbal = -1500 WHERE s_suppkey = 1;
SELECT 'C12 CHECK phone_cc insert (nation 3, phone 99-)' AS case_id;
INSERT INTO e04_supplier1 VALUES (2006, 'Supplier#000002006', 'addr', 3, '99-111-222-3333', 100.00, 'c12');
SELECT 'C13 CHECK phone_cc update nationkey only (FK ok, prefix mismatch)' AS case_id;
UPDATE e04_supplier1 SET s_nationkey = s_nationkey + 1 WHERE s_suppkey = 1;

-- ===== 5 外键（指向不存在的国家 25；电话前缀写成 35，使 CHECK 成立、只违反外键）=====
SELECT 'C14 FK insert nationkey 25' AS case_id;
INSERT INTO e04_supplier1 VALUES (2007, 'Supplier#000002007', 'addr', 25, '35-111-222-3333', 100.00, 'c14');
SELECT 'C15 FK update nationkey -> 25 (phone fixed to 35-)' AS case_id;
UPDATE e04_supplier1 SET s_nationkey = 25, s_phone = CONCAT('35', SUBSTRING(s_phone, 3)) WHERE s_suppkey = 5;

-- ===== 6 默认值与合法插入 =====
SELECT 'C16 DEFAULT: omit s_acctbal / s_comment; and explicit DEFAULT keyword' AS case_id;
INSERT INTO e04_supplier1 (s_suppkey, s_name, s_address, s_nationkey, s_phone) VALUES (2008, 'Supplier#000002008', 'addr', 3, '13-111-222-3333');
INSERT INTO e04_supplier1 VALUES (2009, 'Supplier#000002009', 'addr', 3, '13-111-222-3333', DEFAULT, DEFAULT);
SELECT s_suppkey, s_acctbal, CONCAT('[', s_comment, ']') AS s_comment_bracketed FROM e04_supplier1 WHERE s_suppkey IN (2008, 2009);
SELECT 'C17 fully valid insert' AS case_id;
INSERT INTO e04_supplier1 VALUES (2010, 'Supplier#000002010', 'addr', 3, '13-111-222-3333', 100.00, 'c17 valid');

-- ===== 7 指导书 §2.2.2 的写法：一条语句同时违反两种约束（主键重复 + NOT NULL 列为 NULL），看报哪一个 =====
SELECT 'C19 two violations at once: PK duplicate + NOT NULL' AS case_id;
INSERT INTO e04_supplier1 VALUES (1, 'Supplier#000002019', NULL, 3, '13-111-222-3333', 100.00, 'c19');

-- 用例之后：哪些行变了（与金表按主键对照）
SELECT COUNT(*) AS rows_after_cases, SUM(s_acctbal) AS sum_bal_after_cases FROM e04_supplier1;
SELECT e.s_suppkey, e.s_name, e.s_nationkey, e.s_phone, e.s_acctbal, e.s_comment
  FROM e04_supplier1 e LEFT JOIN supplier g ON g.s_suppkey = e.s_suppkey
 WHERE g.s_suppkey IS NULL ORDER BY e.s_suppkey;
SELECT COUNT(*) AS gold_rows_changed_in_copy FROM e04_supplier1 e JOIN supplier g ON g.s_suppkey = e.s_suppkey
 WHERE CONCAT_WS('|', e.s_name, e.s_address, e.s_nationkey, e.s_phone, e.s_acctbal, e.s_comment)
    <> CONCAT_WS('|', g.s_name, g.s_address, g.s_nationkey, g.s_phone, g.s_acctbal, g.s_comment);

-- ===== 8 多行语句的原子性：198 个负余额供应商各减 100，其中 21 个会低于 -1000 =====
SELECT 'C20 multi-row UPDATE: 198 rows, 21 would cross -1000' AS case_id;
SELECT COUNT(*) AS rows_all, SUM(s_acctbal < 0) AS neg_rows, SUM(s_acctbal < -900) AS would_violate, SUM(s_acctbal) AS sum_bal
  FROM e04_supplier1;
UPDATE e04_supplier1 SET s_acctbal = s_acctbal - 100 WHERE s_acctbal < 0;
SELECT COUNT(*) AS rows_all, SUM(s_acctbal < 0) AS neg_rows, SUM(s_acctbal < -900) AS would_violate, SUM(s_acctbal) AS sum_bal
  FROM e04_supplier1;
--   对照：只改不会越界的 177 行可以成功（放进事务后回滚，不留下改动）
START TRANSACTION;
UPDATE e04_supplier1 SET s_acctbal = s_acctbal - 100 WHERE s_acctbal < 0 AND s_acctbal >= -900;
SELECT SUM(s_acctbal) AS sum_bal_in_txn FROM e04_supplier1;
ROLLBACK;
SELECT SUM(s_acctbal) AS sum_bal_after_rollback FROM e04_supplier1;

-- ===== 9 把 s_name 补成完整的候选键（UNIQUE + NOT NULL）=====
SELECT 'C21 MODIFY s_name NOT NULL while 2 NULL rows exist' AS case_id;
ALTER TABLE e04_supplier1 MODIFY s_name CHAR(25) NOT NULL;
DELETE FROM e04_supplier1 WHERE s_name IS NULL;
ALTER TABLE e04_supplier1 MODIFY s_name CHAR(25) NOT NULL;
SELECT 'C22 UK NULL insert after NOT NULL' AS case_id;
INSERT INTO e04_supplier1 VALUES (2011, NULL, 'addr', 3, '13-111-222-3333', 100.00, 'c22');
--   s_name 成为 UNIQUE + NOT NULL 后，GROUP BY s_name 的查重也被短路了（t1c ⑤ 中它因可空而未被短路）
EXPLAIN SELECT s_name, COUNT(*) FROM e04_supplier1 GROUP BY s_name HAVING COUNT(*) > 1;
SHOW CREATE TABLE e04_supplier1;
SELECT COUNT(*) AS rows_final, SUM(s_acctbal) AS sum_bal_final FROM e04_supplier1;
