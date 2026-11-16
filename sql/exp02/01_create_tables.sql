-- 第 2 章 · 建 8 张 TPC-H 关系表（指导书 02 v1.4 §2.3.3，先不带主键/外键，导入后再加）
-- 与指导书的差异：表名、列名统一小写（租户 lower_case_table_names=1，大写也会存成小写）；列类型与 NOT NULL 原样照抄
-- 运行：bash scripts/run_sql.sh sql/exp02/01_create_tables.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

CREATE TABLE orders (
  o_orderkey      INTEGER       NOT NULL,
  o_custkey       INTEGER       NOT NULL,
  o_orderstatus   CHAR(1)       NOT NULL,
  o_totalprice    DECIMAL(15,2) NOT NULL,
  o_orderdate     DATE          NOT NULL,
  o_orderpriority CHAR(15)      NOT NULL,
  o_clerk         CHAR(15)      NOT NULL,
  o_shippriority  INTEGER       NOT NULL,
  o_comment       VARCHAR(79)   NOT NULL
);

CREATE TABLE region (
  r_regionkey INTEGER      NOT NULL,
  r_name      CHAR(25)     NOT NULL,
  r_comment   VARCHAR(152)
);

CREATE TABLE nation (
  n_nationkey INTEGER      NOT NULL,
  n_name      CHAR(25)     NOT NULL,
  n_regionkey INTEGER      NOT NULL,
  n_comment   VARCHAR(152)
);

CREATE TABLE supplier (
  s_suppkey   INTEGER       NOT NULL,
  s_name      CHAR(25)      NOT NULL,
  s_address   VARCHAR(40)   NOT NULL,
  s_nationkey INTEGER       NOT NULL,
  s_phone     CHAR(15)      NOT NULL,
  s_acctbal   DECIMAL(15,2) NOT NULL,
  s_comment   VARCHAR(101)  NOT NULL
);

CREATE TABLE part (
  p_partkey     INTEGER       NOT NULL,
  p_name        VARCHAR(55)   NOT NULL,
  p_mfgr        CHAR(25)      NOT NULL,
  p_brand       CHAR(10)      NOT NULL,
  p_type        VARCHAR(25)   NOT NULL,
  p_size        INTEGER       NOT NULL,
  p_container   CHAR(10)      NOT NULL,
  p_retailprice DECIMAL(15,2) NOT NULL,
  p_comment     VARCHAR(23)   NOT NULL
);

CREATE TABLE partsupp (
  ps_partkey    INTEGER       NOT NULL,
  ps_suppkey    INTEGER       NOT NULL,
  ps_availqty   INTEGER       NOT NULL,
  ps_supplycost DECIMAL(15,2) NOT NULL,
  ps_comment    VARCHAR(199)  NOT NULL
);

CREATE TABLE customer (
  c_custkey    INTEGER       NOT NULL,
  c_name       VARCHAR(25)   NOT NULL,
  c_address    VARCHAR(40)   NOT NULL,
  c_nationkey  INTEGER       NOT NULL,
  c_phone      CHAR(15)      NOT NULL,
  c_acctbal    DECIMAL(15,2) NOT NULL,
  c_mktsegment CHAR(10)      NOT NULL,
  c_comment    VARCHAR(117)  NOT NULL
);

CREATE TABLE lineitem (
  l_orderkey      INTEGER       NOT NULL,
  l_partkey       INTEGER       NOT NULL,
  l_suppkey       INTEGER       NOT NULL,
  l_linenumber    INTEGER       NOT NULL,
  l_quantity      DECIMAL(15,2) NOT NULL,
  l_extendedprice DECIMAL(15,2) NOT NULL,
  l_discount      DECIMAL(15,2) NOT NULL,
  l_tax           DECIMAL(15,2) NOT NULL,
  l_returnflag    CHAR(1)       NOT NULL,
  l_linestatus    CHAR(1)       NOT NULL,
  l_shipdate      DATE          NOT NULL,
  l_commitdate    DATE          NOT NULL,
  l_receiptdate   DATE          NOT NULL,
  l_shipinstruct  CHAR(25)      NOT NULL,
  l_shipmode      CHAR(10)      NOT NULL,
  l_comment       VARCHAR(44)   NOT NULL
);

-- 留证：8 张表、列数
SHOW TABLES;
SELECT table_name, COUNT(*) AS column_count
  FROM information_schema.COLUMNS
 WHERE table_schema = DATABASE()
 GROUP BY table_name
 ORDER BY table_name;
SHOW CREATE TABLE lineitem;
