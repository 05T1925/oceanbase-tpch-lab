-- 第 4 章 · T3-3 修复违例数据后建立非级联外键（默认 RESTRICT）—— 指导书 04 §2.3.1 步骤 2、3
-- 运行：bash scripts/run_sql.sh sql/exp04/t3c_fix_add_fk.sql（前置：t3b）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

-- 步骤 2：删除参照关系中的违例元组
DELETE FROM e04_supplier s WHERE NOT EXISTS (SELECT 1 FROM e04_nation n WHERE n.n_nationkey = s.s_nationkey);
SELECT COUNT(*) AS suppliers_now FROM e04_supplier;

-- 步骤 3：建立非级联外键
ALTER TABLE e04_supplier ADD CONSTRAINT fk_e04_supplier_nation FOREIGN KEY (s_nationkey) REFERENCES e04_nation (n_nationkey);
SELECT constraint_name, table_name, referenced_table_name, update_rule, delete_rule
  FROM information_schema.REFERENTIAL_CONSTRAINTS
 WHERE constraint_schema = DATABASE() AND table_name = 'e04_supplier';

-- 有了外键之后，同一条违例检测语句被优化器消除（e04_supplier 没有含函数的 CHECK，E3 生效；对照 t1e）
EXPLAIN SELECT COUNT(*) FROM e04_supplier s WHERE NOT EXISTS (SELECT 1 FROM e04_nation n WHERE n.n_nationkey = s.s_nationkey);
SELECT COUNT(*) AS orphan_rows FROM e04_supplier s WHERE NOT EXISTS (SELECT 1 FROM e04_nation n WHERE n.n_nationkey = s.s_nationkey);
