-- 第 4 章 · T3-5 删除外键（两种语法）→ 改建 ON DELETE CASCADE ON UPDATE CASCADE → 级联更新 / 删除 —— 指导书 04 §2.3.2"级联"
--   预期：nation 19 有 60 家供应商。级联更新 19 -> 119 后，60 行子表的 s_nationkey 跟着变成 119；再级联删除 119，60 行子表被删
-- 运行：bash scripts/run_sql.sh -f sql/exp04/t3e_cascade_err.sql（前置：t3d；-f：两种删外键语法中可能有一种报错）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- ① 删除外键：先试指导书的 DROP CONSTRAINT（MySQL 8.0.19+ 才有），再试 MySQL 传统的 DROP FOREIGN KEY
SELECT 'K01 DROP CONSTRAINT (guide syntax)' AS case_id;
ALTER TABLE e04_supplier DROP CONSTRAINT fk_e04_supplier_nation;
SELECT constraint_name FROM information_schema.REFERENTIAL_CONSTRAINTS WHERE constraint_schema = DATABASE() AND table_name = 'e04_supplier';
--   若 K01 成功，重新加回 RESTRICT 外键，以便再测 DROP FOREIGN KEY；若 K01 失败，这句会因重名报错，无影响
ALTER TABLE e04_supplier ADD CONSTRAINT fk_e04_supplier_nation FOREIGN KEY (s_nationkey) REFERENCES e04_nation (n_nationkey);
SELECT 'K02 DROP FOREIGN KEY (MySQL syntax)' AS case_id;
ALTER TABLE e04_supplier DROP FOREIGN KEY fk_e04_supplier_nation;
SELECT COUNT(*) AS fk_left FROM information_schema.REFERENTIAL_CONSTRAINTS WHERE constraint_schema = DATABASE() AND table_name = 'e04_supplier';

-- ② 改建级联外键
ALTER TABLE e04_supplier ADD CONSTRAINT fk_e04_supplier_nation_cascade FOREIGN KEY (s_nationkey)
  REFERENCES e04_nation (n_nationkey) ON DELETE CASCADE ON UPDATE CASCADE;
SELECT constraint_name, update_rule, delete_rule FROM information_schema.REFERENTIAL_CONSTRAINTS
 WHERE constraint_schema = DATABASE() AND table_name = 'e04_supplier';

-- ③ 级联更新被参照主键：nation 19 -> 119
SELECT 'K03 CASCADE UPDATE parent pk 19 -> 119 (expect 60 child rows follow)' AS case_id;
SELECT (SELECT COUNT(*) FROM e04_supplier) AS supplier_rows,
       (SELECT COUNT(*) FROM e04_supplier WHERE s_nationkey = 19) AS in_19, (SELECT COUNT(*) FROM e04_supplier WHERE s_nationkey = 119) AS in_119;
UPDATE e04_nation SET n_nationkey = 119 WHERE n_nationkey = 19;
SELECT (SELECT COUNT(*) FROM e04_supplier) AS supplier_rows,
       (SELECT COUNT(*) FROM e04_supplier WHERE s_nationkey = 19) AS in_19, (SELECT COUNT(*) FROM e04_supplier WHERE s_nationkey = 119) AS in_119;
--   子行除外键列外没有被改动（与金表按主键对照）
SELECT COUNT(*) AS moved_rows, SUM(g.s_nationkey = 19) AS were_19,
       SUM(CONCAT_WS('|', e.s_name, e.s_phone, e.s_acctbal) <> CONCAT_WS('|', g.s_name, g.s_phone, g.s_acctbal)) AS other_cols_changed
  FROM e04_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey WHERE e.s_nationkey = 119;

-- ④ 级联删除被参照行：删除 nation 119
SELECT 'K04 CASCADE DELETE parent 119 (expect 60 child rows deleted)' AS case_id;
DELETE FROM e04_nation WHERE n_nationkey = 119;
SELECT (SELECT COUNT(*) FROM e04_supplier) AS supplier_rows, (SELECT COUNT(*) FROM e04_nation) AS nation_rows,
       (SELECT COUNT(*) FROM e04_supplier WHERE s_nationkey IN (19, 119)) AS in_19_or_119;
--   被删的正好是金表中 nation 19 的 60 家
SELECT COUNT(*) AS gold_nation19_missing_in_copy FROM supplier g
 WHERE g.s_nationkey = 19 AND NOT EXISTS (SELECT 1 FROM e04_supplier e WHERE e.s_suppkey = g.s_suppkey);

-- ⑤ 级联外键下，子表仍不能引用不存在的国家（级联只管"父变子随"，不放宽子表的检查）
SELECT 'K05 child INSERT nation 99 under CASCADE FK (still violates)' AS case_id;
INSERT INTO e04_supplier VALUES (2103, 'Supplier#000002103', '0000000000', 99, '99-111-222-3333', 100.00, 'k05');
