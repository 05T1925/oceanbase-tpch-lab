-- 第 4 章 · T1-3 方式二：先建无约束表并导入，再用 ALTER TABLE 逐个加约束 —— 指导书 04 §2.1 步骤 2
--   关键：用数据验证候选键 / 主键 / 参照完整性，必须在加约束之前做——加了约束之后，
--   优化器会把"唯一""引用存在"当成已知事实，分组查重与反连接会被短路（基线 §9 E3、E10），见本文件 ⑤
-- 运行：bash scripts/run_sql.sh sql/exp04/t1c_alter_add_constraints.sql（前置：t1b，需要 e04_nation1）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

DROP TABLE IF EXISTS e04_supplier2;

-- ① 无约束建表：没有 PK/UK/CHECK/FK，所有列都允许 NULL、没有默认值（OB 会给无主键表加隐藏主键）
CREATE TABLE e04_supplier2 (
  s_suppkey   INTEGER,
  s_name      CHAR(25),
  s_address   VARCHAR(40),
  s_nationkey INTEGER,
  s_phone     CHAR(15),
  s_acctbal   DECIMAL(15,2),
  s_comment   VARCHAR(101)
);
INSERT INTO e04_supplier2 SELECT * FROM supplier;
SHOW CREATE TABLE e04_supplier2;

-- ② 加约束之前的数据验证（此时没有任何约束可供优化器"偷懒"）
--   主键 / 候选键：分组查重应为空；计划里必须看到真正的 HASH/MERGE GROUP BY
SELECT s_suppkey, COUNT(*) FROM e04_supplier2 GROUP BY s_suppkey HAVING COUNT(*) > 1;
SELECT s_name, COUNT(*) FROM e04_supplier2 GROUP BY s_name HAVING COUNT(*) > 1;
EXPLAIN SELECT s_name, COUNT(*) FROM e04_supplier2 GROUP BY s_name HAVING COUNT(*) > 1;
--   空值：主键列与准备加 NOT NULL 的列都没有 NULL
SELECT SUM(s_suppkey IS NULL) AS null_suppkey, SUM(s_name IS NULL) AS null_name, SUM(s_address IS NULL) AS null_addr,
       SUM(s_nationkey IS NULL) AS null_nation, SUM(s_phone IS NULL) AS null_phone, SUM(s_acctbal IS NULL) AS null_bal,
       SUM(s_comment IS NULL) AS null_comment
  FROM e04_supplier2;
--   CHECK：两条规则的违例行数应为 0
SELECT SUM(NOT (s_acctbal >= -1000)) AS ck_acctbal_violations,
       SUM(NOT (CAST(LEFT(s_phone, 2) AS UNSIGNED) = s_nationkey + 10)) AS ck_phone_cc_violations
  FROM e04_supplier2;
--   参照完整性：s_nationkey 在 e04_nation1 中找不到的行（没有外键，计划是真正的反连接）
SELECT COUNT(*) AS orphan_rows FROM e04_supplier2 s
 WHERE NOT EXISTS (SELECT 1 FROM e04_nation1 n WHERE n.n_nationkey = s.s_nationkey);
EXPLAIN SELECT COUNT(*) FROM e04_supplier2 s
 WHERE NOT EXISTS (SELECT 1 FROM e04_nation1 n WHERE n.n_nationkey = s.s_nationkey);

-- ③ 逐个加约束（每条的耗时见回显）
--   非空：MySQL 语法是 MODIFY（指导书写的 ALTER COLUMN … SET NOT NULL 是 PostgreSQL 语法，见 t1_err.sql）
ALTER TABLE e04_supplier2 MODIFY s_suppkey   INTEGER       NOT NULL;
ALTER TABLE e04_supplier2 MODIFY s_address   VARCHAR(40)   NOT NULL;
ALTER TABLE e04_supplier2 MODIFY s_nationkey INTEGER       NOT NULL;
ALTER TABLE e04_supplier2 MODIFY s_phone     CHAR(15)      NOT NULL;
ALTER TABLE e04_supplier2 MODIFY s_acctbal   DECIMAL(15,2) NOT NULL;
ALTER TABLE e04_supplier2 MODIFY s_comment   VARCHAR(101)  NOT NULL;
--   主键、候选键
ALTER TABLE e04_supplier2 ADD CONSTRAINT pk_e04_supplier2 PRIMARY KEY (s_suppkey);
ALTER TABLE e04_supplier2 ADD CONSTRAINT uk_e04_supplier2_name UNIQUE (s_name);
--   CHECK
ALTER TABLE e04_supplier2 ADD CONSTRAINT ck_e04_supplier2_acctbal CHECK (s_acctbal >= -1000);
ALTER TABLE e04_supplier2 ADD CONSTRAINT ck_e04_supplier2_phone_cc CHECK (CAST(LEFT(s_phone, 2) AS UNSIGNED) = s_nationkey + 10);
--   外键（指向副本 e04_nation1，不指向金表）
ALTER TABLE e04_supplier2 ADD CONSTRAINT fk_e04_supplier2_nation FOREIGN KEY (s_nationkey) REFERENCES e04_nation1 (n_nationkey);
--   默认值：MySQL 的 ALTER COLUMN … SET DEFAULT
ALTER TABLE e04_supplier2 ALTER COLUMN s_acctbal SET DEFAULT 0.00;
ALTER TABLE e04_supplier2 ALTER COLUMN s_comment SET DEFAULT '';

SHOW CREATE TABLE e04_supplier2;

-- ④ 加约束后数据未变
SELECT COUNT(*) AS rows_now, (SELECT SUM(CRC32(CONCAT_WS('|', s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment))) FROM e04_supplier2) AS copy_crc
  FROM e04_supplier2;

-- ⑤ 对照：有了主键 / 唯一键 / 外键之后，同样的验证语句被优化器"短路"——计划不再分组、不再读子查询表
EXPLAIN SELECT s_suppkey, COUNT(*) FROM e04_supplier2 GROUP BY s_suppkey HAVING COUNT(*) > 1;
EXPLAIN SELECT s_name, COUNT(*) FROM e04_supplier2 GROUP BY s_name HAVING COUNT(*) > 1;
EXPLAIN SELECT COUNT(*) FROM e04_supplier2 s
 WHERE NOT EXISTS (SELECT 1 FROM e04_nation1 n WHERE n.n_nationkey = s.s_nationkey);
--    要在有约束的表上真正核验数据，需写成 col + 0 / CONCAT(col, '') 阻止改写（只用于核验）
EXPLAIN SELECT CONCAT(s_name, ''), COUNT(*) FROM e04_supplier2 GROUP BY CONCAT(s_name, '') HAVING COUNT(*) > 1;
SELECT CONCAT(s_name, '') AS s_name_forced, COUNT(*) FROM e04_supplier2 GROUP BY CONCAT(s_name, '') HAVING COUNT(*) > 1;
