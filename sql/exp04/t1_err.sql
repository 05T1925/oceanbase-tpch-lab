-- 第 4 章 · T1（故意报错）：指导书 §2.1 步骤 2 给出的非空约束语法 "alter table 表名 alter column 字段名 set not null"
--   这是 PostgreSQL / openGauss 的语法，MySQL 模式下预期语法错误；MySQL 用 MODIFY（见 t1c）
-- 运行：bash scripts/run_sql.sh -f sql/exp04/t1_err.sql（-f 下退出码恒 0，以日志 ERROR 行为准）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

ALTER TABLE e04_supplier2 ALTER COLUMN s_address SET NOT NULL;

-- MySQL 的 ALTER COLUMN 只能设置/删除默认值：这两句应成功（随后恢复原默认值，不改变 t1c 的最终结构）
ALTER TABLE e04_supplier2 ALTER COLUMN s_comment DROP DEFAULT;
ALTER TABLE e04_supplier2 ALTER COLUMN s_comment SET DEFAULT '';
SELECT column_name, is_nullable, column_default FROM information_schema.COLUMNS
 WHERE table_schema = DATABASE() AND table_name = 'e04_supplier2' AND column_name IN ('s_address', 's_comment');
