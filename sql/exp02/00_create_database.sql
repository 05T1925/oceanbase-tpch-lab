-- 第 2 章 · 建库（指导书 02 v1.4 §2.3.2）
-- 指导书：CREATE DATABASE tpc DEFAULT CHARACTER SET UTF8;
-- 本实验：库名带学号，字符集直接写 utf8mb4（指导书写 UTF8，OB 实际也存成 utf8mb4）；IF NOT EXISTS 便于重置脚本幂等
-- 运行：bash scripts/run_sql.sh -D - sql/exp02/00_create_database.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

CREATE DATABASE IF NOT EXISTS tpch_2024212936 DEFAULT CHARACTER SET utf8mb4;

SHOW CREATE DATABASE tpch_2024212936;
SHOW DATABASES;
