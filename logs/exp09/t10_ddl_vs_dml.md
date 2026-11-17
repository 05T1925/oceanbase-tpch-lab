# t10_ddl_vs_dml · T10 加做：DDL 与 DML 并发——T1 持有行锁时另一会话 ALTER TABLE ADD COLUMN

- 目的：e09_nation：T1 更新一行未提交；T2（语句超时 30 s）执行 ALTER TABLE ADD COLUMN；mon 查 GV$OB_LOCKS 看是否出现 TM 类锁；随后 T1 继续操作并提交。
- 运行：13:03:01.473 ～ 13:03:02.613（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501264
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t10_ddl_vs_dml_session1.sql`、`sql/exp09/t10_ddl_vs_dml_session2.sql`、`sql/exp09/t10_ddl_vs_dml_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501265 | 3221501266 | root@% | 1 | READ-COMMITTED | 事务 T1（DML） |
| s2 | 窗口2 | 3221501267 | 3221501268 | root@% | 1 | READ-COMMITTED | DDL 会话 |
| mon | 窗口3（监控） | 3221501269 | 3221501270 | root@% | 1 | READ-COMMITTED | 监控 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DROP TABLE IF EXISTS e09_t3_tmp` → OK, rowcount=0
- `DROP TABLE IF EXISTS e09_nation` → OK, rowcount=0
- `CREATE TABLE e09_nation LIKE nation` → OK, rowcount=0
- `INSERT INTO e09_nation SELECT * FROM nation` → OK, rowcount=25

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:03:02.186 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:02.185057 | 13:03:02.187211 | [conn_id, ac, iso, srv_now] (3221501265, 1, READ-COMMITTED, 2026-11-17 13:03:02.186132)（1 行） | 0.001 s  |  |  |
| 2 | 13:03:02.190 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:02.188292 | 13:03:02.191532 | [conn_id, ac, iso, srv_now] (3221501267, 1, READ-COMMITTED, 2026-11-17 13:03:02.190452)（1 行） | 0.001 s  |  |  |
| 3 | 13:03:02.193 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:02.192604 | 13:03:02.194778 | [conn_id, ac, iso, srv_now] (3221501269, 1, READ-COMMITTED, 2026-11-17 13:03:02.193707)（1 行） | 0.001 s  |  |  |
| 4 | 13:03:02.197 | s1 |  | `SET ob_query_timeout = 120000000` | 13:03:02.196948 | 13:03:02.199128 | OK, rowcount=0 | 0.001 s  |  |  |
| 5 | 13:03:02.200 | s2 | DDL 最多等 30 s | `SET ob_query_timeout = 30000000` | 13:03:02.199128 | 13:03:02.201286 | OK, rowcount=0 | 0.001 s  |  |  |
| 6 | 13:03:02.203 | s1 |  | `START TRANSACTION` | 13:03:02.202371 | 13:03:02.204558 | OK, rowcount=0 | 0.001 s  |  |  |
| 7 | 13:03:02.207 | s1 |  | `UPDATE e09_nation SET n_comment = 'T10 dml' WHERE n_nationkey = 1` | 13:03:02.205637 | 13:03:02.211053 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.005 s  | 影响 1 行 | ✔ |
| 8 | 13:03:02.213 | mon | DDL 之前 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2` | 13:03:02.212139 | 13:03:02.220821 | [trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block] (1046355, TM, 200118, NULL, RX, NONE, 8916, 0, 0) (1046355, TR, 200118, 1046355-{"INT":1}, X, NONE, 5842, 0, 0) (1046355, TX, 1046355, NULL, X, NONE, 7006, 0, 0)（3 行） | 0.007 s  |  |  |
| 9 | 13:03:02.224 | s2 | DDL：等待还是直接执行？ | `ALTER TABLE e09_nation ADD COLUMN n_t10 INT` | 13:03:02.222973 | 13:03:02.289144 | OK, rowcount=0 | 0.065 s （在 5 s 探测窗口内返回） |  |  |
| 10 | 13:03:02.295 | mon | DDL 进行中 / 之后 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2` | 13:03:02.291298 | 13:03:02.307536 | [trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block] (1046355, TM, 200118, NULL, RX, NONE, 95242, 0, 0) (1046355, TR, 200118, 1046355-{"INT":1}, X, NONE, 88201, 0, 0) (1046355, TX, 1046355, NULL, X, NONE, 89417, 0, 0)（3 行） | 0.012 s  |  |  |
| 11 | 13:03:02.309 | mon |  | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501265, 3221501267) ORDER BY session_id` | 13:03:02.308620 | 13:03:02.313007 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501265, 1046355, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:02.203449)（1 行） | 0.004 s  |  |  |
| 12 | 13:03:02.315 | s1 | T1 继续写 | `UPDATE e09_nation SET n_comment = 'T10 dml 2' WHERE n_nationkey = 2` | 13:03:02.314078 | 13:03:02.318408 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.003 s  |  |  |
| 13 | 13:03:02.321 | s1 |  | `COMMIT` | 13:03:02.320603 | 13:03:02.334646 | OK, rowcount=0 | 0.014 s  |  |  |
| 14 | 13:03:02.336 | s2 |  | 等待本会话挂起的语句返回 | 13:03:02.336821 |  |  |  |  |  |
| 15 | 13:03:02.339 | mon |  | `SELECT n_nationkey, n_comment FROM e09_nation WHERE n_nationkey IN (1, 2) ORDER BY n_nationkey` | 13:03:02.337891 | 13:03:02.344353 | [n_nationkey, n_comment] (1, T10 dml) (2, T10 dml 2)（2 行） | 0.005 s  |  |  |
| 16 | 13:03:02.346 | mon |  | `SELECT COUNT(*) AS has_n_t10 FROM information_schema.COLUMNS WHERE table_schema = DATABASE() AND table_name = 'e09_nation' AND column_name = 'n_t10'` | 13:03:02.345431 | 13:03:02.348649 | has_n_t10 = 1 | 0.002 s  |  |  |

## 自动小结

- 预期核对：1 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DROP TABLE IF EXISTS e09_t3_tmp` → OK, rowcount=0；`DROP TABLE IF EXISTS e09_nation` → OK, rowcount=0；`CREATE TABLE e09_nation LIKE nation` → OK, rowcount=0；`INSERT INTO e09_nation SELECT * FROM nation` → OK, rowcount=25

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DROP TABLE IF EXISTS e09_t3_tmp;`<br>`DROP TABLE IF EXISTS e09_nation;`<br>`CREATE TABLE e09_nation LIKE nation;`<br>`INSERT INTO e09_nation SELECT * FROM nation;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501265, 1, READ-COMMITTED, 2026-11-17 13:03:02.186132)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501267, 1, READ-COMMITTED, 2026-11-17 13:03:02.190452)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501269, 1, READ-COMMITTED, 2026-11-17 13:03:02.193707)（1 行） |
| 4 | 窗口1 |  | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 5 | 窗口2 | DDL 最多等 30 s | `SET ob_query_timeout = 30000000;` | OK, rowcount=0 |
| 6 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 7 | 窗口1 |  | `UPDATE e09_nation SET n_comment = 'T10 dml' WHERE n_nationkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 8 | 窗口3（监控） | DDL 之前 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;` | [trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block] (1046355, TM, 200118, NULL, RX, NONE, 8916, 0, 0) (1046355, TR, 200118, 1046355-{"INT":1}, X, NONE, 5842, 0, 0) (1046355, TX, 1046355, NULL, X, NONE, 7006, 0, 0)（3 行） |
| 9 | 窗口2 | DDL：等待还是直接执行？ | `ALTER TABLE e09_nation ADD COLUMN n_t10 INT;` | OK, rowcount=0 |
| 10 | 窗口3（监控） | DDL 进行中 / 之后 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;` | [trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block] (1046355, TM, 200118, NULL, RX, NONE, 95242, 0, 0) (1046355, TR, 200118, 1046355-{"INT":1}, X, NONE, 88201, 0, 0) (1046355, TX, 1046355, NULL, X, NONE, 89417, 0, 0)（3 行） |
| 11 | 窗口3（监控） |  | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501265, 1046355, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:02.203449)（1 行） |
| 12 | 窗口1 | T1 继续写 | `UPDATE e09_nation SET n_comment = 'T10 dml 2' WHERE n_nationkey = 2;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 13 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 14 | 窗口2 |  | 等该窗口被阻塞的语句返回 | |
| 15 | 窗口3（监控） |  | `SELECT n_nationkey, n_comment FROM e09_nation WHERE n_nationkey IN (1, 2) ORDER BY n_nationkey;` | [n_nationkey, n_comment] (1, T10 dml) (2, T10 dml 2)（2 行） |
| 16 | 窗口3（监控） |  | `SELECT COUNT(*) AS has_n_t10 FROM information_schema.COLUMNS WHERE table_schema = DATABASE() AND table_name = 'e09_nation' AND column_name = 'n_t10';` | has_n_t10 = 1 |
| 末 | 窗口1 | 清理 | `DROP TABLE IF EXISTS e09_t3_tmp;`<br>`DROP TABLE IF EXISTS e09_nation;`<br>`CREATE TABLE e09_nation LIKE nation;`<br>`INSERT INTO e09_nation SELECT * FROM nation;` |  |
