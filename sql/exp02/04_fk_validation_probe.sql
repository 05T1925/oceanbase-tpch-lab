-- 第 2 章 · 探针：ALTER TABLE ADD 主键/外键时，OB 是否校验【存量数据】
-- 金表数据本身干净（0 重复、0 孤儿），无法回答这个问题 → 用 e02_ 小副本故意造脏数据来测；测完即删
-- 运行：bash scripts/run_sql.sh -f sql/exp02/04_fk_validation_probe.sql   （-f：其中有预期报错）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT @@foreign_key_checks;

DROP TABLE IF EXISTS e02_fk_child;
DROP TABLE IF EXISTS e02_fk_parent;
DROP TABLE IF EXISTS e02_pk_probe;

-- (1) 外键：子表先放一条孤儿行（pid=999 在父表不存在），再追加外键
CREATE TABLE e02_fk_parent (id INT PRIMARY KEY);
CREATE TABLE e02_fk_child  (id INT PRIMARY KEY, pid INT);
INSERT INTO e02_fk_parent VALUES (1);
INSERT INTO e02_fk_child  VALUES (1, 1), (2, 999);
ALTER TABLE e02_fk_child ADD CONSTRAINT fk_e02_child_parent FOREIGN KEY (pid) REFERENCES e02_fk_parent(id);
-- 外键是否建成？
SELECT constraint_name, table_name, referenced_table_name
  FROM information_schema.REFERENTIAL_CONSTRAINTS
 WHERE constraint_schema = DATABASE() AND table_name = 'e02_fk_child';
-- 建成的话，新增孤儿行应被拒（ERROR 1452）
INSERT INTO e02_fk_child VALUES (3, 888);
SELECT * FROM e02_fk_child ORDER BY id;

-- (2) 主键：表里先有重复值，再追加主键（预期 ERROR 1062 Duplicate entry）
CREATE TABLE e02_pk_probe (id INT);
INSERT INTO e02_pk_probe VALUES (1), (1);
ALTER TABLE e02_pk_probe ADD PRIMARY KEY (id);
SHOW CREATE TABLE e02_pk_probe;

-- 清场
DROP TABLE IF EXISTS e02_fk_child;
DROP TABLE IF EXISTS e02_fk_parent;
DROP TABLE IF EXISTS e02_pk_probe;
SHOW TABLES LIKE 'e02%';
