# t7_rr_for_update · T7 加做：可重复读下 快照读 vs 当前读（SELECT … FOR UPDATE / UPDATE）

- 目的：RR 事务 T1 读到 5755.94 后，T2 把供应商 1 改为 +1000 并提交；T1 再普通读、FOR UPDATE 读、基于当前值 UPDATE，观察各读到哪个版本。
- 运行：13:02:07.373 ～ 13:02:08.554（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501112
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t7_rr_for_update_session1.sql`、`sql/exp09/t7_rr_for_update_session2.sql`、`sql/exp09/t7_rr_for_update_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501113 | 3221501114 | root@% | 1 | READ-COMMITTED | RR 事务 T1 |
| s2 | 窗口2 | 3221501115 | 3221501116 | root@% | 1 | READ-COMMITTED | 自动提交的修改者 |
| mon | 窗口3（监控） | 3221501117 | 3221501118 | root@% | 1 | READ-COMMITTED | 监控 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:02:08.324 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:08.323635 | 13:02:08.326938 | [conn_id, ac, iso, srv_now] (3221501113, 1, READ-COMMITTED, 2026-11-17 13:02:08.325870)（1 行） | 0.002 s  |  |  |
| 2 | 13:02:08.331 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:08.330198 | 13:02:08.333600 | [conn_id, ac, iso, srv_now] (3221501115, 1, READ-COMMITTED, 2026-11-17 13:02:08.331289)（1 行） | 0.002 s  |  |  |
| 3 | 13:02:08.336 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:08.335828 | 13:02:08.338004 | [conn_id, ac, iso, srv_now] (3221501117, 1, READ-COMMITTED, 2026-11-17 13:02:08.336917)（1 行） | 0.002 s  |  |  |
| 4 | 13:02:08.341 | s1 |  | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ` | 13:02:08.340177 | 13:02:08.343429 | OK, rowcount=0 | 0.002 s  |  |  |
| 5 | 13:02:08.346 | s1 |  | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:02:08.345604 | 13:02:08.348919 | [iso, conn_id] (REPEATABLE-READ, 3221501113)（1 行） | 0.002 s  | = REPEATABLE-READ | ✔ |
| 6 | 13:02:08.353 | s1 |  | `START TRANSACTION` | 13:02:08.351115 | 13:02:08.356716 | OK, rowcount=0 | 0.002 s  |  |  |
| 7 | 13:02:08.360 | s1 | 快照读（建立快照） | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:08.358917 | 13:02:08.362189 | s_acctbal = 5755.94 | 0.002 s  | = 5755.94 | ✔ |
| 8 | 13:02:08.365 | s2 | 自动提交 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1` | 13:02:08.364368 | 13:02:08.377353 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.011 s  | 影响 1 行 | ✔ |
| 9 | 13:02:08.381 | s1 | 快照读：仍是旧值 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:08.379537 | 13:02:08.383950 | s_acctbal = 5755.94 | 0.002 s  | = 5755.94 | ✔ |
| 10 | 13:02:08.389 | s1 | 当前读：读最新已提交版本并加锁？ | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1 FOR UPDATE` | 13:02:08.387219 | 13:02:08.407239 | **ERROR 6235**: can't serialize access for this transaction | 0.017 s  |  |  |
| 11 | 13:02:08.410 | s1 | FOR UPDATE 之后再普通读 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:08.409445 | 13:02:08.412799 | s_acctbal = 5755.94 | 0.002 s  |  |  |
| 12 | 13:02:08.417 | s1 | 基于当前值更新 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1` | 13:02:08.416118 | 13:02:08.423926 | **ERROR 6235**: can't serialize access for this transaction | 0.005 s  |  |  |
| 13 | 13:02:08.428 | s1 | 更新后本事务读 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:08.427250 | 13:02:08.430599 | s_acctbal = 5755.94 | 0.002 s  |  |  |
| 14 | 13:02:08.435 | mon |  | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501113, 3221501115) ORDER BY session_id` | 13:02:08.432853 | 13:02:08.445218 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501113, 1046059, EXPLICIT_ACTIVE, REPEATABLE READ, 1794891728361203395, 2026-11-17 13:02:08.354369)（1 行） | 0.009 s  |  |  |
| 15 | 13:02:08.452 | s1 |  | `COMMIT` | 13:02:08.449634 | 13:02:08.465414 | OK, rowcount=0 | 0.012 s  |  |  |
| 16 | 13:02:08.469 | s2 | 最终值：6756.94 表示 T2 的 +1000 与 T1 的 +1 都在 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:08.467705 | 13:02:08.472187 | s_acctbal = 6755.94 | 0.002 s  |  |  |

## 自动小结

- 预期核对：4 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=1

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501113, 1, READ-COMMITTED, 2026-11-17 13:02:08.325870)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501115, 1, READ-COMMITTED, 2026-11-17 13:02:08.331289)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501117, 1, READ-COMMITTED, 2026-11-17 13:02:08.336917)（1 行） |
| 4 | 窗口1 |  | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;` | OK, rowcount=0 |
| 5 | 窗口1 |  | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (REPEATABLE-READ, 3221501113)（1 行） |
| 6 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 7 | 窗口1 | 快照读（建立快照） | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 5755.94 |
| 8 | 窗口2 | 自动提交 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 9 | 窗口1 | 快照读：仍是旧值 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 5755.94 |
| 10 | 窗口1 | 当前读：读最新已提交版本并加锁？ | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1 FOR UPDATE;` | **ERROR 6235**: can't serialize access for this transaction |
| 11 | 窗口1 | FOR UPDATE 之后再普通读 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 5755.94 |
| 12 | 窗口1 | 基于当前值更新 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1;` | **ERROR 6235**: can't serialize access for this transaction |
| 13 | 窗口1 | 更新后本事务读 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 5755.94 |
| 14 | 窗口3（监控） |  | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501113, 1046059, EXPLICIT_ACTIVE, REPEATABLE READ, 1794891728361203395, 2026-11-17 13:02:08.354369)（1 行） |
| 15 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 16 | 窗口2 | 最终值：6756.94 表示 T2 的 +1000 与 T1 的 +1 都在 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 6755.94 |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
