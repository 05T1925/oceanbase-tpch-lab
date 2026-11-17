-- 第 4 章 · T1 附：外键消除反连接（基线 §9 E3）在 e04_supplier1/2 上为什么没有发生？——对照探针
--   现象（t1c ⑤）：e04_supplier2 加了外键后，NOT EXISTS 反连接仍是 HASH RIGHT ANTI JOIN，没有像金表那样退化为 startup_filter([0])
--   做法：建 6 张只有几列的空探针表，外键都指向 e04_nation1，只改变 CHECK 约束，逐一 EXPLAIN 同一形式的反连接
--   探针表在文件末尾删除；只看计划，不涉及数据
-- 运行：bash scripts/run_sql.sh sql/exp04/t1e_fk_elimination_probe.sql（前置：t1b、t1c）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

DROP TABLE IF EXISTS e04_fkp_none;
DROP TABLE IF EXISTS e04_fkp_plain;
DROP TABLE IF EXISTS e04_fkp_plain_fkcol;
DROP TABLE IF EXISTS e04_fkp_func_other;
DROP TABLE IF EXISTS e04_fkp_func_fkcol;
DROP TABLE IF EXISTS e04_fkp_cast_fkcol;

-- P0 无 CHECK
CREATE TABLE e04_fkp_none (k INT PRIMARY KEY, nk INT NOT NULL, ph CHAR(15) NOT NULL,
  CONSTRAINT fk_e04_fkp_none FOREIGN KEY (nk) REFERENCES e04_nation1 (n_nationkey));
-- P1 普通 CHECK，不涉及外键列
CREATE TABLE e04_fkp_plain (k INT PRIMARY KEY, nk INT NOT NULL, ph CHAR(15) NOT NULL, bal INT NOT NULL,
  CONSTRAINT ck_e04_fkp_plain CHECK (bal >= -1000),
  CONSTRAINT fk_e04_fkp_plain FOREIGN KEY (nk) REFERENCES e04_nation1 (n_nationkey));
-- P2 普通 CHECK，引用外键列（无函数）
CREATE TABLE e04_fkp_plain_fkcol (k INT PRIMARY KEY, nk INT NOT NULL, ph INT NOT NULL,
  CONSTRAINT ck_e04_fkp_plain_fkcol CHECK (ph = nk + 10),
  CONSTRAINT fk_e04_fkp_plain_fkcol FOREIGN KEY (nk) REFERENCES e04_nation1 (n_nationkey));
-- P3 含函数的 CHECK，不引用外键列
CREATE TABLE e04_fkp_func_other (k INT PRIMARY KEY, nk INT NOT NULL, ph CHAR(15) NOT NULL,
  CONSTRAINT ck_e04_fkp_func_other CHECK (CAST(LEFT(ph, 2) AS UNSIGNED) >= 10),
  CONSTRAINT fk_e04_fkp_func_other FOREIGN KEY (nk) REFERENCES e04_nation1 (n_nationkey));
-- P4 含函数的 CHECK，引用外键列（= e04_supplier1/2 的 phone_cc 约束）
CREATE TABLE e04_fkp_func_fkcol (k INT PRIMARY KEY, nk INT NOT NULL, ph CHAR(15) NOT NULL,
  CONSTRAINT ck_e04_fkp_func_fkcol CHECK (CAST(LEFT(ph, 2) AS UNSIGNED) = nk + 10),
  CONSTRAINT fk_e04_fkp_func_fkcol FOREIGN KEY (nk) REFERENCES e04_nation1 (n_nationkey));
-- P5 只有类型转换、无字符串函数，引用外键列
CREATE TABLE e04_fkp_cast_fkcol (k INT PRIMARY KEY, nk INT NOT NULL, ph CHAR(15) NOT NULL,
  CONSTRAINT ck_e04_fkp_cast_fkcol CHECK (CAST(ph AS UNSIGNED) = nk + 10),
  CONSTRAINT fk_e04_fkp_cast_fkcol FOREIGN KEY (nk) REFERENCES e04_nation1 (n_nationkey));

EXPLAIN SELECT COUNT(*) FROM e04_fkp_none s        WHERE NOT EXISTS (SELECT 1 FROM e04_nation1 n WHERE n.n_nationkey = s.nk);
EXPLAIN SELECT COUNT(*) FROM e04_fkp_plain s       WHERE NOT EXISTS (SELECT 1 FROM e04_nation1 n WHERE n.n_nationkey = s.nk);
EXPLAIN SELECT COUNT(*) FROM e04_fkp_plain_fkcol s WHERE NOT EXISTS (SELECT 1 FROM e04_nation1 n WHERE n.n_nationkey = s.nk);
EXPLAIN SELECT COUNT(*) FROM e04_fkp_func_other s  WHERE NOT EXISTS (SELECT 1 FROM e04_nation1 n WHERE n.n_nationkey = s.nk);
EXPLAIN SELECT COUNT(*) FROM e04_fkp_func_fkcol s  WHERE NOT EXISTS (SELECT 1 FROM e04_nation1 n WHERE n.n_nationkey = s.nk);
EXPLAIN SELECT COUNT(*) FROM e04_fkp_cast_fkcol s  WHERE NOT EXISTS (SELECT 1 FROM e04_nation1 n WHERE n.n_nationkey = s.nk);

-- 对照：本章两张正式表（都带 P4 那种 CHECK）与金表 supplier（无 CHECK）
EXPLAIN SELECT COUNT(*) FROM e04_supplier1 s WHERE NOT EXISTS (SELECT 1 FROM e04_nation1 n WHERE n.n_nationkey = s.s_nationkey);
EXPLAIN SELECT COUNT(*) FROM supplier s      WHERE NOT EXISTS (SELECT 1 FROM nation n      WHERE n.n_nationkey = s.s_nationkey);

-- 外键元数据完全相同（enable / validate / rely 标志），差别不在外键本身
SELECT foreign_key_name, enable_flag, validate_flag, rely_flag, update_action, delete_action
  FROM oceanbase.__all_foreign_key
 WHERE foreign_key_name IN ('fk_supplier_nation', 'fk_e04_supplier1_nation', 'fk_e04_supplier2_nation', 'fk_e04_fkp_none', 'fk_e04_fkp_func_fkcol')
 ORDER BY foreign_key_name;

DROP TABLE e04_fkp_none;
DROP TABLE e04_fkp_plain;
DROP TABLE e04_fkp_plain_fkcol;
DROP TABLE e04_fkp_func_other;
DROP TABLE e04_fkp_func_fkcol;
DROP TABLE e04_fkp_cast_fkcol;
