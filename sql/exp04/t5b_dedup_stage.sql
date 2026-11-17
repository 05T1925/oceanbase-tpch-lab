-- 第 4 章 · T5-1b 插入查重触发器的可行方案："暂存表 + 触发器"
--   应用向 e04_part_stage 插入；AFTER INSERT 触发器对 e04_part 做 INSERT … ON DUPLICATE KEY UPDATE：
--   主键不存在 → 直接插入；主键已存在 → 用新值覆盖已有元组（指导书实验 1 的第一种语义）
--   触发器改的是"另一张表"，所以不触发 1442
-- 运行：bash scripts/run_sql.sh sql/exp04/t5b_dedup_stage.sql（前置：t5a，需要 e04_part）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

DROP TABLE IF EXISTS e04_part_stage;
CREATE TABLE e04_part_stage (
  stage_id      BIGINT        NOT NULL AUTO_INCREMENT PRIMARY KEY,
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

DROP TRIGGER IF EXISTS trg_e04_part_stage_ai;
DELIMITER $$
CREATE TRIGGER trg_e04_part_stage_ai AFTER INSERT ON e04_part_stage FOR EACH ROW
BEGIN
  INSERT INTO e04_part (p_partkey, p_name, p_mfgr, p_brand, p_type, p_size, p_container, p_retailprice, p_comment)
  VALUES (NEW.p_partkey, NEW.p_name, NEW.p_mfgr, NEW.p_brand, NEW.p_type, NEW.p_size, NEW.p_container, NEW.p_retailprice, NEW.p_comment)
  ON DUPLICATE KEY UPDATE
    p_name = VALUES(p_name), p_mfgr = VALUES(p_mfgr), p_brand = VALUES(p_brand), p_type = VALUES(p_type),
    p_size = VALUES(p_size), p_container = VALUES(p_container), p_retailprice = VALUES(p_retailprice), p_comment = VALUES(p_comment);
END$$
DELIMITER ;

-- 建立证据：SHOW TRIGGERS（看 character_set_client）与 information_schema.TRIGGERS
SHOW TRIGGERS LIKE 'e04_part_stage';
SELECT trigger_name, event_manipulation, event_object_table, action_timing, action_orientation,
       character_set_client, collation_connection
  FROM information_schema.TRIGGERS WHERE trigger_schema = DATABASE() AND trigger_name = 'trg_e04_part_stage_ai';

SELECT COUNT(*) AS part_rows_before FROM e04_part;

-- S1 新主键 40001 → e04_part 新增一行
INSERT INTO e04_part_stage (p_partkey, p_name, p_mfgr, p_brand, p_type, p_size, p_container, p_retailprice, p_comment)
VALUES (40001, 'brand new part', 'Manufacturer#1', 'Brand#11', 'STANDARD ANODIZED TIN', 10, 'SM BOX', 1234.56, 's1 new');
SELECT COUNT(*) AS part_rows FROM e04_part;
SELECT p_partkey, p_name, p_retailprice, p_comment FROM e04_part WHERE p_partkey = 40001;

-- S2 已有主键 1 → 不新增行，用新值覆盖
SELECT p_partkey, p_name, p_retailprice, p_comment FROM e04_part WHERE p_partkey = 1;
INSERT INTO e04_part_stage (p_partkey, p_name, p_mfgr, p_brand, p_type, p_size, p_container, p_retailprice, p_comment)
VALUES (1, 'renamed part 1', 'Manufacturer#1', 'Brand#13', 'STANDARD ANODIZED TIN', 7, 'JUMBO PKG', 999.99, 's2 overwrite');
SELECT COUNT(*) AS part_rows FROM e04_part;
SELECT p_partkey, p_name, p_brand, p_retailprice, p_comment FROM e04_part WHERE p_partkey = 1;

-- S3 一条语句插入两行（一新一重复）→ 触发器逐行执行
INSERT INTO e04_part_stage (p_partkey, p_name, p_mfgr, p_brand, p_type, p_size, p_container, p_retailprice, p_comment)
VALUES (40002, 'brand new part 2', 'Manufacturer#2', 'Brand#21', 'STANDARD ANODIZED TIN', 20, 'LG BOX', 2000.00, 's3 new'),
       (2, 'renamed part 2', 'Manufacturer#1', 'Brand#13', 'STANDARD ANODIZED TIN', 1, 'SM BOX', 902.00, 's3 overwrite');
SELECT COUNT(*) AS part_rows FROM e04_part;
SELECT stage_id, p_partkey, p_comment FROM e04_part_stage ORDER BY stage_id;

-- 与金表按主键对照：e04_part 只多出 40001、40002；金表的行中只有 1、2 被覆盖
SELECT e.p_partkey FROM e04_part e LEFT JOIN part g ON g.p_partkey = e.p_partkey WHERE g.p_partkey IS NULL ORDER BY e.p_partkey;
SELECT e.p_partkey, g.p_comment AS gold_comment, e.p_comment AS copy_comment
  FROM e04_part e JOIN part g ON g.p_partkey = e.p_partkey
 WHERE CONCAT_WS('|', e.p_name, e.p_mfgr, e.p_brand, e.p_type, e.p_size, e.p_container, e.p_retailprice, e.p_comment)
    <> CONCAT_WS('|', g.p_name, g.p_mfgr, g.p_brand, g.p_type, g.p_size, g.p_container, g.p_retailprice, g.p_comment)
 ORDER BY e.p_partkey;
