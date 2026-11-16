-- 第 2 章 · 为 8 张表加 8 个主键 + 8 个外键（指导书 02 v1.4 §2.3.4 "为关系表添加约束"）
-- 顺序、列与被参照列照抄指导书；唯一差异：外键显式命名 fk_<子表>_<父表>，便于后续章节引用和留证
-- 主键在已有数据的表上追加 = 离线 DDL（重组整表）；每条耗时见 -vvv 的 "(x sec)"
-- 数据层面已确认 0 重复主键、0 孤儿外键（docs/01 §7），本文件若失败只能是语法/脚本问题
-- 运行：bash scripts/run_sql.sh sql/exp02/03_constraints.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

SET ob_query_timeout = 3600000000;
SET ob_trx_timeout   = 3600000000;
SELECT @@foreign_key_checks;

ALTER TABLE region   ADD PRIMARY KEY (r_regionkey);
ALTER TABLE nation   ADD PRIMARY KEY (n_nationkey);
ALTER TABLE nation   ADD CONSTRAINT fk_nation_region     FOREIGN KEY (n_regionkey) REFERENCES region(r_regionkey);
ALTER TABLE part     ADD PRIMARY KEY (p_partkey);
ALTER TABLE supplier ADD PRIMARY KEY (s_suppkey);
ALTER TABLE supplier ADD CONSTRAINT fk_supplier_nation   FOREIGN KEY (s_nationkey) REFERENCES nation(n_nationkey);
ALTER TABLE partsupp ADD PRIMARY KEY (ps_partkey, ps_suppkey);
ALTER TABLE customer ADD PRIMARY KEY (c_custkey);
ALTER TABLE customer ADD CONSTRAINT fk_customer_nation   FOREIGN KEY (c_nationkey) REFERENCES nation(n_nationkey);
ALTER TABLE lineitem ADD PRIMARY KEY (l_orderkey, l_linenumber);
ALTER TABLE orders   ADD PRIMARY KEY (o_orderkey);
ALTER TABLE partsupp ADD CONSTRAINT fk_partsupp_supplier FOREIGN KEY (ps_suppkey)  REFERENCES supplier(s_suppkey);
ALTER TABLE partsupp ADD CONSTRAINT fk_partsupp_part     FOREIGN KEY (ps_partkey)  REFERENCES part(p_partkey);
ALTER TABLE orders   ADD CONSTRAINT fk_orders_customer   FOREIGN KEY (o_custkey)   REFERENCES customer(c_custkey);
ALTER TABLE lineitem ADD CONSTRAINT fk_lineitem_orders   FOREIGN KEY (l_orderkey)  REFERENCES orders(o_orderkey);
ALTER TABLE lineitem ADD CONSTRAINT fk_lineitem_partsupp FOREIGN KEY (l_partkey, l_suppkey) REFERENCES partsupp(ps_partkey, ps_suppkey);

-- 留证 1：约束清单（应为 8 个 PRIMARY KEY + 8 个 FOREIGN KEY）
SELECT table_name, constraint_name, constraint_type
  FROM information_schema.TABLE_CONSTRAINTS
 WHERE table_schema = DATABASE()
 ORDER BY constraint_type DESC, table_name, constraint_name;
SELECT constraint_type, COUNT(*) AS n
  FROM information_schema.TABLE_CONSTRAINTS
 WHERE table_schema = DATABASE()
 GROUP BY constraint_type;

-- 留证 2：外键的参照关系与动作
SELECT constraint_name, table_name, referenced_table_name, update_rule, delete_rule
  FROM information_schema.REFERENTIAL_CONSTRAINTS
 WHERE constraint_schema = DATABASE()
 ORDER BY table_name, constraint_name;

-- 留证 3：约束涉及的列（复合键按 ordinal_position）
SELECT table_name, constraint_name, column_name, ordinal_position, referenced_table_name, referenced_column_name
  FROM information_schema.KEY_COLUMN_USAGE
 WHERE table_schema = DATABASE()
 ORDER BY table_name, constraint_name, ordinal_position;

-- 留证 4：最复杂的一张表的完整 DDL
SHOW CREATE TABLE lineitem;
