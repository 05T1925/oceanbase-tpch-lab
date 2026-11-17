# t2_lock_drop_other · T2.3 可选：T1 在 p2 持有行锁时，另一会话 DROP PARTITION p3（另一个分区）

- 目的：与 TRUNCATE 对照：DROP PARTITION 删除分区及其数据。
- 运行：15:17:22.325 ～ 15:17:23.685（宿主机 2026-11-17） ｜ harness 1.2（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221509520
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp07/t2_lock_drop_other_session1.sql`、`sql/exp07/t2_lock_drop_other_session2.sql`、`sql/exp07/t2_lock_drop_other_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221509521 | 3221509522 | root@% | 1 | READ-COMMITTED | 事务 T1：在 p2 中更新 100 号且不提交 |
| s2 | 窗口2 | 3221509523 | 3221509524 | root@% | 1 | READ-COMMITTED | DDL 会话 |
| mon | 窗口3（监控） | 3221509525 | 3221509526 | root@% | 1 | READ-COMMITTED | 监控：锁视图 / tablet / 事务 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DROP TABLE IF EXISTS e07_plock` → OK, rowcount=0
- `CREATE TABLE e07_plock (o_orderkey INT NOT NULL, o_custkey INT NOT NULL, o_totalprice DECIMAL(15,2) NOT NULL, o_comment VARCHAR(79) NOT NULL, PRIMARY KEY (o_orderkey)) PARTITION BY RANGE (o_orderkey) (PARTITION p1 VALUES LESS THAN (100), PARTITION p2 VALUES LESS THAN (200), PARTITION p3 VALUES LESS THAN (300), PARTITION p4 VALUES LESS THAN (400))` → OK, rowcount=0
- `INSERT INTO e07_plock SELECT o_orderkey, o_custkey, o_totalprice, o_comment FROM orders WHERE o_orderkey < 400` → OK, rowcount=103

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 15:17:23.338 | s1 | 窗口1 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 15:17:23.336869 | 15:17:23.338997 | [conn_id, ac, iso, srv_now] (3221509521, 1, READ-COMMITTED, 2026-11-17 15:17:23.337959)（1 行） | 0.001 s  |  |  |
| 2 | 15:17:23.342 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 15:17:23.340070 | 15:17:23.342234 | [conn_id, ac, iso, srv_now] (3221509523, 1, READ-COMMITTED, 2026-11-17 15:17:23.341152)（1 行） | 0.001 s  |  |  |
| 3 | 15:17:23.345 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 15:17:23.344397 | 15:17:23.345483 | [conn_id, ac, iso, srv_now] (3221509525, 1, READ-COMMITTED, 2026-11-17 15:17:23.345483)（1 行） | 0.001 s  |  |  |
| 4 | 15:17:23.349 | mon | 各分区的 tablet_id（锁视图 TM 行的 ID1 就是 tablet_id） | `SELECT partition_name, tablet_id FROM oceanbase.DBA_OB_TABLE_LOCATIONS WHERE database_name = DATABASE() AND table_name = 'e07_plock' AND index_name IS NULL ORDER BY partition_name` | 15:17:23.347726 | 15:17:23.356608 | [partition_name, tablet_id] (p1, 200284) (p2, 200285) (p3, 200286) (p4, 200287)（4 行） | 0.008 s  |  |  |
| 5 | 15:17:23.360 | s1 | 持锁方先调大自己的语句超时 | `SET ob_query_timeout = 120000000` | 15:17:23.358827 | 15:17:23.360968 | OK, rowcount=0 | 0.001 s  |  |  |
| 6 | 15:17:23.364 | s2 | DDL 最多等 30 s | `SET ob_query_timeout = 30000000` | 15:17:23.362051 | 15:17:23.365311 | OK, rowcount=0 | 0.001 s  |  |  |
| 7 | 15:17:23.368 | s1 |  | `START TRANSACTION` | 15:17:23.366381 | 15:17:23.368601 | OK, rowcount=0 | 0.001 s  |  |  |
| 8 | 15:17:23.371 | s1 | T1 持有 p2 中 100 号的行锁 | `UPDATE e07_plock SET o_comment = 'T1 uncommitted' WHERE o_orderkey = 100` | 15:17:23.369689 | 15:17:23.375243 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.004 s  | 影响 1 行 | ✔ |
| 9 | 15:17:23.378 | mon | DDL 之前：T1 持有的锁 | `SELECT trans_id, type, id1, id2, lmode, request, ROUND(ctime/1000000, 1) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2` | 15:17:23.376321 | 15:17:23.389373 | [trans_id, type, id1, id2, lmode, request, ctime_s, block] (1086737, TM, 200285, NULL, RX, NONE, 0.0, 0) (1086737, TR, 200285, 1086737-{"INT":100}, X, NONE, 0.0, 0) (1086737, TX, 1086737, NULL, X, NONE, 0.0, 0)（3 行） | 0.012 s  |  |  |
| 10 | 15:17:23.393 | s2 | DROP 另一个分区 p3：等待还是直接执行？ | `ALTER TABLE e07_plock DROP PARTITION p3` | 15:17:23.391537 | 15:17:23.486289 | OK, rowcount=0 | 0.094 s （在 5 s 探测窗口内返回） |  |  |
| 11 | 15:17:23.489 | mon | DDL 发出后：锁视图里有没有 DDL 的请求 | `SELECT trans_id, type, id1, id2, lmode, request, ROUND(ctime/1000000, 1) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2` | 15:17:23.487396 | 15:17:23.509128 | [trans_id, type, id1, id2, lmode, request, ctime_s, block] (1086737, TM, 200285, NULL, RX, NONE, 0.1, 0) (1086737, TR, 200285, 1086737-{"INT":100}, X, NONE, 0.1, 0) (1086737, TX, 1086737, NULL, X, NONE, 0.1, 0)（3 行） | 0.019 s  |  |  |
| 12 | 15:17:23.512 | mon |  | `SELECT session_id, tx_id, state, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221509521, 3221509523) ORDER BY session_id` | 15:17:23.510197 | 15:17:23.517879 | [session_id, tx_id, state, active_time] (3221509521, 1086737, EXPLICIT_ACTIVE, 2026-11-17 15:17:23.367526)（1 行） | 0.006 s  |  |  |
| 13 | 15:17:23.520 | s1 | T1 提交 | `COMMIT` | 15:17:23.518986 | 15:17:23.539553 | OK, rowcount=0 | 0.019 s  |  |  |
| 14 | 15:17:23.541 | s2 |  | 等待本会话挂起的语句返回 | 15:17:23.540666 |  |  |  |  |  |
| 15 | 15:17:23.543 | mon | DDL 之后的分区 | `SELECT GROUP_CONCAT(partition_name ORDER BY partition_ordinal_position) AS parts FROM information_schema.PARTITIONS WHERE table_schema = DATABASE() AND table_name = 'e07_plock'` | 15:17:23.541747 | 15:17:23.544978 | parts = p1,p2,p4 | 0.002 s  |  |  |
| 16 | 15:17:23.547 | mon | DDL 之后各分区行数、100 号的注释 | `SELECT SUM(o_orderkey < 100) AS k_0_99, SUM(o_orderkey BETWEEN 100 AND 199) AS k_100_199, SUM(o_orderkey BETWEEN 200 AND 299) AS k_200_299, SUM(o_orderkey BETWEEN 300 AND 399) AS k_300_399, COUNT(*) AS total, MAX(CASE WHEN o_orderkey = 100 THEN o_comment END) AS k100_comment, MAX(CASE WHEN o_orderkey = 320 THEN o_comment END) AS k320_comment FROM e07_plock` | 15:17:23.546053 | 15:17:23.585085 | [k_0_99, k_100_199, k_200_299, k_300_399, total, k100_comment, k320_comment] (27, 28, 0, 24, 79, T1 uncommitted, furiously special f)（1 行） | 0.038 s  |  |  |

## 自动小结

- 预期核对：1 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DROP TABLE IF EXISTS e07_plock` → OK, rowcount=0

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DROP TABLE IF EXISTS e07_plock;`<br>`CREATE TABLE e07_plock (o_orderkey INT NOT NULL, o_custkey INT NOT NULL, o_totalprice DECIMAL(15,2) NOT NULL, o_comment VARCHAR(79) NOT NULL, PRIMARY KEY (o_orderkey)) PARTITION BY RANGE (o_orderkey) (PARTITION p1 VALUES LESS THAN (100), PARTITION p2 VALUES LESS THAN (200), PARTITION p3 VALUES LESS THAN (300), PARTITION p4 VALUES LESS THAN (400));`<br>`INSERT INTO e07_plock SELECT o_orderkey, o_custkey, o_totalprice, o_comment FROM orders WHERE o_orderkey < 400;` |  |
| 1 | 窗口1 | 窗口1 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221509521, 1, READ-COMMITTED, 2026-11-17 15:17:23.337959)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221509523, 1, READ-COMMITTED, 2026-11-17 15:17:23.341152)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221509525, 1, READ-COMMITTED, 2026-11-17 15:17:23.345483)（1 行） |
| 4 | 窗口3（监控） | 各分区的 tablet_id（锁视图 TM 行的 ID1 就是 tablet_id） | `SELECT partition_name, tablet_id FROM oceanbase.DBA_OB_TABLE_LOCATIONS WHERE database_name = DATABASE() AND table_name = 'e07_plock' AND index_name IS NULL ORDER BY partition_name;` | [partition_name, tablet_id] (p1, 200284) (p2, 200285) (p3, 200286) …共 4 行 |
| 5 | 窗口1 | 持锁方先调大自己的语句超时 | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 6 | 窗口2 | DDL 最多等 30 s | `SET ob_query_timeout = 30000000;` | OK, rowcount=0 |
| 7 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 8 | 窗口1 | T1 持有 p2 中 100 号的行锁 | `UPDATE e07_plock SET o_comment = 'T1 uncommitted' WHERE o_orderkey = 100;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 9 | 窗口3（监控） | DDL 之前：T1 持有的锁 | `SELECT trans_id, type, id1, id2, lmode, request, ROUND(ctime/1000000, 1) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;` | [trans_id, type, id1, id2, lmode, request, ctime_s, block] (1086737, TM, 200285, NULL, RX, NONE, 0.0, 0) (1086737, TR, 200285, 1086737-{"INT":100}, X, NONE, 0.0, 0) (1086737, TX, 1086737, NULL, X, NONE, 0.0, 0)（3 行） |
| 10 | 窗口2 | DROP 另一个分区 p3：等待还是直接执行？ | `ALTER TABLE e07_plock DROP PARTITION p3;` | OK, rowcount=0 |
| 11 | 窗口3（监控） | DDL 发出后：锁视图里有没有 DDL 的请求 | `SELECT trans_id, type, id1, id2, lmode, request, ROUND(ctime/1000000, 1) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;` | [trans_id, type, id1, id2, lmode, request, ctime_s, block] (1086737, TM, 200285, NULL, RX, NONE, 0.1, 0) (1086737, TR, 200285, 1086737-{"INT":100}, X, NONE, 0.1, 0) (1086737, TX, 1086737, NULL, X, NONE, 0.1, 0)（3 行） |
| 12 | 窗口3（监控） |  | `SELECT session_id, tx_id, state, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, active_time] (3221509521, 1086737, EXPLICIT_ACTIVE, 2026-11-17 15:17:23.367526)（1 行） |
| 13 | 窗口1 | T1 提交 | `COMMIT;` | OK, rowcount=0 |
| 14 | 窗口2 |  | 等该窗口被阻塞的语句返回 | |
| 15 | 窗口3（监控） | DDL 之后的分区 | `SELECT GROUP_CONCAT(partition_name ORDER BY partition_ordinal_position) AS parts FROM information_schema.PARTITIONS WHERE table_schema = DATABASE() AND table_name = 'e07_plock';` | parts = p1,p2,p4 |
| 16 | 窗口3（监控） | DDL 之后各分区行数、100 号的注释 | `SELECT SUM(o_orderkey < 100) AS k_0_99, SUM(o_orderkey BETWEEN 100 AND 199) AS k_100_199, SUM(o_orderkey BETWEEN 200 AND 299) AS k_200_299, SUM(o_orderkey BETWEEN 300 AND 399) AS k_300_399, COUNT(*) AS total, MAX(CASE WHEN o_orderkey = 100 THEN o_comment END) AS k100_comment, MAX(CASE WHEN o_orderkey = 320 THEN o_comment END) AS k320_comment FROM e07_plock;` | [k_0_99, k_100_199, k_200_299, k_300_399, total, k100_comment, k320_comment] (27, 28, 0, 24, 79, T1 uncommitted, furiously special f)（1 行） |
| 末 | 窗口1 | 清理 | `DROP TABLE IF EXISTS e07_plock;` |  |
