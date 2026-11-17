-- 第 4 章 · T1-2 方式一：CREATE TABLE 时直接声明全部约束，再导入数据 —— 指导书 04 §2.1 步骤 1
--   父表：e04_nation1（nation 的副本；T1 专用。T3 另用 e04_nation，避免这里的 RESTRICT 外键挡住 T3 的级联删除）
--   导入：INSERT … SELECT 金表 supplier（数据已在 P1 校验过；LOAD 的 CRLF 问题已在第 2 章演示，这里不重复）
--   s_name 先只声明 UNIQUE（允许 NULL），用于 T2 观察 UNIQUE 对 NULL 的语义；T2 末尾再补 NOT NULL，成为完整的候选键
-- 运行：bash scripts/run_sql.sh sql/exp04/t1b_create_with_constraints.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

DROP TABLE IF EXISTS e04_supplier1;
DROP TABLE IF EXISTS e04_supplier2;
DROP TABLE IF EXISTS e04_nation1;

-- 父表副本：LIKE 复制列与主键（不复制外键，E14），再导入 25 行
CREATE TABLE e04_nation1 LIKE nation;
INSERT INTO e04_nation1 SELECT * FROM nation;
SHOW CREATE TABLE e04_nation1;

-- 方式一：建表即带约束（约束全部显式命名，便于 T2 报错时对照）
CREATE TABLE e04_supplier1 (
  s_suppkey   INTEGER       NOT NULL,
  s_name      CHAR(25),
  s_address   VARCHAR(40)   NOT NULL,
  s_nationkey INTEGER       NOT NULL,
  s_phone     CHAR(15)      NOT NULL,
  s_acctbal   DECIMAL(15,2) NOT NULL DEFAULT 0.00,
  s_comment   VARCHAR(101)  NOT NULL DEFAULT '',
  CONSTRAINT pk_e04_supplier1 PRIMARY KEY (s_suppkey),
  CONSTRAINT uk_e04_supplier1_name UNIQUE (s_name),
  CONSTRAINT ck_e04_supplier1_acctbal CHECK (s_acctbal >= -1000),
  CONSTRAINT ck_e04_supplier1_phone_cc CHECK (CAST(LEFT(s_phone, 2) AS UNSIGNED) = s_nationkey + 10),
  CONSTRAINT fk_e04_supplier1_nation FOREIGN KEY (s_nationkey) REFERENCES e04_nation1 (n_nationkey)
);

-- 导入：每一行都要通过 PK / UK / 两个 CHECK / FK 的检查
INSERT INTO e04_supplier1 SELECT * FROM supplier;
SELECT COUNT(*) AS rows_loaded, SUM(s_acctbal) AS sum_acctbal FROM e04_supplier1;
SELECT (SELECT SUM(CRC32(CONCAT_WS('|', s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment))) FROM supplier) AS gold_crc,
       (SELECT SUM(CRC32(CONCAT_WS('|', s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment))) FROM e04_supplier1) AS copy_crc;

SHOW CREATE TABLE e04_supplier1;
