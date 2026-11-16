# 截图待办清单

> 规则：每章 5～10 张，只拍关键证据；文件存到 `evidence/screenshots/expNN/`，单张 <300 KB。
> 终端统一用 Git Bash（或 Windows Terminal 里的 Git Bash），先 `cd` 到 `Experiment/lab` 并 `export MSYS_NO_PATHCONV=1`。
> 交互会话：`bash scripts/ob_sql.sh`（test 租户、库 tpch_2024212936）；`bash scripts/ob_sql.sh sys`（sys 租户）。

## 第 1 章 · TPC-H 数据建模（P1b 登记）
> 下列 SQL 都是只读查询，在 `bash scripts/ob_sql.sh` 打开的会话里逐条粘贴执行即可；先执行 `SET ob_query_timeout = 600000000;`。

- [ ] S1-1 | 目的：数据集最大的偏离——客户全在 ALGERIA（A4） | 操作：在 ob_sql.sh 会话执行 `SELECT c.c_nationkey, n.n_name, COUNT(*) AS customers FROM customer c JOIN nation n ON n.n_nationkey = c.c_nationkey GROUP BY c.c_nationkey, n.n_name;` 和 `SELECT LEFT(c_phone,2) AS prefix, COUNT(*) FROM customer GROUP BY LEFT(c_phone,2);` | 应看到：只有一行 `0 / ALGERIA / 30000`；电话前缀只有 `10 / 30000` | 存为：evidence/screenshots/exp01/S1-1.png
- [ ] S1-2 | 目的：指导书"每国 supplier:customer≈1:15"不成立 | 操作：执行 `sql/exp01/01_cardinality.sql` 中 [C8] 的 25 国 LEFT JOIN 查询（从 nation 出发的那条，复制粘贴） | 应看到：25 行，供应商 60～96，customers 只有 ALGERIA = 30000，其余 24 国为 0 | 存为：evidence/screenshots/exp01/S1-2.png
- [ ] S1-3 | 目的：基数关系核验（1:1～7、1:4、1:80） | 操作：执行 `SELECT n AS lines_per_order, COUNT(*) AS orders FROM (SELECT l_orderkey, COUNT(*) AS n FROM lineitem GROUP BY l_orderkey) t GROUP BY n ORDER BY n;` 以及 `SELECT MIN(c), MAX(c) FROM (SELECT ps_partkey, COUNT(*) c FROM partsupp GROUP BY ps_partkey) t;`、`SELECT MIN(c), MAX(c) FROM (SELECT ps_suppkey, COUNT(*) c FROM partsupp GROUP BY ps_suppkey) t;` | 应看到：1～7 各约 4.3 万单；4/4；80/80 | 存为：evidence/screenshots/exp01/S1-3.png
- [ ] S1-4 | 目的：其他数据偏离汇总 | 操作：执行 `SELECT COUNT(DISTINCT p_name), COUNT(DISTINCT p_type) FROM part; SELECT MIN(ps_availqty), MAX(ps_availqty) FROM partsupp; SELECT MIN(o_shippriority), MAX(o_shippriority) FROM orders; SELECT SUM(l_shipdate > l_commitdate), COUNT(*) FROM lineitem;` | 应看到：1、1；1、1；0、0；903703、1199969 | 存为：evidence/screenshots/exp01/S1-4.png
- [ ] S1-5 | 目的：优化器利用外键消除反连接 | 操作：执行 `EXPLAIN SELECT COUNT(*) FROM lineitem l WHERE NOT EXISTS (SELECT 1 FROM partsupp ps WHERE ps.ps_partkey = l.l_partkey AND ps.ps_suppkey = l.l_suppkey);` 与把两处连接键改成 `l.l_partkey + 0`、`l.l_suppkey + 0` 后的同一条 EXPLAIN | 应看到：前者只有 SCALAR GROUP BY + TABLE FULL SCAN（带 `startup_filter([0])`）；后者出现 HASH RIGHT ANTI JOIN | 存为：evidence/screenshots/exp01/S1-5.png

## 第 2 章 · 安装部署与建表导入（P1 登记：环境类）

- [ ] S2-1 | 目的：容器部署成功 | 操作：在 Git Bash 执行 `docker ps --filter name=oblab` 和 `docker logs oblab 2>&1 | tail -3` | 应看到：oblab Up、端口 127.0.0.1:2881->2881、最后一行 `boot success!` | 存为：evidence/screenshots/exp02/S2-1.png
- [ ] S2-2 | 目的：sys 租户登录与版本、租户列表 | 操作：`bash scripts/ob_sql.sh sys` 后执行 `SELECT VERSION(); SELECT tenant_id, tenant_name, tenant_type, compatibility_mode, status FROM oceanbase.DBA_OB_TENANTS;` | 应看到：`5.7.25-OceanBase_CE-v4.2.1.7`；sys / META$1002 / test 三个租户 NORMAL | 存为：evidence/screenshots/exp02/S2-2.png
- [ ] S2-3 | 目的：业务租户登录、身份标识、关键变量 | 操作：`bash scripts/ob_sql.sh` 后执行 `SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER(); SELECT @@sql_mode, @@transaction_isolation;` | 应看到：库 tpch_2024212936、root@%、sql_mode 不含 ONLY_FULL_GROUP_BY、READ-COMMITTED | 存为：evidence/screenshots/exp02/S2-3.png
- [ ] S2-4 | 目的：建库字符集 | 操作：同一会话执行 `SHOW CREATE DATABASE tpch_2024212936;` | 应看到：`DEFAULT CHARACTER SET = utf8mb4 REPLICA_NUM = 1` | 存为：evidence/screenshots/exp02/S2-4.png
- [ ] S2-5 | 目的：secure_file_priv 只能经本地 socket 在业务租户设置（指导书勘误证据） | 操作：①`bash scripts/ob_sql.sh` 里执行 `SET GLOBAL secure_file_priv = '/root/tpch';`；②另开 `docker exec -it oblab obclient -S /root/ob/run/sql.sock -uroot@test -pObTest2936` 执行同一句和 `SHOW GLOBAL VARIABLES LIKE 'secure_file_priv';` | 应看到：① `ERROR 1235 … not by unix socket connection not supported`；② 成功且值为 /root/tpch | 存为：evidence/screenshots/exp02/S2-5.png
- [ ] S2-6 | 目的：导入 lineitem 的输出（CRLF 写法 + 耗时） | 操作：打开 `logs/exp02/02_load.log`，截 lineitem 那条 `LOAD DATA … LINES TERMINATED BY '\r\n'` 及其 `Query OK, 1199969 rows affected (33.979 sec)` / `Records … Skipped: 0 Warnings: 0` 段落（不必重跑导入） | 应看到：如左 | 存为：evidence/screenshots/exp02/S2-6.png
- [ ] S2-7 | 目的：金表校验 —— 行数、`\r` 计数全 0（含阳性对照）、校验和 | 操作：`bash scripts/run_sql.sh sql/exp02/verify_tpch.sql` 后截终端中 [1][2][4] 三段表格 | 应看到：8 表行数 = 5/25/2000/40000/160000/30000/300000/1199969；cr.* 全 0、cr_probe=1；sum 值与 ENV.md §6 一致 | 存为：evidence/screenshots/exp02/S2-7.png
- [ ] S2-8 | 目的：awk 独立交叉验证 | 操作：`bash scripts/awk_checksums.sh` 截 [4] 段 | 应看到：9 项 sum/min/max 与 S2-7 逐位一致 | 存为：evidence/screenshots/exp02/S2-8.png
- [ ] S2-9 | 目的：8 PK + 8 FK 已建立 | 操作：`bash scripts/ob_sql.sh` 执行 `SELECT constraint_type, COUNT(*) FROM information_schema.TABLE_CONSTRAINTS WHERE table_schema=DATABASE() GROUP BY constraint_type; SELECT constraint_name, table_name, referenced_table_name FROM information_schema.REFERENTIAL_CONSTRAINTS WHERE constraint_schema=DATABASE();` | 应看到：PRIMARY KEY 8、FOREIGN KEY 8；8 条外键参照关系 | 存为：evidence/screenshots/exp02/S2-9.png
- [ ] S2-10 | 目的：抽样查看 | 操作：同一会话执行 `SELECT * FROM lineitem ORDER BY RAND() LIMIT 10;` | 应看到：10 行，字段对齐，l_comment 末尾无异常 | 存为：evidence/screenshots/exp02/S2-10.png

### 第 2 章 · P1b 追加（实验 A / ODC）
- [ ] S2-11 | 目的：实验 A——照抄指导书 `'\n'` 导入的数据在终端里的样子，与指导书第 26 页截图对照 | 操作：在 Git Bash 执行 `sed -n '/^SELECT \* FROM e02_region_lf$/,/^SELECT l.r_regionkey/p' logs/exp02/07a_crlf_guide_repro.log`（直接显示 P1b 留下的原始日志，不碰数据库）；再执行 `grep -A8 'rows_ending_with_cr' logs/exp02/07_crlf_trap.log | grep '^|' | head -4` | 应看到：e02_region_lf 的 5 个数据行没有右边框、行首变成 ` |`（与指导书截图同样错位），下方金表 region 显示正常；第二条命令显示 lf 25 / crlf 0 / 金表 0 | 存为：evidence/screenshots/exp02/S2-11.png
- [ ] S2-12 | 目的：（**可选**）ODC 图形化连接与浏览 8 张表（指导书 §2.4） | 操作：先关掉浏览器等大程序；安装 ODC 桌面版 → 新建连接：主机 127.0.0.1、端口 2881、用户 `root@test`、密码 `ObTest2936` → 打开库 tpch_2024212936，展开 8 张表并打开 lineitem 的数据预览 | 应看到：连接成功，8 张表与数据 | 存为：evidence/screenshots/exp02/S2-12.png
