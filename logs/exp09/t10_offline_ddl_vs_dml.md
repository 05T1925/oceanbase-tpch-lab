# t10_offline_ddl_vs_dml · T10 加做（对照）：T1 持有行锁时另一会话执行离线 DDL（DROP COLUMN）

- 目的：与 t10_ddl_vs_dml 相同，只把 DDL 换成需要重组数据的 DROP COLUMN（t3 中耗时约 1 s，属离线 DDL）：观察 DDL 是否要等 T1 的事务、锁视图中是否出现 DDL 对 TM 锁的请求，以及 T1 之后能否继续写和提交。
- 运行：13:03:47.782 ～ 13:03:55.911（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501366
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t10_offline_ddl_vs_dml_session1.sql`、`sql/exp09/t10_offline_ddl_vs_dml_session2.sql`、`sql/exp09/t10_offline_ddl_vs_dml_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501367 | 3221501368 | root@% | 1 | READ-COMMITTED | 事务 T1（DML） |
| s2 | 窗口2 | 3221501369 | 3221501370 | root@% | 1 | READ-COMMITTED | DDL 会话 |
| mon | 窗口3（监控） | 3221501371 | 3221501372 | root@% | 1 | READ-COMMITTED | 监控 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DROP TABLE IF EXISTS e09_t3_tmp` → OK, rowcount=0
- `DROP TABLE IF EXISTS e09_nation` → OK, rowcount=0
- `CREATE TABLE e09_nation LIKE nation` → OK, rowcount=0
- `INSERT INTO e09_nation SELECT * FROM nation` → OK, rowcount=25

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:03:48.482 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:48.482256 | 13:03:48.485481 | [conn_id, ac, iso, srv_now] (3221501367, 1, READ-COMMITTED, 2026-11-17 13:03:48.483328)（1 行） | 0.001 s  |  |  |
| 2 | 13:03:48.486 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:48.486598 | 13:03:48.488754 | [conn_id, ac, iso, srv_now] (3221501369, 1, READ-COMMITTED, 2026-11-17 13:03:48.487679)（1 行） | 0.001 s  |  |  |
| 3 | 13:03:48.490 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:48.489834 | 13:03:48.493113 | [conn_id, ac, iso, srv_now] (3221501371, 1, READ-COMMITTED, 2026-11-17 13:03:48.490930)（1 行） | 0.002 s  |  |  |
| 4 | 13:03:48.494 | s1 |  | `SET ob_query_timeout = 120000000` | 13:03:48.494172 | 13:03:48.496347 | OK, rowcount=0 | 0.001 s  |  |  |
| 5 | 13:03:48.498 | s2 | DDL 最多等 30 s | `SET ob_query_timeout = 30000000` | 13:03:48.497402 | 13:03:48.499567 | OK, rowcount=0 | 0.001 s  |  |  |
| 6 | 13:03:48.501 | s1 |  | `START TRANSACTION` | 13:03:48.501747 | 13:03:48.502817 | OK, rowcount=0 | 0.001 s  |  |  |
| 7 | 13:03:48.505 | s1 |  | `UPDATE e09_nation SET n_name = 'ARGENTINA-T10' WHERE n_nationkey = 1` | 13:03:48.504990 | 13:03:48.527726 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.021 s  | 影响 1 行 | ✔ |
| 8 | 13:03:48.529 | mon | DDL 之前 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2` | 13:03:48.528826 | 13:03:48.539718 | [trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block] (1046582, TM, 200120, NULL, RX, NONE, 11563, 0, 0) (1046582, TR, 200120, 1046582-{"INT":1}, X, NONE, 7966, 0, 0) (1046582, TX, 1046582, NULL, X, NONE, 9362, 0, 0)（3 行） | 0.009 s  |  |  |
| 9 | 13:03:48.539 | s2 | 离线 DDL：等待还是直接执行？ | `ALTER TABLE e09_nation DROP COLUMN n_comment` | （见返回行） |  | ⏳ 已发出，等待中 |  |  |  |
| 9… | 13:03:54.542 | s2 |  | （主线程探测） | 13:03:54.542144 |  | 仍阻塞：已等 6 s |  |  |  |
| 10 | 13:03:54.546 | mon | DDL 发出后 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2` | 13:03:54.544511 | 13:03:54.555622 | [trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block] (1046582, TM, 200120, NULL, RX, NONE, 6027067, 6, 0) (1046582, TR, 200120, 1046582-{"INT":1}, X, NONE, 6023303, 6, 0) (1046582, TX, 1046582, NULL, X, NONE, 6024801, 6, 0)（3 行） | 0.010 s  |  |  |
| 11 | 13:03:54.560 | mon |  | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501367, 3221501369) ORDER BY session_id` | 13:03:54.557823 | 13:03:54.565524 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501367, 1046582, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:48.501747)（1 行） | 0.006 s  |  |  |
| 12 | 13:03:54.569 | s1 | T1 继续写 | `UPDATE e09_nation SET n_name = 'BRAZIL-T10' WHERE n_nationkey = 2` | 13:03:54.567750 | 13:03:54.571051 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.002 s  |  |  |
| 13 | 13:03:54.575 | s1 | T1 提交 | `COMMIT` | 13:03:54.572120 | 13:03:54.591270 | OK, rowcount=0 | 0.016 s  |  |  |
| 14 | 13:03:54.593 | s2 |  | 等待本会话挂起的语句返回 | 13:03:54.592350 |  |  |  |  |  |
| 9↩ | 13:03:55.636 | s2 | 离线 DDL：等待还是直接执行？ | 步骤 9 返回 | 13:03:48.540795 | 13:03:55.636695 | OK, rowcount=0 | 阻塞 7.096 s（服务端 7.095900 s） |  |  |
| 15 | 13:03:55.639 | mon | T1 的两次修改是否都在 | `SELECT n_nationkey, n_name FROM e09_nation WHERE n_nationkey IN (1, 2) ORDER BY n_nationkey` | 13:03:55.637778 | 13:03:55.659615 | [n_nationkey, n_name] (1, ARGENTINA-T10) (2, BRAZIL-T10)（2 行） | 0.021 s  |  |  |
| 16 | 13:03:55.663 | mon | DDL 是否完成 | `SELECT COUNT(*) AS has_n_comment FROM information_schema.COLUMNS WHERE table_schema = DATABASE() AND table_name = 'e09_nation' AND column_name = 'n_comment'` | 13:03:55.660737 | 13:03:55.663996 | has_n_comment = 0 | 0.002 s  |  |  |

## 自动小结

- 预期核对：1 ✔ / 0 ✘
- 步骤 9（s2）阻塞 7.096 s，服务端 7.095900 s，结果：OK, rowcount=0
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DROP TABLE IF EXISTS e09_t3_tmp` → OK, rowcount=0；`DROP TABLE IF EXISTS e09_nation` → OK, rowcount=0；`CREATE TABLE e09_nation LIKE nation` → OK, rowcount=0；`INSERT INTO e09_nation SELECT * FROM nation` → OK, rowcount=25

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DROP TABLE IF EXISTS e09_t3_tmp;`<br>`DROP TABLE IF EXISTS e09_nation;`<br>`CREATE TABLE e09_nation LIKE nation;`<br>`INSERT INTO e09_nation SELECT * FROM nation;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501367, 1, READ-COMMITTED, 2026-11-17 13:03:48.483328)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501369, 1, READ-COMMITTED, 2026-11-17 13:03:48.487679)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501371, 1, READ-COMMITTED, 2026-11-17 13:03:48.490930)（1 行） |
| 4 | 窗口1 |  | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 5 | 窗口2 | DDL 最多等 30 s | `SET ob_query_timeout = 30000000;` | OK, rowcount=0 |
| 6 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 7 | 窗口1 |  | `UPDATE e09_nation SET n_name = 'ARGENTINA-T10' WHERE n_nationkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 8 | 窗口3（监控） | DDL 之前 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;` | [trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block] (1046582, TM, 200120, NULL, RX, NONE, 11563, 0, 0) (1046582, TR, 200120, 1046582-{"INT":1}, X, NONE, 7966, 0, 0) (1046582, TX, 1046582, NULL, X, NONE, 9362, 0, 0)（3 行） |
| 9 | 窗口2 | 离线 DDL：等待还是直接执行？ | `ALTER TABLE e09_nation DROP COLUMN n_comment;` | **光标停住（阻塞）**；7.1 s 后返回：OK, rowcount=0 |
| 10 | 窗口3（监控） | DDL 发出后 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;` | [trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block] (1046582, TM, 200120, NULL, RX, NONE, 6027067, 6, 0) (1046582, TR, 200120, 1046582-{"INT":1}, X, NONE, 6023303, 6, 0) (1046582, TX, 1046582, NULL, X, NONE, 6024801, 6, 0)（3 行） |
| 11 | 窗口3（监控） |  | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501367, 1046582, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:48.501747)（1 行） |
| 12 | 窗口1 | T1 继续写 | `UPDATE e09_nation SET n_name = 'BRAZIL-T10' WHERE n_nationkey = 2;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 13 | 窗口1 | T1 提交 | `COMMIT;` | OK, rowcount=0 |
| 14 | 窗口2 |  | 等该窗口被阻塞的语句返回 | |
| 15 | 窗口3（监控） | T1 的两次修改是否都在 | `SELECT n_nationkey, n_name FROM e09_nation WHERE n_nationkey IN (1, 2) ORDER BY n_nationkey;` | [n_nationkey, n_name] (1, ARGENTINA-T10) (2, BRAZIL-T10)（2 行） |
| 16 | 窗口3（监控） | DDL 是否完成 | `SELECT COUNT(*) AS has_n_comment FROM information_schema.COLUMNS WHERE table_schema = DATABASE() AND table_name = 'e09_nation' AND column_name = 'n_comment';` | has_n_comment = 0 |
| 末 | 窗口1 | 清理 | `DROP TABLE IF EXISTS e09_t3_tmp;`<br>`DROP TABLE IF EXISTS e09_nation;`<br>`CREATE TABLE e09_nation LIKE nation;`<br>`INSERT INTO e09_nation SELECT * FROM nation;` |  |
