-- 第 2 章 · 环境探测（业务租户 test）：版本、关键变量、U14/U15 与 D1/D4 的现场核对
-- 运行：bash scripts/run_sql.sh -D - -f sql/exp02/env_probe_test.sql
--   -D - ：不依赖业务库（建库前也能跑）；-f：其中有预期报错的探针语句，出错继续
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

SELECT @@version_comment, @@version;

-- 租户内可见的内存参数
SHOW PARAMETERS LIKE 'memory_limit';

-- [U15 / D15] sql_mode 实际值（是否含 ONLY_FULL_GROUP_BY）
SELECT @@GLOBAL.sql_mode AS global_sql_mode, @@SESSION.sql_mode AS session_sql_mode;

-- 隔离级别（08 章说默认 RC）、大小写、回收站、超时三件套
SELECT @@transaction_isolation, @@tx_isolation;
SELECT @@lower_case_table_names, @@recyclebin, @@autocommit, @@foreign_key_checks;
SELECT @@ob_query_timeout, @@ob_trx_timeout, @@ob_trx_idle_timeout, @@ob_trx_lock_timeout;

-- [U2] secure_file_priv 当前值（修改前）
SHOW VARIABLES LIKE 'secure_file_priv';

-- 字符集
SHOW VARIABLES LIKE 'character_set%';
SHOW VARIABLES LIKE 'collation%';

-- [U14] memstore 上限与冻结阈值（mini 模式租户内存小，导入大表可能触发 -4030）
SHOW PARAMETERS LIKE 'memstore_limit_percentage';
SHOW PARAMETERS LIKE 'freeze_trigger_percentage';
SELECT tenant_id, active_span, freeze_trigger, freeze_cnt, memstore_used, memstore_limit
  FROM oceanbase.GV$OB_MEMSTORE;

-- [D4] 集合运算：EXCEPT / MINUS / INTERSECT
SELECT 1 AS x UNION SELECT 2 EXCEPT SELECT 2;
SELECT 1 AS x UNION SELECT 2 MINUS SELECT 2;
SELECT 1 AS x INTERSECT SELECT 1;

-- [D1] CHECK 约束是否强制（临时探针表，用 e02_ 前缀，用完即删）
DROP TABLE IF EXISTS test.e02_check_probe;
CREATE TABLE test.e02_check_probe (id INT PRIMARY KEY, v INT, CONSTRAINT ck_e02_v CHECK (v >= 0));
INSERT INTO test.e02_check_probe VALUES (1, 5);
INSERT INTO test.e02_check_probe VALUES (2, -1);   -- 预期：ERROR 3819 Check constraint violated
SELECT * FROM test.e02_check_probe;
DROP TABLE test.e02_check_probe;

-- 后续校验要用的函数是否可用
SELECT CRC32('abc') AS crc32_abc, MD5('abc') AS md5_abc, CHAR_LENGTH(CONCAT('x', CHAR(13))) AS len_with_cr;
