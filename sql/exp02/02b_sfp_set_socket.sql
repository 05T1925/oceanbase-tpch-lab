-- 第 2 章 · [U2] 经容器内本地 socket 连接【业务租户 test】设置 secure_file_priv
-- 指导书 §2.3.4 用 `obclient -S /root/ob/run/sql.s-ock -uroot@sys` 在 sys 租户上设：
--   ① socket 路径 sql.s-ock 是排版错字，实际为 /root/ob/run/sql.sock（find /root/ob -name '*.sock' 确认）；
--   ② secure_file_priv 是租户级变量，在 sys 上设对 test 租户的 LOAD DATA 无效，必须连业务租户设。
-- 运行：bash scripts/run_sql.sh -S sql/exp02/02b_sfp_set_socket.sql
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();

SET GLOBAL secure_file_priv = '/root/tpch';
-- GLOBAL 变量对新会话生效：本会话里 SHOW VARIABLES 仍可能是旧值，以 02c（新连接）为准
SHOW GLOBAL VARIABLES LIKE 'secure_file_priv';
