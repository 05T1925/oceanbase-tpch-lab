-- 第 2 章 · 实验 A 对照：列宽"恰好够用"时，'\n' 多出来的 \r 才会被严格模式拦下（预期报错的演示文件）
-- 金表 n_comment 实际最大长度 114（ENV.md §6），这里把副本列定义成 VARCHAR(114)：
--   '\n'   → 最长那行 114 + \r = 115 > 114 → 预期报错（Data too long 一类，以实测为准）
--   '\r\n' → 114 ≤ 114 → 应成功（对照组，证明列宽对干净数据恰好够用）
-- 副本 e02_nation_tight 在末尾删除。运行：bash scripts/run_sql.sh -f sql/exp02/07b_crlf_tight_err.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SELECT @@sql_mode;

-- 金表里 n_comment 最长的几行
SELECT n_nationkey, n_name, CHAR_LENGTH(n_comment) AS len FROM nation ORDER BY len DESC, n_nationkey LIMIT 3;

DROP TABLE IF EXISTS e02_nation_tight;
CREATE TABLE e02_nation_tight (n_nationkey INTEGER NOT NULL, n_name CHAR(25) NOT NULL, n_regionkey INTEGER NOT NULL, n_comment VARCHAR(114));

-- (1) 照抄指导书 '\n'：预期报错
LOAD DATA INFILE '/root/tpch/nation.txt' INTO TABLE e02_nation_tight FIELDS TERMINATED BY '|' LINES TERMINATED BY '\n';
SHOW WARNINGS;
-- 报错后表里还剩几行（整条语句回滚 → 0；逐行处理 → 部分行）
SELECT COUNT(*) AS rows_after_lf_load FROM e02_nation_tight;

-- (2) 对照：同一张表改用 '\r\n'
TRUNCATE TABLE e02_nation_tight;
LOAD DATA INFILE '/root/tpch/nation.txt' INTO TABLE e02_nation_tight FIELDS TERMINATED BY '|' LINES TERMINATED BY '\r\n';
SELECT COUNT(*) AS rows_after_crlf_load, MAX(CHAR_LENGTH(n_comment)) AS max_len,
       SUM(n_comment LIKE CONCAT('%', CHAR(13))) AS rows_ending_with_cr
  FROM e02_nation_tight;

DROP TABLE e02_nation_tight;
SHOW TABLES LIKE 'e02%';
