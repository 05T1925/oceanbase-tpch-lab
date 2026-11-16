# 截图待办清单

> 规则：每章 5～10 张，只拍关键证据；文件存到 `evidence/screenshots/expNN/`，单张 <300 KB。
> 终端统一用 Git Bash（或 Windows Terminal 里的 Git Bash），先 `cd` 到 `Experiment/lab` 并 `export MSYS_NO_PATHCONV=1`。
> 交互会话：`bash scripts/ob_sql.sh`（test 租户、库 tpch_2024212936）；`bash scripts/ob_sql.sh sys`（sys 租户）。

## 第 2 章 · 安装部署与建表导入（P1 登记：环境类）

- [ ] S2-1 | 目的：容器部署成功 | 操作：在 Git Bash 执行 `docker ps --filter name=oblab` 和 `docker logs oblab 2>&1 \| tail -3` | 应看到：oblab Up、端口 127.0.0.1:2881->2881、最后一行 `boot success!` | 存为：evidence/screenshots/exp02/S2-1.png
- [ ] S2-2 | 目的：sys 租户登录与版本、租户列表 | 操作：`bash scripts/ob_sql.sh sys` 后执行 `SELECT VERSION(); SELECT tenant_id, tenant_name, tenant_type, compatibility_mode, status FROM oceanbase.DBA_OB_TENANTS;` | 应看到：`5.7.25-OceanBase_CE-v4.2.1.7`；sys / META$1002 / test 三个租户 NORMAL | 存为：evidence/screenshots/exp02/S2-2.png
- [ ] S2-3 | 目的：业务租户登录、身份标识、关键变量 | 操作：`bash scripts/ob_sql.sh` 后执行 `SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER(); SELECT @@sql_mode, @@transaction_isolation;` | 应看到：库 tpch_2024212936、root@%、sql_mode 不含 ONLY_FULL_GROUP_BY、READ-COMMITTED | 存为：evidence/screenshots/exp02/S2-3.png
- [ ] S2-4 | 目的：建库字符集 | 操作：同一会话执行 `SHOW CREATE DATABASE tpch_2024212936;` | 应看到：`DEFAULT CHARACTER SET = utf8mb4 REPLICA_NUM = 1` | 存为：evidence/screenshots/exp02/S2-4.png
- [ ] S2-5 | 目的：secure_file_priv 只能经本地 socket 在业务租户设置（指导书勘误证据） | 操作：①`bash scripts/ob_sql.sh` 里执行 `SET GLOBAL secure_file_priv = '/root/tpch';`；②另开 `docker exec -it oblab obclient -S /root/ob/run/sql.sock -uroot@test -pObTest2936` 执行同一句和 `SHOW GLOBAL VARIABLES LIKE 'secure_file_priv';` | 应看到：① `ERROR 1235 … not by unix socket connection not supported`；② 成功且值为 /root/tpch | 存为：evidence/screenshots/exp02/S2-5.png
- [ ] S2-6 | 目的：导入 lineitem 的输出（CRLF 写法 + 耗时） | 操作：打开 `logs/exp02/02_load.log`，截 lineitem 那条 `LOAD DATA … LINES TERMINATED BY '\r\n'` 及其 `Query OK, 1199969 rows affected (33.979 sec)` / `Records … Skipped: 0 Warnings: 0` 段落（不必重跑导入） | 应看到：如左 | 存为：evidence/screenshots/exp02/S2-6.png
- [ ] S2-7 | 目的：金表校验 —— 行数、`\r` 计数全 0（含阳性对照）、校验和 | 操作：`bash scripts/run_sql.sh sql/exp02/verify_tpch.sql` 后截终端中 [1][2][4] 三段表格 | 应看到：8 表行数 = 5/25/2000/40000/160000/30000/300000/1199969；cr.* 全 0、cr_probe=1；sum 值与 ENV.md §6 一致 | 存为：evidence/screenshots/exp02/S2-7.png
- [ ] S2-8 | 目的：awk 独立交叉验证 | 操作：`bash scripts/awk_checksums.sh` 截 [4] 段 | 应看到：9 项 sum/min/max 与 S2-7 逐位一致 | 存为：evidence/screenshots/exp02/S2-8.png
- [ ] S2-9 | 目的：8 PK + 8 FK 已建立 | 操作：`bash scripts/ob_sql.sh` 执行 `SELECT constraint_type, COUNT(*) FROM information_schema.TABLE_CONSTRAINTS WHERE table_schema=DATABASE() GROUP BY constraint_type; SELECT constraint_name, table_name, referenced_table_name FROM information_schema.REFERENTIAL_CONSTRAINTS WHERE constraint_schema=DATABASE();` | 应看到：PRIMARY KEY 8、FOREIGN KEY 8；8 条外键参照关系 | 存为：evidence/screenshots/exp02/S2-9.png
- [ ] S2-10 | 目的：抽样查看 | 操作：同一会话执行 `SELECT * FROM lineitem ORDER BY RAND() LIMIT 10;` | 应看到：10 行，字段对齐，l_comment 末尾无异常 | 存为：evidence/screenshots/exp02/S2-10.png
