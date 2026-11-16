-- 第 2 章 · 实验 A 补充：复现指导书 02 §2.3.4 的 region 截图（PDF 第 26 页）
-- 指导书截图里 `select * from region` 的数据行【没有右边框 |、行首变成 " |"】，而表头正常 ——
-- 这是值末尾的 \r 让终端光标回到行首、随后的 " |" 覆盖了行首两个字符。本文件用同一条 '\n' 导入语句复现它。
-- 注意：本日志里 SELECT * FROM e02_region_lf 的输出含原始 \r 字符（这正是证据），用 cat 查看会出现与指导书相同的错位。
-- 副本 e02_region_lf 在末尾删除。运行：bash scripts/run_sql.sh sql/exp02/07a_crlf_guide_repro.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

DROP TABLE IF EXISTS e02_region_lf;
CREATE TABLE e02_region_lf (r_regionkey INTEGER NOT NULL, r_name CHAR(25) NOT NULL, r_comment VARCHAR(152));

-- 与指导书原句一致（只换了文件路径）
load data infile '/root/tpch/region.txt' into table e02_region_lf fields terminated by '|' lines terminated by '\n';

-- 终端显示：与指导书截图相同的错位
SELECT * FROM e02_region_lf;
-- 金表对照：显示正常
SELECT * FROM region;
-- 量化：末列长度 29 vs 28（列宽因此多 1，正是指导书截图里 R_COMMENT 列横线多出的一格）
SELECT l.r_regionkey, CHAR_LENGTH(l.r_comment) AS lf_len, CHAR_LENGTH(g.r_comment) AS gold_len, HEX(RIGHT(l.r_comment, 1)) AS lf_last_char_hex
  FROM e02_region_lf l JOIN region g ON g.r_regionkey = l.r_regionkey ORDER BY l.r_regionkey;

DROP TABLE e02_region_lf;
SHOW TABLES LIKE 'e02%';
