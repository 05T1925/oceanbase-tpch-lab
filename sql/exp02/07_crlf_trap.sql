-- 第 2 章 · 实验 A：CRLF 陷阱 —— 照抄指导书 LINES TERMINATED BY '\n' 会【静默】写入脏数据
-- 做法：按金表 nation 的列定义建两张副本（手写 DDL、不带外键），同一个 nation.txt 分别用 '\n' 与 '\r\n' 导入，逐项对照
-- 副本 e02_nation_lf / e02_nation_crlf 在本文件末尾删除。运行：bash scripts/run_sql.sh sql/exp02/07_crlf_trap.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

DROP TABLE IF EXISTS e02_nation_lf;
DROP TABLE IF EXISTS e02_nation_crlf;
CREATE TABLE e02_nation_lf   (n_nationkey INTEGER NOT NULL, n_name CHAR(25) NOT NULL, n_regionkey INTEGER NOT NULL, n_comment VARCHAR(152));
CREATE TABLE e02_nation_crlf (n_nationkey INTEGER NOT NULL, n_name CHAR(25) NOT NULL, n_regionkey INTEGER NOT NULL, n_comment VARCHAR(152));

-- 前提：严格模式开着；secure_file_priv 已是 /root/tpch（P1 设置）
SELECT @@sql_mode;
SHOW VARIABLES LIKE 'secure_file_priv';

-- (1) 照抄指导书 02 §2.3.4：'\n'
LOAD DATA INFILE '/root/tpch/nation.txt' INTO TABLE e02_nation_lf   FIELDS TERMINATED BY '|' LINES TERMINATED BY '\n';
SHOW WARNINGS;
-- (2) 正确写法：'\r\n'
LOAD DATA INFILE '/root/tpch/nation.txt' INTO TABLE e02_nation_crlf FIELDS TERMINATED BY '|' LINES TERMINATED BY '\r\n';
SHOW WARNINGS;

-- 证据 1：末列以 \r（CHAR(13)）结尾的行数 —— 预期 lf 25 / crlf 0 / 金表 0
SELECT 'e02_nation_lf' AS t, COUNT(*) AS total_rows, SUM(n_comment LIKE CONCAT('%', CHAR(13))) AS rows_ending_with_cr FROM e02_nation_lf
UNION ALL SELECT 'e02_nation_crlf', COUNT(*), SUM(n_comment LIKE CONCAT('%', CHAR(13))) FROM e02_nation_crlf
UNION ALL SELECT 'nation（金表）',  COUNT(*), SUM(n_comment LIKE CONCAT('%', CHAR(13))) FROM nation;

-- 证据 2：末列最后一个字符的十六进制（0D = \r）
SELECT g.n_nationkey, g.n_name,
       HEX(RIGHT(l.n_comment, 1)) AS lf_last_char_hex,
       HEX(RIGHT(c.n_comment, 1)) AS crlf_last_char_hex,
       HEX(RIGHT(g.n_comment, 1)) AS gold_last_char_hex
  FROM nation g
  JOIN e02_nation_lf   l ON l.n_nationkey = g.n_nationkey
  JOIN e02_nation_crlf c ON c.n_nationkey = g.n_nationkey
 ORDER BY g.n_nationkey LIMIT 5;

-- 证据 3：与金表按主键连接，比较末列长度差 —— 预期 lf 每行 +1，crlf 每行 0
SELECT 'lf'   AS t, CHAR_LENGTH(l.n_comment) - CHAR_LENGTH(g.n_comment) AS len_diff, COUNT(*) AS n_rows
  FROM e02_nation_lf l JOIN nation g ON g.n_nationkey = l.n_nationkey GROUP BY CHAR_LENGTH(l.n_comment) - CHAR_LENGTH(g.n_comment)
UNION ALL
SELECT 'crlf', CHAR_LENGTH(c.n_comment) - CHAR_LENGTH(g.n_comment), COUNT(*)
  FROM e02_nation_crlf c JOIN nation g ON g.n_nationkey = c.n_nationkey GROUP BY CHAR_LENGTH(c.n_comment) - CHAR_LENGTH(g.n_comment);

-- 证据 4：按"注释原文"等值连接金表的命中行数 —— 预期 lf 0（业务上"查不到"）/ crlf 25
SELECT 'lf' AS t, COUNT(*) AS hits_on_n_comment FROM e02_nation_lf l JOIN nation g ON g.n_comment = l.n_comment
UNION ALL SELECT 'crlf', COUNT(*) FROM e02_nation_crlf c JOIN nation g ON g.n_comment = c.n_comment;

-- 证据 5：只有末列受影响 —— 非末列 n_name、n_regionkey 与金表逐行相等的行数（lf 也应是 25）
SELECT 'lf' AS t, SUM(l.n_name = g.n_name AND l.n_regionkey = g.n_regionkey) AS non_last_cols_equal, COUNT(*) AS n_rows
  FROM e02_nation_lf l JOIN nation g ON g.n_nationkey = l.n_nationkey
UNION ALL SELECT 'crlf', SUM(c.n_name = g.n_name AND c.n_regionkey = g.n_regionkey), COUNT(*)
  FROM e02_nation_crlf c JOIN nation g ON g.n_nationkey = c.n_nationkey;

-- 证据 6：整表校验和与末列最大长度 —— crlf 与金表完全一致；lf 的最大长度 115 = 114 + 1，仍小于上限 152 → 不报错
SELECT 'nation（金表）' AS t, SUM(CRC32(CONCAT_WS('|', n_nationkey, n_name, n_regionkey, n_comment))) AS crc_sum, MAX(CHAR_LENGTH(n_comment)) AS max_len FROM nation
UNION ALL SELECT 'e02_nation_crlf', SUM(CRC32(CONCAT_WS('|', n_nationkey, n_name, n_regionkey, n_comment))), MAX(CHAR_LENGTH(n_comment)) FROM e02_nation_crlf
UNION ALL SELECT 'e02_nation_lf',   SUM(CRC32(CONCAT_WS('|', n_nationkey, n_name, n_regionkey, n_comment))), MAX(CHAR_LENGTH(n_comment)) FROM e02_nation_lf;

-- 清理本实验副本
DROP TABLE e02_nation_lf;
DROP TABLE e02_nation_crlf;
SHOW TABLES LIKE 'e02%';
