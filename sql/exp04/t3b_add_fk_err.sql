-- 第 4 章 · T3-2（故意报错）：存在悬空数据时加外键 —— 预期 ERROR 5785，外键不建立（基线 §9 E2）
-- 运行：bash scripts/run_sql.sh -f sql/exp04/t3b_add_fk_err.sql（前置：t3a）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

ALTER TABLE e04_supplier ADD CONSTRAINT fk_e04_supplier_nation FOREIGN KEY (s_nationkey) REFERENCES e04_nation (n_nationkey);

-- 外键没有建立
SELECT COUNT(*) AS fk_count FROM information_schema.REFERENTIAL_CONSTRAINTS
 WHERE constraint_schema = DATABASE() AND table_name = 'e04_supplier';
