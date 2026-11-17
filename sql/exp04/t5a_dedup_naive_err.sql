-- 第 4 章 · T5-1a 插入查重触发器：直觉写法"BEFORE INSERT 里删除/修改本表"—— 预期 ERROR 1442，插入失败（基线 §9 E15 ③）
--   表：e04_part（part 的副本，4 万行；示例用的是 LINEITEM，这里换成 PART）
-- 运行：bash scripts/run_sql.sh -f sql/exp04/t5a_dedup_naive_err.sql（-f：用例故意报错）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

DROP TABLE IF EXISTS e04_part;
CREATE TABLE e04_part LIKE part;
INSERT INTO e04_part SELECT * FROM part;
SELECT COUNT(*) AS part_rows FROM e04_part;

-- 写法 A："先删除主键相同的已有元组，再插入"——在 BEFORE INSERT 触发器里 DELETE 本表
DROP TRIGGER IF EXISTS trg_e04_part_bi_delete;
DELIMITER $$
CREATE TRIGGER trg_e04_part_bi_delete BEFORE INSERT ON e04_part FOR EACH ROW
BEGIN
  DELETE FROM e04_part WHERE p_partkey = NEW.p_partkey;
END$$
DELIMITER ;
SHOW TRIGGERS LIKE 'e04_part';

SELECT 'D01 insert duplicate key 1 (trigger deletes same table)' AS case_id;
INSERT INTO e04_part VALUES (1, 'new name', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 1, 'SM BOX', 999.99, 'd01');
SELECT 'D02 insert brand-new key 40001 (trigger still touches same table)' AS case_id;
INSERT INTO e04_part VALUES (40001, 'new name', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 1, 'SM BOX', 999.99, 'd02');
SELECT COUNT(*) AS part_rows, (SELECT p_comment FROM e04_part WHERE p_partkey = 1) AS key1_comment,
       (SELECT COUNT(*) FROM e04_part WHERE p_partkey = 40001) AS key40001_rows FROM e04_part;
DROP TRIGGER trg_e04_part_bi_delete;

-- 写法 B："用新值修改已有元组"——在 BEFORE INSERT 触发器里 UPDATE 本表
DROP TRIGGER IF EXISTS trg_e04_part_bi_update;
DELIMITER $$
CREATE TRIGGER trg_e04_part_bi_update BEFORE INSERT ON e04_part FOR EACH ROW
BEGIN
  UPDATE e04_part SET p_retailprice = NEW.p_retailprice, p_comment = NEW.p_comment WHERE p_partkey = NEW.p_partkey;
END$$
DELIMITER ;
SELECT 'D03 insert duplicate key 1 (trigger updates same table)' AS case_id;
INSERT INTO e04_part VALUES (1, 'new name', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 1, 'SM BOX', 999.99, 'd03');
SELECT COUNT(*) AS part_rows, (SELECT p_comment FROM e04_part WHERE p_partkey = 1) AS key1_comment FROM e04_part;
DROP TRIGGER trg_e04_part_bi_update;

-- 不加触发器时，主键重复的插入直接被主键约束拒绝
SELECT 'D04 no trigger: duplicate key 1' AS case_id;
INSERT INTO e04_part VALUES (1, 'new name', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 1, 'SM BOX', 999.99, 'd04');
SHOW TRIGGERS LIKE 'e04_part';
