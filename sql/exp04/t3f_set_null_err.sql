-- 第 4 章 · T3-6 ON DELETE / ON UPDATE SET NULL（任务卡要求两种都做）
--   预期：外键列 NOT NULL 时，SET NULL 外键要么建不起来、要么执行时报错；改成可空后，删除 nation 13（67 家）→ 67 行外键列变 NULL；
--         更新 nation 1 的主键（72 家）→ 72 行外键列变 NULL
-- 运行：bash scripts/run_sql.sh -f sql/exp04/t3f_set_null_err.sql（前置：t3e）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

ALTER TABLE e04_supplier DROP FOREIGN KEY fk_e04_supplier_nation_cascade;

-- ① 外键列仍是 NOT NULL 时建 SET NULL 外键
SELECT 'N01 SET NULL FK on a NOT NULL column' AS case_id;
ALTER TABLE e04_supplier ADD CONSTRAINT fk_e04_supplier_nation_setnull FOREIGN KEY (s_nationkey)
  REFERENCES e04_nation (n_nationkey) ON DELETE SET NULL ON UPDATE SET NULL;
SELECT constraint_name, update_rule, delete_rule FROM information_schema.REFERENTIAL_CONSTRAINTS
 WHERE constraint_schema = DATABASE() AND table_name = 'e04_supplier';
--   若上句建成了，看删除父行时会怎样（放进事务、事后回滚，不留改动）
START TRANSACTION;
SELECT 'N02 DELETE parent 13 while child column is NOT NULL' AS case_id;
DELETE FROM e04_nation WHERE n_nationkey = 13;
SELECT (SELECT COUNT(*) FROM e04_nation WHERE n_nationkey = 13) AS nation13_exists, (SELECT COUNT(*) FROM e04_supplier WHERE s_nationkey = 13) AS in_13;
ROLLBACK;
ALTER TABLE e04_supplier DROP FOREIGN KEY fk_e04_supplier_nation_setnull;

-- ② 外键列改为可空，再建 SET NULL 外键
ALTER TABLE e04_supplier MODIFY s_nationkey INTEGER NULL;
ALTER TABLE e04_supplier ADD CONSTRAINT fk_e04_supplier_nation_setnull FOREIGN KEY (s_nationkey)
  REFERENCES e04_nation (n_nationkey) ON DELETE SET NULL ON UPDATE SET NULL;
SELECT constraint_name, update_rule, delete_rule FROM information_schema.REFERENTIAL_CONSTRAINTS
 WHERE constraint_schema = DATABASE() AND table_name = 'e04_supplier';

SELECT 'N03 SET NULL on DELETE parent 13 (expect 67 child rows -> NULL)' AS case_id;
SELECT (SELECT COUNT(*) FROM e04_supplier) AS supplier_rows, (SELECT COUNT(*) FROM e04_supplier WHERE s_nationkey = 13) AS in_13,
       (SELECT COUNT(*) FROM e04_supplier WHERE s_nationkey IS NULL) AS null_nation;
DELETE FROM e04_nation WHERE n_nationkey = 13;
SELECT (SELECT COUNT(*) FROM e04_supplier) AS supplier_rows, (SELECT COUNT(*) FROM e04_supplier WHERE s_nationkey = 13) AS in_13,
       (SELECT COUNT(*) FROM e04_supplier WHERE s_nationkey IS NULL) AS null_nation;

SELECT 'N04 SET NULL on UPDATE parent pk 1 -> 101 (expect 72 more child rows -> NULL)' AS case_id;
UPDATE e04_nation SET n_nationkey = 101 WHERE n_nationkey = 1;
SELECT (SELECT COUNT(*) FROM e04_supplier) AS supplier_rows, (SELECT COUNT(*) FROM e04_supplier WHERE s_nationkey IN (1, 101)) AS in_1_or_101,
       (SELECT COUNT(*) FROM e04_supplier WHERE s_nationkey IS NULL) AS null_nation;
--   变成 NULL 的正好是金表中 nation 13 与 nation 1 的供应商
SELECT g.s_nationkey AS gold_nation, COUNT(*) AS now_null FROM e04_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey
 WHERE e.s_nationkey IS NULL GROUP BY g.s_nationkey ORDER BY g.s_nationkey;
