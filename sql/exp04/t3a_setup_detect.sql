-- 第 4 章 · T3-1/2 参照完整性：建无外键的 e04_supplier → 制造悬空数据 → 在加外键之前查出违例 —— 指导书 04 §2.3.1 步骤 1
--   用表：SUPPLIER(s_nationkey) → NATION(n_nationkey)（指导书示例用 ORDERS → CUSTOMER；本数据客户全在 nation 0，不适合做级联，基线 A4）
--   父表 e04_nation、子表 e04_supplier 都是副本；e04_supplier 由 LIKE 建成，只有主键、没有外键（E14）
-- 运行：bash scripts/run_sql.sh sql/exp04/t3a_setup_detect.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

DROP TABLE IF EXISTS e04_supplier;
DROP TABLE IF EXISTS e04_nation;
CREATE TABLE e04_nation   LIKE nation;
CREATE TABLE e04_supplier LIKE supplier;
INSERT INTO e04_nation   SELECT * FROM nation;
INSERT INTO e04_supplier SELECT * FROM supplier;
SELECT table_name, constraint_type, constraint_name FROM information_schema.TABLE_CONSTRAINTS
 WHERE table_schema = DATABASE() AND table_name IN ('e04_supplier', 'e04_nation') ORDER BY table_name, constraint_type;

-- 每国供应商数（后面级联实验要用：nation 19 = 60 家、nation 13 = 67 家、nation 1 = 72 家）
SELECT s_nationkey, COUNT(*) AS suppliers FROM e04_supplier GROUP BY s_nationkey ORDER BY suppliers, s_nationkey;

-- 制造 2 行悬空数据：国家 99 与 30 在 e04_nation 中不存在（此时没有外键，插入成功）
INSERT INTO e04_supplier VALUES (2001, 'Supplier#000002001', '0000000000', 99, '99-111-222-3333', 100.00, 'dangling nation 99');
INSERT INTO e04_supplier VALUES (2002, 'Supplier#000002002', '0000000000', 30, '40-111-222-3333', 200.00, 'dangling nation 30');

-- 判断参照完整性是否满足：两种写法都应查出这 2 行
SELECT s.s_suppkey, s.s_nationkey FROM e04_supplier s
 WHERE NOT EXISTS (SELECT 1 FROM e04_nation n WHERE n.n_nationkey = s.s_nationkey) ORDER BY s.s_suppkey;
SELECT s.s_suppkey, s.s_nationkey FROM e04_supplier s LEFT JOIN e04_nation n ON n.n_nationkey = s.s_nationkey
 WHERE n.n_nationkey IS NULL ORDER BY s.s_suppkey;
--   指导书的 NOT IN 写法（子查询列无 NULL 时与 NOT EXISTS 等价）
SELECT COUNT(s_nationkey) AS not_in_count FROM e04_supplier WHERE s_nationkey NOT IN (SELECT n_nationkey FROM e04_nation);
--   此时没有外键，计划是真正的反连接
EXPLAIN SELECT COUNT(*) FROM e04_supplier s WHERE NOT EXISTS (SELECT 1 FROM e04_nation n WHERE n.n_nationkey = s.s_nationkey);
