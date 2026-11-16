-- 第 2 章 · [U2] 重新连接（TCP 新会话）后核对 secure_file_priv 已生效
-- 运行：bash scripts/run_sql.sh sql/exp02/02c_sfp_check.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

SHOW VARIABLES LIKE 'secure_file_priv';
SHOW GLOBAL VARIABLES LIKE 'secure_file_priv';
