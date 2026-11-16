-- 第 2 章 · [U2] 反证：经 TCP（非本地 socket）设置 secure_file_priv 是否被拒
-- 指导书 §2.3.4："由于安全原因，设置系统变量 secure_file_priv 时，只能通过本地 Socket 连接数据库执行"
-- 运行（一次性探针，不进 load_tpch.sh）：bash scripts/run_sql.sh -f sql/exp02/02a_sfp_tcp_probe.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

SHOW VARIABLES LIKE 'secure_file_priv';
SET GLOBAL secure_file_priv = '/root/tpch';   -- 预期报错（非本地 socket）
SHOW VARIABLES LIKE 'secure_file_priv';
