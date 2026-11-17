# t7_rr_snapshot_point · T7 加做：可重复读的快照在何时建立（START TRANSACTION 还是第一条读）

- 目的：RR：①START TRANSACTION 后先不读，T2 提交 +1000，T1 第一次读看到哪个值；②START TRANSACTION WITH CONSISTENT SNAPSHOT 后同样操作；mon 在各时刻查 T1 的 snapshot_version。
- 运行：13:02:08.591 ～ 13:02:09.777（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501119
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t7_rr_snapshot_point_session1.sql`、`sql/exp09/t7_rr_snapshot_point_session2.sql`、`sql/exp09/t7_rr_snapshot_point_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501120 | 3221501121 | root@% | 1 | READ-COMMITTED | RR 事务 T1 |
| s2 | 窗口2 | 3221501122 | 3221501123 | root@% | 1 | READ-COMMITTED | 自动提交的修改者 |
| mon | 窗口3（监控） | 3221501124 | 3221501125 | root@% | 1 | READ-COMMITTED | 监控：T1 的快照版本 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:02:09.563 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:09.562519 | 13:02:09.565847 | [conn_id, ac, iso, srv_now] (3221501120, 1, READ-COMMITTED, 2026-11-17 13:02:09.563603)（1 行） | 0.001 s  |  |  |
| 2 | 13:02:09.567 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:09.566977 | 13:02:09.570327 | [conn_id, ac, iso, srv_now] (3221501122, 1, READ-COMMITTED, 2026-11-17 13:02:09.568130)（1 行） | 0.002 s  |  |  |
| 3 | 13:02:09.572 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:09.572486 | 13:02:09.574679 | [conn_id, ac, iso, srv_now] (3221501124, 1, READ-COMMITTED, 2026-11-17 13:02:09.573587)（1 行） | 0.001 s  |  |  |
| 4 | 13:02:09.577 | s1 |  | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ` | 13:02:09.575760 | 13:02:09.579038 | OK, rowcount=0 | 0.002 s  |  |  |
| 5 | 13:02:09.582 | s1 |  | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:02:09.581233 | 13:02:09.584584 | [iso, conn_id] (REPEATABLE-READ, 3221501120)（1 行） | 0.002 s  | = REPEATABLE-READ | ✔ |
| 6 | 13:02:09.586 | s1 | ① 普通 START TRANSACTION | `START TRANSACTION` | 13:02:09.585719 | 13:02:09.588942 | OK, rowcount=0 | 0.001 s  |  |  |
| 7 | 13:02:09.591 | mon | START TRANSACTION 后、第一条语句前 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501120, 3221501122) ORDER BY session_id` | 13:02:09.590045 | 13:02:09.597679 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501120, 1046068, EXPLICIT_ACTIVE, REPEATABLE READ, NULL, 2026-11-17 13:02:09.587859)（1 行） | 0.005 s  |  |  |
| 8 | 13:02:09.599 | s2 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1` | 13:02:09.598804 | 13:02:09.616407 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.015 s  | 影响 1 行 | ✔ |
| 9 | 13:02:09.619 | s1 | 第一次读：6755.94 → 快照在第一条读时建立；5755.94 → 在 START 时建立 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:09.618581 | 13:02:09.621894 | s_acctbal = 6755.94 | 0.002 s  |  |  |
| 10 | 13:02:09.625 | mon | 第一次读之后 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501120, 3221501122) ORDER BY session_id` | 13:02:09.624074 | 13:02:09.630710 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501120, 1046068, EXPLICIT_ACTIVE, REPEATABLE READ, 1794891729620733053, 2026-11-17 13:02:09.587859)（1 行） | 0.005 s  |  |  |
| 11 | 13:02:09.633 | s2 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1` | 13:02:09.633000 | 13:02:09.646211 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.011 s  | 影响 1 行 | ✔ |
| 12 | 13:02:09.650 | s1 | 第二次读（应与第一次相同） | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:09.648439 | 13:02:09.652815 | s_acctbal = 6755.94 | 0.002 s  |  |  |
| 13 | 13:02:09.658 | s1 |  | `COMMIT` | 13:02:09.653907 | 13:02:09.660568 | OK, rowcount=0 | 0.002 s  |  |  |
| 14 | 13:02:09.663 | s1 | ② 立即建立快照 | `START TRANSACTION WITH CONSISTENT SNAPSHOT` | 13:02:09.662787 | 13:02:09.667173 | OK, rowcount=0 | 0.002 s  |  |  |
| 15 | 13:02:09.669 | mon |  | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501120, 3221501122) ORDER BY session_id` | 13:02:09.668253 | 13:02:09.679321 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501120, 1046071, EXPLICIT_ACTIVE, REPEATABLE READ, NULL, 2026-11-17 13:02:09.664954)（1 行） | 0.009 s  |  |  |
| 16 | 13:02:09.683 | s2 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1` | 13:02:09.681526 | 13:02:09.700264 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.017 s  | 影响 1 行 | ✔ |
| 17 | 13:02:09.703 | s1 | 第一次读：若为 7755.94 → WITH CONSISTENT SNAPSHOT 生效 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:09.702460 | 13:02:09.705731 | s_acctbal = 8755.94 | 0.002 s  |  |  |
| 18 | 13:02:09.709 | s1 |  | `COMMIT` | 13:02:09.708007 | 13:02:09.711316 | OK, rowcount=0 | 0.001 s  |  |  |
| 19 | 13:02:09.714 | s1 | 事务外 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:09.713604 | 13:02:09.718020 | s_acctbal = 8755.94 | 0.002 s  |  |  |

## 自动小结

- 预期核对：4 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=1

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501120, 1, READ-COMMITTED, 2026-11-17 13:02:09.563603)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501122, 1, READ-COMMITTED, 2026-11-17 13:02:09.568130)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501124, 1, READ-COMMITTED, 2026-11-17 13:02:09.573587)（1 行） |
| 4 | 窗口1 |  | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;` | OK, rowcount=0 |
| 5 | 窗口1 |  | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (REPEATABLE-READ, 3221501120)（1 行） |
| 6 | 窗口1 | ① 普通 START TRANSACTION | `START TRANSACTION;` | OK, rowcount=0 |
| 7 | 窗口3（监控） | START TRANSACTION 后、第一条语句前 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501120, 1046068, EXPLICIT_ACTIVE, REPEATABLE READ, NULL, 2026-11-17 13:02:09.587859)（1 行） |
| 8 | 窗口2 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 9 | 窗口1 | 第一次读：6755.94 → 快照在第一条读时建立；5755.94 → 在 START 时建立 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 6755.94 |
| 10 | 窗口3（监控） | 第一次读之后 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501120, 1046068, EXPLICIT_ACTIVE, REPEATABLE READ, 1794891729620733053, 2026-11-17 13:02:09.587859)（1 行） |
| 11 | 窗口2 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 12 | 窗口1 | 第二次读（应与第一次相同） | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 6755.94 |
| 13 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 14 | 窗口1 | ② 立即建立快照 | `START TRANSACTION WITH CONSISTENT SNAPSHOT;` | OK, rowcount=0 |
| 15 | 窗口3（监控） |  | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501120, 1046071, EXPLICIT_ACTIVE, REPEATABLE READ, NULL, 2026-11-17 13:02:09.664954)（1 行） |
| 16 | 窗口2 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 17 | 窗口1 | 第一次读：若为 7755.94 → WITH CONSISTENT SNAPSHOT 生效 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 8755.94 |
| 18 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 19 | 窗口1 | 事务外 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 8755.94 |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
