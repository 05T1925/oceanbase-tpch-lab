-- 第 2 章 · 抽样查看（指导书 02 v1.4 §2.3.4 末尾：select * from lineitem order by rand() limit 10;）
-- 每张表随机抽几行，肉眼确认字段对齐、末列无多余字符；ORDER BY RAND() 每次结果不同
-- 运行：bash scripts/run_sql.sh sql/exp02/05_sample.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

SELECT * FROM region;
SELECT * FROM nation   ORDER BY RAND() LIMIT 5;
SELECT * FROM supplier ORDER BY RAND() LIMIT 5;
SELECT * FROM part     ORDER BY RAND() LIMIT 5;
SELECT * FROM partsupp ORDER BY RAND() LIMIT 5;
SELECT * FROM customer ORDER BY RAND() LIMIT 5;
SELECT * FROM orders   ORDER BY RAND() LIMIT 5;
SELECT * FROM lineitem ORDER BY RAND() LIMIT 10;
