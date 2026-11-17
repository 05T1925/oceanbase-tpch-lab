# t2_lock_truncate_same · T2.3 可选：T1 在 p2 持有行锁时，另一会话 TRUNCATE PARTITION p2（同一分区）；DDL 等待期间第三个会话改 p4

- 目的：D10 称 TRUNCATE PARTITION 会加分区级表锁。观察：DDL 是否等 T1 提交；等待期间锁视图里能否看到；第三个会话改另一个分区是否被挡；T1 提交后 100 号的修改是否被 TRUNCATE 清掉。
- 运行：15:17:14.035 ～ 15:17:20.910（宿主机 2026-11-17） ｜ harness 1.2（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221509500
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp07/t2_lock_truncate_same_session1.sql`、`sql/exp07/t2_lock_truncate_same_session2.sql`、`sql/exp07/t2_lock_truncate_same_session3.sql`、`sql/exp07/t2_lock_truncate_same_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221509501 | 3221509502 | root@% | 1 | READ-COMMITTED | 事务 T1：在 p2 中更新 100 号且不提交 |
| s2 | 窗口2 | 3221509503 | 3221509504 | root@% | 1 | READ-COMMITTED | DDL 会话 |
| s3 | 窗口4 | 3221509505 | 3221509506 | root@% | 1 | READ-COMMITTED | 第三个会话：DDL 等待期间改另一个分区 |
| mon | 窗口3（监控） | 3221509507 | 3221509508 | root@% | 1 | READ-COMMITTED | 监控：锁视图 / tablet / 事务 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DROP TABLE IF EXISTS e07_plock` → OK, rowcount=0
- `CREATE TABLE e07_plock (o_orderkey INT NOT NULL, o_custkey INT NOT NULL, o_totalprice DECIMAL(15,2) NOT NULL, o_comment VARCHAR(79) NOT NULL, PRIMARY KEY (o_orderkey)) PARTITION BY RANGE (o_orderkey) (PARTITION p1 VALUES LESS THAN (100), PARTITION p2 VALUES LESS THAN (200), PARTITION p3 VALUES LESS THAN (300), PARTITION p4 VALUES LESS THAN (400))` → OK, rowcount=0
- `INSERT INTO e07_plock SELECT o_orderkey, o_custkey, o_totalprice, o_comment FROM orders WHERE o_orderkey < 400` → OK, rowcount=103

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 15:17:15.352 | s1 | 窗口1 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 15:17:15.352036 | 15:17:15.356514 | [conn_id, ac, iso, srv_now] (3221509501, 1, READ-COMMITTED, 2026-11-17 15:17:15.354217)（1 行） | 0.002 s  |  |  |
| 2 | 15:17:15.363 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 15:17:15.362129 | 15:17:15.367861 | [conn_id, ac, iso, srv_now] (3221509503, 1, READ-COMMITTED, 2026-11-17 15:17:15.364445)（1 行） | 0.003 s  |  |  |
| 3 | 15:17:15.369 | s3 | 窗口3 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 15:17:15.368948 | 15:17:15.374492 | [conn_id, ac, iso, srv_now] (3221509505, 1, READ-COMMITTED, 2026-11-17 15:17:15.371190)（1 行） | 0.002 s  |  |  |
| 4 | 15:17:15.376 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 15:17:15.376680 | 15:17:15.380076 | [conn_id, ac, iso, srv_now] (3221509507, 1, READ-COMMITTED, 2026-11-17 15:17:15.377803)（1 行） | 0.001 s  |  |  |
| 5 | 15:17:15.382 | mon | 各分区的 tablet_id（锁视图 TM 行的 ID1 就是 tablet_id） | `SELECT partition_name, tablet_id FROM oceanbase.DBA_OB_TABLE_LOCATIONS WHERE database_name = DATABASE() AND table_name = 'e07_plock' AND index_name IS NULL ORDER BY partition_name` | 15:17:15.382262 | 15:17:15.408768 | [partition_name, tablet_id] (p1, 200274) (p2, 200275) (p3, 200276) (p4, 200277)（4 行） | 0.018 s  |  |  |
| 6 | 15:17:15.412 | s1 | 持锁方先调大自己的语句超时 | `SET ob_query_timeout = 120000000` | 15:17:15.412041 | 15:17:15.416680 | OK, rowcount=0 | 0.003 s  |  |  |
| 7 | 15:17:15.419 | s2 | DDL 最多等 30 s | `SET ob_query_timeout = 30000000` | 15:17:15.418882 | 15:17:15.426686 | OK, rowcount=0 | 0.005 s  |  |  |
| 8 | 15:17:15.430 | s1 |  | `START TRANSACTION` | 15:17:15.429966 | 15:17:15.435438 | OK, rowcount=0 | 0.003 s  |  |  |
| 9 | 15:17:15.439 | s1 | T1 持有 p2 中 100 号的行锁 | `UPDATE e07_plock SET o_comment = 'T1 uncommitted' WHERE o_orderkey = 100` | 15:17:15.437765 | 15:17:15.469899 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.027 s  | 影响 1 行 | ✔ |
| 10 | 15:17:15.473 | mon | DDL 之前：T1 持有的锁 | `SELECT trans_id, type, id1, id2, lmode, request, ROUND(ctime/1000000, 1) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2` | 15:17:15.472106 | 15:17:15.489864 | [trans_id, type, id1, id2, lmode, request, ctime_s, block] (1086641, TM, 200275, NULL, RX, NONE, 0.0, 0) (1086641, TR, 200275, 1086641-{"INT":100}, X, NONE, 0.0, 0) (1086641, TX, 1086641, NULL, X, NONE, 0.0, 0)（3 行） | 0.015 s  |  |  |
| 11 | 15:17:15.491 | s2 | TRUNCATE 同一分区 p2：等待还是直接执行？ | `ALTER TABLE e07_plock TRUNCATE PARTITION p2` | （见返回行） |  | ⏳ 已发出，等待中 |  |  |  |
| 11… | 15:17:20.503 | s2 |  | （主线程探测） | 15:17:20.507857 |  | 仍阻塞：已等 5 s |  |  |  |
| 12 | 15:17:20.508 | s3 | DDL 等待期间，第三个会话（自动提交）改 p4 中的一行 | `UPDATE e07_plock SET o_comment = 'S3 update' WHERE o_orderkey = 320` | 15:17:20.508940 | 15:17:20.518543 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.008 s （在 4 s 探测窗口内返回） |  |  |
| 13 | 15:17:20.525 | mon | DDL 发出后：锁视图里有没有 DDL 的请求 | `SELECT trans_id, type, id1, id2, lmode, request, ROUND(ctime/1000000, 1) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2` | 15:17:20.526018 | 15:17:20.535724 | [trans_id, type, id1, id2, lmode, request, ctime_s, block] (1086641, TM, 200275, NULL, RX, NONE, 5.1, 0) (1086641, TR, 200275, 1086641-{"INT":100}, X, NONE, 5.1, 0) (1086641, TX, 1086641, NULL, X, NONE, 5.1, 0)（3 行） | 0.009 s  |  |  |
| 14 | 15:17:20.537 | mon |  | `SELECT session_id, tx_id, state, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221509501, 3221509503) ORDER BY session_id` | 15:17:20.537865 | 15:17:20.543332 | [session_id, tx_id, state, active_time] (3221509501, 1086641, EXPLICIT_ACTIVE, 2026-11-17 15:17:15.433258)（1 行） | 0.004 s  |  |  |
| 15 | 15:17:20.544 | s1 | T1 提交 | `COMMIT` | 15:17:20.544382 | 15:17:20.561942 | OK, rowcount=0 | 0.016 s  |  |  |
| 16 | 15:17:20.561 | s2 |  | 等待本会话挂起的语句返回 | 15:17:20.564140 |  |  |  |  |  |
| 11↩ | 15:17:20.705 | s2 | TRUNCATE 同一分区 p2：等待还是直接执行？ | 步骤 11 返回 | 15:17:15.493389 | 15:17:20.717021 | OK, rowcount=0 | 阻塞 5.212 s（服务端 5.223632 s） |  |  |
| 17 | 15:17:20.716 | s3 |  | 等待本会话挂起的语句返回 | 15:17:20.718093 |  |  |  |  |  |
| 18 | 15:17:20.719 | mon | DDL 之后的分区 | `SELECT GROUP_CONCAT(partition_name ORDER BY partition_ordinal_position) AS parts FROM information_schema.PARTITIONS WHERE table_schema = DATABASE() AND table_name = 'e07_plock'` | 15:17:20.720252 | 15:17:20.723510 | parts = p1,p2,p3,p4 | 0.002 s  |  |  |
| 19 | 15:17:20.730 | mon | DDL 之后各分区行数、100 号的注释 | `SELECT SUM(o_orderkey < 100) AS k_0_99, SUM(o_orderkey BETWEEN 100 AND 199) AS k_100_199, SUM(o_orderkey BETWEEN 200 AND 299) AS k_200_299, SUM(o_orderkey BETWEEN 300 AND 399) AS k_300_399, COUNT(*) AS total, MAX(CASE WHEN o_orderkey = 100 THEN o_comment END) AS k100_comment, MAX(CASE WHEN o_orderkey = 320 THEN o_comment END) AS k320_comment FROM e07_plock` | 15:17:20.730001 | 15:17:20.793759 | [k_0_99, k_100_199, k_200_299, k_300_399, total, k100_comment, k320_comment] (27, 0, 24, 24, 75, NULL, S3 update)（1 行） | 0.062 s  |  |  |

## 自动小结

- 预期核对：1 ✔ / 0 ✘
- 步骤 11（s2）阻塞 5.212 s，服务端 5.223632 s，结果：OK, rowcount=0
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；s3 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DROP TABLE IF EXISTS e07_plock` → OK, rowcount=0

## 人工复现步骤（供截图）

开 4 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口4：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DROP TABLE IF EXISTS e07_plock;`<br>`CREATE TABLE e07_plock (o_orderkey INT NOT NULL, o_custkey INT NOT NULL, o_totalprice DECIMAL(15,2) NOT NULL, o_comment VARCHAR(79) NOT NULL, PRIMARY KEY (o_orderkey)) PARTITION BY RANGE (o_orderkey) (PARTITION p1 VALUES LESS THAN (100), PARTITION p2 VALUES LESS THAN (200), PARTITION p3 VALUES LESS THAN (300), PARTITION p4 VALUES LESS THAN (400));`<br>`INSERT INTO e07_plock SELECT o_orderkey, o_custkey, o_totalprice, o_comment FROM orders WHERE o_orderkey < 400;` |  |
| 1 | 窗口1 | 窗口1 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221509501, 1, READ-COMMITTED, 2026-11-17 15:17:15.354217)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221509503, 1, READ-COMMITTED, 2026-11-17 15:17:15.364445)（1 行） |
| 3 | 窗口4 | 窗口3 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221509505, 1, READ-COMMITTED, 2026-11-17 15:17:15.371190)（1 行） |
| 4 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221509507, 1, READ-COMMITTED, 2026-11-17 15:17:15.377803)（1 行） |
| 5 | 窗口3（监控） | 各分区的 tablet_id（锁视图 TM 行的 ID1 就是 tablet_id） | `SELECT partition_name, tablet_id FROM oceanbase.DBA_OB_TABLE_LOCATIONS WHERE database_name = DATABASE() AND table_name = 'e07_plock' AND index_name IS NULL ORDER BY partition_name;` | [partition_name, tablet_id] (p1, 200274) (p2, 200275) (p3, 200276) …共 4 行 |
| 6 | 窗口1 | 持锁方先调大自己的语句超时 | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 7 | 窗口2 | DDL 最多等 30 s | `SET ob_query_timeout = 30000000;` | OK, rowcount=0 |
| 8 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 9 | 窗口1 | T1 持有 p2 中 100 号的行锁 | `UPDATE e07_plock SET o_comment = 'T1 uncommitted' WHERE o_orderkey = 100;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 10 | 窗口3（监控） | DDL 之前：T1 持有的锁 | `SELECT trans_id, type, id1, id2, lmode, request, ROUND(ctime/1000000, 1) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;` | [trans_id, type, id1, id2, lmode, request, ctime_s, block] (1086641, TM, 200275, NULL, RX, NONE, 0.0, 0) (1086641, TR, 200275, 1086641-{"INT":100}, X, NONE, 0.0, 0) (1086641, TX, 1086641, NULL, X, NONE, 0.0, 0)（3 行） |
| 11 | 窗口2 | TRUNCATE 同一分区 p2：等待还是直接执行？ | `ALTER TABLE e07_plock TRUNCATE PARTITION p2;` | **光标停住（阻塞）**；5.2 s 后返回：OK, rowcount=0 |
| 12 | 窗口4 | DDL 等待期间，第三个会话（自动提交）改 p4 中的一行 | `UPDATE e07_plock SET o_comment = 'S3 update' WHERE o_orderkey = 320;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 13 | 窗口3（监控） | DDL 发出后：锁视图里有没有 DDL 的请求 | `SELECT trans_id, type, id1, id2, lmode, request, ROUND(ctime/1000000, 1) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;` | [trans_id, type, id1, id2, lmode, request, ctime_s, block] (1086641, TM, 200275, NULL, RX, NONE, 5.1, 0) (1086641, TR, 200275, 1086641-{"INT":100}, X, NONE, 5.1, 0) (1086641, TX, 1086641, NULL, X, NONE, 5.1, 0)（3 行） |
| 14 | 窗口3（监控） |  | `SELECT session_id, tx_id, state, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, active_time] (3221509501, 1086641, EXPLICIT_ACTIVE, 2026-11-17 15:17:15.433258)（1 行） |
| 15 | 窗口1 | T1 提交 | `COMMIT;` | OK, rowcount=0 |
| 16 | 窗口2 |  | 等该窗口被阻塞的语句返回 | |
| 17 | 窗口4 |  | 等该窗口被阻塞的语句返回 | |
| 18 | 窗口3（监控） | DDL 之后的分区 | `SELECT GROUP_CONCAT(partition_name ORDER BY partition_ordinal_position) AS parts FROM information_schema.PARTITIONS WHERE table_schema = DATABASE() AND table_name = 'e07_plock';` | parts = p1,p2,p3,p4 |
| 19 | 窗口3（监控） | DDL 之后各分区行数、100 号的注释 | `SELECT SUM(o_orderkey < 100) AS k_0_99, SUM(o_orderkey BETWEEN 100 AND 199) AS k_100_199, SUM(o_orderkey BETWEEN 200 AND 299) AS k_200_299, SUM(o_orderkey BETWEEN 300 AND 399) AS k_300_399, COUNT(*) AS total, MAX(CASE WHEN o_orderkey = 100 THEN o_comment END) AS k100_comment, MAX(CASE WHEN o_orderkey = 320 THEN o_comment END) AS k320_comment FROM e07_plock;` | [k_0_99, k_100_199, k_200_299, k_300_399, total, k100_comment, k320_comment] (27, 0, 24, 24, 75, NULL, S3 update)（1 行） |
| 末 | 窗口1 | 清理 | `DROP TABLE IF EXISTS e07_plock;` |  |
