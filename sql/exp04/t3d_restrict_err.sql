-- 第 4 章 · T3-4 非级联（RESTRICT）外键下的增删改矩阵 —— 指导书 04 §2.3.2"非级联"
--   子表 e04_supplier（参照关系 r1），父表 e04_nation（被参照关系 r2）；每种操作分"违反 / 不违反"
--   每个用例前 SELECT 'Rnn …' 作标记，后跟两表的相关计数（另一张表是否被连带改变）
-- 运行：bash scripts/run_sql.sh -f sql/exp04/t3d_restrict_err.sql（前置：t3c；-f 下以日志 ERROR 行为准）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

SELECT (SELECT COUNT(*) FROM e04_supplier) AS supplier_rows, (SELECT COUNT(*) FROM e04_nation) AS nation_rows,
       (SELECT COUNT(*) FROM e04_supplier WHERE s_nationkey = 1) AS suppliers_in_nation1;

-- ===== 子表上的操作 =====
SELECT 'R01 child INSERT, nation 5 exists (valid)' AS case_id;
INSERT INTO e04_supplier VALUES (2101, 'Supplier#000002101', '0000000000', 5, '15-111-222-3333', 100.00, 'r01');
SELECT 'R02 child INSERT, nation 99 missing (violates)' AS case_id;
INSERT INTO e04_supplier VALUES (2102, 'Supplier#000002102', '0000000000', 99, '99-111-222-3333', 100.00, 'r02');
SELECT 'R03 child UPDATE fk column 5 -> 6 (valid)' AS case_id;
UPDATE e04_supplier SET s_nationkey = 6 WHERE s_suppkey = 2101;
SELECT 'R04 child UPDATE fk column 6 -> 99 (violates)' AS case_id;
UPDATE e04_supplier SET s_nationkey = 99 WHERE s_suppkey = 2101;
SELECT 'R05 child DELETE (never violates)' AS case_id;
DELETE FROM e04_supplier WHERE s_suppkey = 2101;
SELECT (SELECT COUNT(*) FROM e04_supplier) AS supplier_rows, (SELECT COUNT(*) FROM e04_nation) AS nation_rows;

-- ===== 父表上的操作 =====
SELECT 'R06 parent INSERT new nation 25 (valid)' AS case_id;
INSERT INTO e04_nation VALUES (25, 'NEWLAND', 0, 'r06');
SELECT 'R07 parent UPDATE pk 25 -> 26, no child references it (valid)' AS case_id;
UPDATE e04_nation SET n_nationkey = 26 WHERE n_nationkey = 25;
SELECT 'R08 parent UPDATE pk 1 -> 31, 72 suppliers reference it (violates)' AS case_id;
UPDATE e04_nation SET n_nationkey = 31 WHERE n_nationkey = 1;
SELECT 'R09 parent UPDATE non-key column of nation 1 (valid)' AS case_id;
UPDATE e04_nation SET n_comment = 'r09 comment changed' WHERE n_nationkey = 1;
SELECT 'R10 parent DELETE nation 26, no child (valid)' AS case_id;
DELETE FROM e04_nation WHERE n_nationkey = 26;
SELECT 'R11 parent DELETE nation 1, 72 children (violates)' AS case_id;
DELETE FROM e04_nation WHERE n_nationkey = 1;

-- 结束：两表计数与 nation 1 的子行都未被连带改变
SELECT (SELECT COUNT(*) FROM e04_supplier) AS supplier_rows, (SELECT COUNT(*) FROM e04_nation) AS nation_rows,
       (SELECT COUNT(*) FROM e04_supplier WHERE s_nationkey = 1) AS suppliers_in_nation1,
       (SELECT n_comment FROM e04_nation WHERE n_nationkey = 1) AS nation1_comment;
