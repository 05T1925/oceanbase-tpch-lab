# t7_rr_nonrepeatable · T7 可重复读（REPEATABLE READ）× 不可重复读

- 目的：指导书 §2.2 (2)：T1 读供应商 1 的余额 → T2 改为 +1000 并提交 → T1 再读。预测（§1.2.3）：不发生不可重复读。
- 运行：13:02:00.941 ～ 13:02:01.879（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501070
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t7_rr_nonrepeatable_session1.sql`、`sql/exp09/t7_rr_nonrepeatable_session2.sql`、`sql/exp09/t7_rr_nonrepeatable_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501071 | 3221501072 | root@% | 1 | READ-COMMITTED | 事务 T1（两次读） |
| s2 | 窗口2 | 3221501073 | 3221501074 | root@% | 1 | READ-COMMITTED | 事务 T2（修改并提交） |
| mon | 窗口3（监控） | 3221501075 | 3221501076 | root@% | 1 | READ-COMMITTED | 监控：服务端登记的事务隔离级别与快照 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:02:01.675 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:01.673981 | 13:02:01.676185 | [conn_id, ac, iso, srv_now] (3221501071, 1, READ-COMMITTED, 2026-11-17 13:02:01.675088)（1 行） | 0.001 s  |  |  |
| 2 | 13:02:01.678 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:01.677323 | 13:02:01.680646 | [conn_id, ac, iso, srv_now] (3221501073, 1, READ-COMMITTED, 2026-11-17 13:02:01.678500)（1 行） | 0.001 s  |  |  |
| 3 | 13:02:01.683 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:01.681736 | 13:02:01.684990 | [conn_id, ac, iso, srv_now] (3221501075, 1, READ-COMMITTED, 2026-11-17 13:02:01.682822)（1 行） | 0.001 s  |  |  |
| 4 | 13:02:01.688 | s1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ` | 13:02:01.687145 | 13:02:01.689306 | OK, rowcount=0 | 0.001 s  |  |  |
| 5 | 13:02:01.691 | s2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ` | 13:02:01.690381 | 13:02:01.693667 | OK, rowcount=0 | 0.002 s  |  |  |
| 6 | 13:02:01.697 | s1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:02:01.695823 | 13:02:01.698184 | [iso, conn_id] (REPEATABLE-READ, 3221501071)（1 行） | 0.001 s  | = REPEATABLE-READ | ✔ |
| 7 | 13:02:01.701 | s2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:02:01.700407 | 13:02:01.702594 | [iso, conn_id] (REPEATABLE-READ, 3221501073)（1 行） | 0.001 s  | = REPEATABLE-READ | ✔ |
| 8 | 13:02:01.705 | s1 |  | `START TRANSACTION` | 13:02:01.703693 | 13:02:01.705879 | OK, rowcount=0 | 0.001 s  |  |  |
| 9 | 13:02:01.708 | s2 | Step1 创建并发事务 T1、T2 | `START TRANSACTION` | 13:02:01.706956 | 13:02:01.709135 | OK, rowcount=0 | 0.001 s  |  |  |
| 10 | 13:02:01.712 | s1 | Step2 T1 第一次读 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:01.710238 | 13:02:01.713550 | s_acctbal = 5755.94 | 0.001 s  | = 5755.94 | ✔ |
| 11 | 13:02:01.716 | s2 | Step3 T2 修改 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1` | 13:02:01.715687 | 13:02:01.717856 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.002 s  | 影响 1 行 | ✔ |
| 12 | 13:02:01.721 | s2 | Step3 T2 提交 | `COMMIT` | 13:02:01.718989 | 13:02:01.747440 | OK, rowcount=0 | 0.027 s  |  |  |
| 13 | 13:02:01.751 | s1 | Step4 T1 第二次读：与第一次不同即不可重复读 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:01.750689 | 13:02:01.752880 | s_acctbal = 5755.94 | 0.002 s  | = 5755.94 | ✔ |
| 14 | 13:02:01.756 | mon | T1 的服务端隔离级别与快照版本 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501071, 3221501073) ORDER BY session_id` | 13:02:01.755053 | 13:02:01.760487 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501071, 1045997, EXPLICIT_ACTIVE, REPEATABLE READ, 1794891721712212483, 2026-11-17 13:02:01.704812)（1 行） | 0.004 s  |  |  |
| 15 | 13:02:01.762 | s1 | Step4 T1 提交 | `COMMIT` | 13:02:01.761567 | 13:02:01.763764 | OK, rowcount=0 | 0.001 s  |  |  |
| 16 | 13:02:01.766 | s1 | T1 结束后再读 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:01.764867 | 13:02:01.767048 | s_acctbal = 6755.94 | 0.001 s  | = 6755.94 | ✔ |

## 自动小结

- 预期核对：6 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=1

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501071, 1, READ-COMMITTED, 2026-11-17 13:02:01.675088)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501073, 1, READ-COMMITTED, 2026-11-17 13:02:01.678500)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501075, 1, READ-COMMITTED, 2026-11-17 13:02:01.682822)（1 行） |
| 4 | 窗口1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;` | OK, rowcount=0 |
| 5 | 窗口2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;` | OK, rowcount=0 |
| 6 | 窗口1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (REPEATABLE-READ, 3221501071)（1 行） |
| 7 | 窗口2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (REPEATABLE-READ, 3221501073)（1 行） |
| 8 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 9 | 窗口2 | Step1 创建并发事务 T1、T2 | `START TRANSACTION;` | OK, rowcount=0 |
| 10 | 窗口1 | Step2 T1 第一次读 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 5755.94 |
| 11 | 窗口2 | Step3 T2 修改 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 12 | 窗口2 | Step3 T2 提交 | `COMMIT;` | OK, rowcount=0 |
| 13 | 窗口1 | Step4 T1 第二次读：与第一次不同即不可重复读 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 5755.94 |
| 14 | 窗口3（监控） | T1 的服务端隔离级别与快照版本 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501071, 1045997, EXPLICIT_ACTIVE, REPEATABLE READ, 1794891721712212483, 2026-11-17 13:02:01.704812)（1 行） |
| 15 | 窗口1 | Step4 T1 提交 | `COMMIT;` | OK, rowcount=0 |
| 16 | 窗口1 | T1 结束后再读 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 6755.94 |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
