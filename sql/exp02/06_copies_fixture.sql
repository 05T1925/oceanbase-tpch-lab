-- 第 2 章 · 脚本测试夹具：为验证 clean_copies.sh / reset_tpch.sh 造一批 eNN_ 副本对象（测试完全部清掉）
-- 覆盖场景：
--   e98_a <- e98_b <- e98_c   三级外键链（必须按 c → b → a 顺序删）
--   e97_x + 视图 e97_v        视图先于表删除
--   e96_k -> e95_p            保留 e96_ 而删 e95_ 时应被"阻断"
--   e95_ref_gold -> region    副本外键指向金表：reset_tpch.sh 必须中止且不删任何东西
--   e94_survivor              无外键的普通副本（CREATE + INSERT…SELECT），reset 后应原样存活
-- 运行：bash scripts/run_sql.sh sql/exp02/06_copies_fixture.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

CREATE TABLE e98_a (id INT PRIMARY KEY);
CREATE TABLE e98_b (id INT PRIMARY KEY, a_id INT, CONSTRAINT fk_e98_b_a FOREIGN KEY (a_id) REFERENCES e98_a(id));
CREATE TABLE e98_c (id INT PRIMARY KEY, b_id INT, CONSTRAINT fk_e98_c_b FOREIGN KEY (b_id) REFERENCES e98_b(id));
INSERT INTO e98_a VALUES (1);
INSERT INTO e98_b VALUES (1, 1);
INSERT INTO e98_c VALUES (1, 1);

CREATE TABLE e97_x (id INT PRIMARY KEY, v INT);
CREATE VIEW  e97_v AS SELECT id, v FROM e97_x;

CREATE TABLE e95_p (id INT PRIMARY KEY);
CREATE TABLE e96_k (id INT PRIMARY KEY, p_id INT, CONSTRAINT fk_e96_k_p FOREIGN KEY (p_id) REFERENCES e95_p(id));

CREATE TABLE e95_ref_gold (id INT PRIMARY KEY, rk INT, CONSTRAINT fk_e95_ref_gold_region FOREIGN KEY (rk) REFERENCES region(r_regionkey));

CREATE TABLE e94_survivor (r_regionkey INT NOT NULL, r_name CHAR(25) NOT NULL, r_comment VARCHAR(152));
INSERT INTO e94_survivor SELECT * FROM region;

SELECT table_name, table_type FROM information_schema.TABLES
 WHERE table_schema = DATABASE() AND table_name REGEXP '^e[0-9]{2}_' ORDER BY table_name;
SELECT table_name, constraint_name, referenced_table_name FROM information_schema.REFERENTIAL_CONSTRAINTS
 WHERE constraint_schema = DATABASE() AND table_name REGEXP '^e[0-9]{2}_' ORDER BY table_name;
