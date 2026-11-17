# t7_rc_nonrepeatable · T7 读已提交（READ COMMITTED）× 不可重复读

- 目的：指导书 §2.2 (2)：T1 读供应商 1 的余额 → T2 改为 +1000 并提交 → T1 再读。预测（§1.2.3）：发生不可重复读。
- 运行：13:01:58.333 ～ 13:01:59.099（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501049
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t7_rc_nonrepeatable_session1.sql`、`sql/exp09/t7_rc_nonrepeatable_session2.sql`、`sql/exp09/t7_rc_nonrepeatable_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501050 | 3221501051 | root@% | 1 | READ-COMMITTED | 事务 T1（两次读） |
| s2 | 窗口2 | 3221501052 | 3221501053 | root@% | 1 | READ-COMMITTED | 事务 T2（修改并提交） |
| mon | 窗口3（监控） | 3221501054 | 3221501055 | root@% | 1 | READ-COMMITTED | 监控：服务端登记的事务隔离级别与快照 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:01:58.958 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:01:58.956237 | 13:01:58.959476 | [conn_id, ac, iso, srv_now] (3221501050, 1, READ-COMMITTED, 2026-11-17 13:01:58.957319)（1 行） | 0.001 s  |  |  |
| 2 | 13:01:58.962 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:01:58.960559 | 13:01:58.964904 | [conn_id, ac, iso, srv_now] (3221501052, 1, READ-COMMITTED, 2026-11-17 13:01:58.962755)（1 行） | 0.002 s  |  |  |
| 3 | 13:01:58.968 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:01:58.966018 | 13:01:58.968218 | [conn_id, ac, iso, srv_now] (3221501054, 1, READ-COMMITTED, 2026-11-17 13:01:58.967126)（1 行） | 0.001 s  |  |  |
| 4 | 13:01:58.971 | s1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED` | 13:01:58.970447 | 13:01:58.973702 | OK, rowcount=0 | 0.002 s  |  |  |
| 5 | 13:01:58.976 | s2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED` | 13:01:58.974772 | 13:01:58.978015 | OK, rowcount=0 | 0.002 s  |  |  |
| 6 | 13:01:58.981 | s1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:01:58.980226 | 13:01:58.983612 | [iso, conn_id] (READ-COMMITTED, 3221501050)（1 行） | 0.002 s  | = READ-COMMITTED | ✔ |
| 7 | 13:01:58.986 | s2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:01:58.984686 | 13:01:58.987922 | [iso, conn_id] (READ-COMMITTED, 3221501052)（1 行） | 0.002 s  | = READ-COMMITTED | ✔ |
| 8 | 13:01:58.991 | s1 |  | `START TRANSACTION` | 13:01:58.989007 | 13:01:58.992279 | OK, rowcount=0 | 0.001 s  |  |  |
| 9 | 13:01:58.994 | s2 | Step1 创建并发事务 T1、T2 | `START TRANSACTION` | 13:01:58.993361 | 13:01:58.995602 | OK, rowcount=0 | 0.001 s  |  |  |
| 10 | 13:01:58.999 | s1 | Step2 T1 第一次读 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:01:58.997786 | 13:01:58.999958 | s_acctbal = 5755.94 | 0.001 s  | = 5755.94 | ✔ |
| 11 | 13:01:59.003 | s2 | Step3 T2 修改 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1` | 13:01:59.001043 | 13:01:59.004386 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.002 s  | 影响 1 行 | ✔ |
| 12 | 13:01:59.007 | s2 | Step3 T2 提交 | `COMMIT` | 13:01:59.005480 | 13:01:59.017476 | OK, rowcount=0 | 0.010 s  |  |  |
| 13 | 13:01:59.022 | s1 | Step4 T1 第二次读：与第一次不同即不可重复读 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:01:59.020849 | 13:01:59.022985 | s_acctbal = 6755.94 | 0.001 s  | = 6755.94 | ✔ |
| 14 | 13:01:59.026 | mon | T1 的服务端隔离级别与快照版本 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501050, 3221501052) ORDER BY session_id` | 13:01:59.025177 | 13:01:59.030708 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501050, 1045965, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:01:58.991195)（1 行） | 0.005 s  |  |  |
| 15 | 13:01:59.034 | s1 | Step4 T1 提交 | `COMMIT` | 13:01:59.032919 | 13:01:59.035132 | OK, rowcount=0 | 0.001 s  |  |  |
| 16 | 13:01:59.038 | s1 | T1 结束后再读 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:01:59.037301 | 13:01:59.039528 | s_acctbal = 6755.94 | 0.001 s  | = 6755.94 | ✔ |

## 自动小结

- 预期核对：6 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=1

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501050, 1, READ-COMMITTED, 2026-11-17 13:01:58.957319)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501052, 1, READ-COMMITTED, 2026-11-17 13:01:58.962755)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501054, 1, READ-COMMITTED, 2026-11-17 13:01:58.967126)（1 行） |
| 4 | 窗口1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED;` | OK, rowcount=0 |
| 5 | 窗口2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED;` | OK, rowcount=0 |
| 6 | 窗口1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (READ-COMMITTED, 3221501050)（1 行） |
| 7 | 窗口2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (READ-COMMITTED, 3221501052)（1 行） |
| 8 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 9 | 窗口2 | Step1 创建并发事务 T1、T2 | `START TRANSACTION;` | OK, rowcount=0 |
| 10 | 窗口1 | Step2 T1 第一次读 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 5755.94 |
| 11 | 窗口2 | Step3 T2 修改 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 12 | 窗口2 | Step3 T2 提交 | `COMMIT;` | OK, rowcount=0 |
| 13 | 窗口1 | Step4 T1 第二次读：与第一次不同即不可重复读 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 6755.94 |
| 14 | 窗口3（监控） | T1 的服务端隔离级别与快照版本 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501050, 1045965, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:01:58.991195)（1 行） |
| 15 | 窗口1 | Step4 T1 提交 | `COMMIT;` | OK, rowcount=0 |
| 16 | 窗口1 | T1 结束后再读 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 6755.94 |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
