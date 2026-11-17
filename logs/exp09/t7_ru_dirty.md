# t7_ru_dirty · T7 读未提交（READ UNCOMMITTED）× 脏读

- 目的：指导书 §2.2 (1)：T1 修改供应商 1 的余额（+1000）未提交，T2 读取，T1 回滚。预测（§1.2.3）：不发生脏读。注意：OB 拒绝设置 READ UNCOMMITTED（1235），本场景实际运行在会话默认的 READ COMMITTED 下。
- 运行：13:02:06.282 ～ 13:02:07.348（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501105
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t7_ru_dirty_session1.sql`、`sql/exp09/t7_ru_dirty_session2.sql`、`sql/exp09/t7_ru_dirty_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501106 | 3221501107 | root@% | 1 | READ-COMMITTED | 事务 T1（写者） |
| s2 | 窗口2 | 3221501108 | 3221501109 | root@% | 1 | READ-COMMITTED | 事务 T2（读者） |
| mon | 窗口3（监控） | 3221501110 | 3221501111 | root@% | 1 | READ-COMMITTED | 监控：服务端登记的事务隔离级别 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:02:07.220 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:07.219065 | 13:02:07.222539 | [conn_id, ac, iso, srv_now] (3221501106, 1, READ-COMMITTED, 2026-11-17 13:02:07.221274)（1 行） | 0.001 s  |  |  |
| 2 | 13:02:07.225 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:07.224744 | 13:02:07.227999 | [conn_id, ac, iso, srv_now] (3221501108, 1, READ-COMMITTED, 2026-11-17 13:02:07.225834)（1 行） | 0.002 s  |  |  |
| 3 | 13:02:07.231 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:07.230183 | 13:02:07.233485 | [conn_id, ac, iso, srv_now] (3221501110, 1, READ-COMMITTED, 2026-11-17 13:02:07.232371)（1 行） | 0.002 s  |  |  |
| 4 | 13:02:07.236 | s1 | RU 不被支持：报 1235 | `SET SESSION TRANSACTION ISOLATION LEVEL READ UNCOMMITTED` | 13:02:07.235689 | 13:02:07.238952 | **ERROR 1235**: isolation level is not supported | 0.002 s  | 报错 1235 | ✔ |
| 5 | 13:02:07.241 | s2 | RU 不被支持：报 1235 | `SET SESSION TRANSACTION ISOLATION LEVEL READ UNCOMMITTED` | 13:02:07.240034 | 13:02:07.243343 | **ERROR 1235**: isolation level is not supported | 0.002 s  | 报错 1235 | ✔ |
| 6 | 13:02:07.246 | s1 | SET 失败，保持连接时的默认 RC | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:02:07.245521 | 13:02:07.248780 | [iso, conn_id] (READ-COMMITTED, 3221501106)（1 行） | 0.002 s  | = READ-COMMITTED | ✔ |
| 7 | 13:02:07.252 | s2 | SET 失败，保持连接时的默认 RC | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:02:07.250965 | 13:02:07.254239 | [iso, conn_id] (READ-COMMITTED, 3221501108)（1 行） | 0.001 s  | = READ-COMMITTED | ✔ |
| 8 | 13:02:07.256 | s2 | Step1 隐式独立事务读原值 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:07.255369 | 13:02:07.258653 | s_acctbal = 5755.94 | 0.001 s  | = 5755.94 | ✔ |
| 9 | 13:02:07.261 | s1 |  | `START TRANSACTION` | 13:02:07.259730 | 13:02:07.263057 | OK, rowcount=0 | 0.002 s  |  |  |
| 10 | 13:02:07.266 | s2 | Step2 创建并发事务 T1、T2 | `START TRANSACTION` | 13:02:07.265260 | 13:02:07.267464 | OK, rowcount=0 | 0.001 s  |  |  |
| 11 | 13:02:07.270 | s1 | Step3 T1 修改（未提交） | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1` | 13:02:07.269637 | 13:02:07.272909 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.002 s  | 影响 1 行 | ✔ |
| 12 | 13:02:07.277 | s1 | T1 看得到自己的修改 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:07.275072 | 13:02:07.280507 | s_acctbal = 6755.94 | 0.002 s  | = 6755.94 | ✔ |
| 13 | 13:02:07.283 | s2 | Step4 T2 读：若为 6755.94 则发生脏读 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:07.282721 | 13:02:07.284889 | s_acctbal = 5755.94 | 0.002 s  | = 5755.94 | ✔ |
| 14 | 13:02:07.288 | mon | 两事务的服务端隔离级别 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501106, 3221501108) ORDER BY session_id` | 13:02:07.287073 | 13:02:07.293655 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501106, 1046051, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:07.261944) (3221501108, 1046052, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:07.266349)（2 行） | 0.005 s  |  |  |
| 15 | 13:02:07.296 | s2 | Step4 T2 提交 | `COMMIT` | 13:02:07.295855 | 13:02:07.298021 | OK, rowcount=0 | 0.001 s  |  |  |
| 16 | 13:02:07.300 | s1 | Step5 T1 回滚 | `ROLLBACK` | 13:02:07.299119 | 13:02:07.302384 | OK, rowcount=0 | 0.002 s  |  |  |
| 17 | 13:02:07.305 | s2 | 回滚后 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:07.304554 | 13:02:07.307927 | s_acctbal = 5755.94 | 0.001 s  | = 5755.94 | ✔ |

## 自动小结

- 预期核对：9 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501106, 1, READ-COMMITTED, 2026-11-17 13:02:07.221274)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501108, 1, READ-COMMITTED, 2026-11-17 13:02:07.225834)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501110, 1, READ-COMMITTED, 2026-11-17 13:02:07.232371)（1 行） |
| 4 | 窗口1 | RU 不被支持：报 1235 | `SET SESSION TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;` | **ERROR 1235**: isolation level is not supported |
| 5 | 窗口2 | RU 不被支持：报 1235 | `SET SESSION TRANSACTION ISOLATION LEVEL READ UNCOMMITTED;` | **ERROR 1235**: isolation level is not supported |
| 6 | 窗口1 | SET 失败，保持连接时的默认 RC | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (READ-COMMITTED, 3221501106)（1 行） |
| 7 | 窗口2 | SET 失败，保持连接时的默认 RC | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (READ-COMMITTED, 3221501108)（1 行） |
| 8 | 窗口2 | Step1 隐式独立事务读原值 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 5755.94 |
| 9 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 10 | 窗口2 | Step2 创建并发事务 T1、T2 | `START TRANSACTION;` | OK, rowcount=0 |
| 11 | 窗口1 | Step3 T1 修改（未提交） | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 12 | 窗口1 | T1 看得到自己的修改 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 6755.94 |
| 13 | 窗口2 | Step4 T2 读：若为 6755.94 则发生脏读 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 5755.94 |
| 14 | 窗口3（监控） | 两事务的服务端隔离级别 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501106, 1046051, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:07.261944) (3221501108, 1046052, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:07.266349)（2 行） |
| 15 | 窗口2 | Step4 T2 提交 | `COMMIT;` | OK, rowcount=0 |
| 16 | 窗口1 | Step5 T1 回滚 | `ROLLBACK;` | OK, rowcount=0 |
| 17 | 窗口2 | 回滚后 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 5755.94 |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
