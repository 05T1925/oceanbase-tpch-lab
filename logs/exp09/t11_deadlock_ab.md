# t11_deadlock_ab · T11 真死锁①：A 先开始（复现 E18）

- 目的：真死锁：A 锁 1 号 → B 锁 2 号 → A 请求 2 号（阻塞）→ B 请求 1 号，形成环。A 先开始事务并先加锁；预期后开始的 B 被选为牺牲者（1213），B 的 COMMIT 报 6002。
- 运行：13:03:22.811 ～ 13:03:26.037（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501305
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t11_deadlock_ab_session1.sql`、`sql/exp09/t11_deadlock_ab_session2.sql`、`sql/exp09/t11_deadlock_ab_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501306 | 3221501307 | root@% | 1 | READ-COMMITTED | 事务 A |
| s2 | 窗口2 | 3221501308 | 3221501309 | root@% | 1 | READ-COMMITTED | 事务 B |
| mon | 窗口3（监控） | 3221501310 | 3221501311 | root@% | 1 | READ-COMMITTED | 监控：事务表与死锁历史 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:03:23.300 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:23.298861 | 13:03:23.301009 | [conn_id, ac, iso, srv_now] (3221501306, 1, READ-COMMITTED, 2026-11-17 13:03:23.299933)（1 行） | 0.001 s  |  |  |
| 2 | 13:03:23.304 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:23.302114 | 13:03:23.304278 | [conn_id, ac, iso, srv_now] (3221501308, 1, READ-COMMITTED, 2026-11-17 13:03:23.303193)（1 行） | 0.001 s  |  |  |
| 3 | 13:03:23.314 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:23.311844 | 13:03:23.314024 | [conn_id, ac, iso, srv_now] (3221501310, 1, READ-COMMITTED, 2026-11-17 13:03:23.312921)（1 行） | 0.001 s  |  |  |
| 4 | 13:03:23.318 | s1 | 双方都调大语句超时，排除超时干扰 | `SET ob_query_timeout = 120000000` | 13:03:23.315102 | 13:03:23.318351 | OK, rowcount=0 | 0.001 s  |  |  |
| 5 | 13:03:23.321 | s2 |  | `SET ob_query_timeout = 120000000` | 13:03:23.319426 | 13:03:23.321585 | OK, rowcount=0 | 0.001 s  |  |  |
| 6 | 13:03:23.325 | s1 | A 先开始 | `START TRANSACTION` | 13:03:23.322675 | 13:03:23.324832 | OK, rowcount=0 | 0.001 s  |  |  |
| 7 | 13:03:23.328 | s1 | A 锁 1 号 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1` | 13:03:23.326995 | 13:03:23.333496 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.006 s  | 影响 1 行 | ✔ |
| 8 | 13:03:23.336 | — | （间隔 0.5 s） | 主线程等待 0.5 s | 13:03:23.334572 |  |  |  |  |  |
| 9 | 13:03:23.839 | s2 | B 后开始 | `START TRANSACTION` | 13:03:23.836171 | 13:03:23.839451 | OK, rowcount=0 | 0.001 s  |  |  |
| 10 | 13:03:23.842 | s2 | B 锁 2 号 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 2` | 13:03:23.840549 | 13:03:23.842698 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.001 s  | 影响 1 行 | ✔ |
| 11 | 13:03:23.846 | mon | 两事务的 tx_id 与开始时间（active_time） | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501306, 3221501308) ORDER BY session_id` | 13:03:23.843768 | 13:03:23.849177 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501306, 1046451, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:23.323756) (3221501308, 1046454, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:23.838315)（2 行） | 0.004 s  |  |  |
| 12 | 13:03:23.851 | s1 | A 请求 2 号：阻塞 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 2` | （见返回行） |  | ⏳ 已发出，等待中 |  |  |  |
| 12… | 13:03:25.851 | s1 |  | （主线程探测） | 13:03:25.851176 |  | 仍阻塞：已等 2 s |  |  |  |
| 13 | 13:03:25.858 | s2 | B 请求 1 号：成环 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 1` | 13:03:25.856565 | 13:03:25.970191 | **ERROR 1213**: Deadlock | 0.112 s （在 6 s 探测窗口内返回） |  |  |
| 12↩ | 13:03:25.967 | s1 | A 请求 2 号：阻塞 | 步骤 12 返回 | 13:03:23.850269 | 13:03:25.966907 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 阻塞 2.115 s（服务端 2.116638 s） |  |  |
| 14 | 13:03:25.972 | s1 |  | 等待本会话挂起的语句返回 | 13:03:25.971267 |  |  |  |  |  |
| 15 | 13:03:25.973 | s2 |  | 等待本会话挂起的语句返回 | 13:03:25.972337 |  |  |  |  |  |
| 16 | 13:03:25.976 | s1 | 牺牲者的 COMMIT 预期 6002 | `COMMIT` | 13:03:25.973418 | 13:03:25.984286 | OK, rowcount=0 | 0.008 s  |  |  |
| 17 | 13:03:25.987 | s2 | 牺牲者的 COMMIT 预期 6002 | `COMMIT` | 13:03:25.985361 | 13:03:25.989681 | **ERROR 6002**: Transaction rollbacked | 0.002 s  |  |  |
| 18 | 13:03:25.993 | mon | 最终值：谁的修改留下了 | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey` | 13:03:25.990770 | 13:03:25.994040 | [s_suppkey, s_acctbal] (1, 5756.94) (2, 4033.68)（2 行） | 0.001 s  |  |  |
| 19 | 13:03:25.997 | mon | test 租户的死锁历史（最近一次事件） | `SELECT event_id, detector_id, report_time, cycle_idx, cycle_size, role, priority_level, priority, create_time, start_delay_us, module, visitor, object, extra_name1, extra_value1, extra_name2, extra_value2 FROM oceanbase.DBA_OB_DEADLOCK_EVENT_HISTORY ORDER BY report_time DESC, cycle_idx LIMIT 2` | 13:03:25.995121 | 13:03:26.001838 | [event_id, detector_id, report_time, cycle_idx, cycle_size, role, priority_level, priority, create_time, start_delay_us, module, visitor, object, extra_name1, extra_value1, extra_name2, extra_value2] (7337921424450528876, 62, 2026-11-17 05:03:25.947455, 1, 2, victim, normal, 18444949181905713300, 2026-11-17 05:03:25.860485, 0, transaction, {txid:1046454}, {"INT":1}, current sql, UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 1, , ) (7337921424450528876, 61, 2026-11-17 05:03:25.947455, 2, 2, witness, normal, 18444949181906227859, 2026-11-17 05:03:23.852921, 0, transaction, {txid:1046451}, {"INT":2}, current sql, UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 2, , )（2 行） | 0.006 s  |  |  |

## 自动小结

- 预期核对：2 ✔ / 0 ✘
- 步骤 12（s1）阻塞 2.115 s，服务端 2.116638 s，结果：OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0）
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=2

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501306, 1, READ-COMMITTED, 2026-11-17 13:03:23.299933)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501308, 1, READ-COMMITTED, 2026-11-17 13:03:23.303193)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501310, 1, READ-COMMITTED, 2026-11-17 13:03:23.312921)（1 行） |
| 4 | 窗口1 | 双方都调大语句超时，排除超时干扰 | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 5 | 窗口2 |  | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 6 | 窗口1 | A 先开始 | `START TRANSACTION;` | OK, rowcount=0 |
| 7 | 窗口1 | A 锁 1 号 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 8 | — | （间隔 0.5 s） | 等待约 0.5 s | |
| 9 | 窗口2 | B 后开始 | `START TRANSACTION;` | OK, rowcount=0 |
| 10 | 窗口2 | B 锁 2 号 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 2;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 11 | 窗口3（监控） | 两事务的 tx_id 与开始时间（active_time） | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501306, 1046451, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:23.323756) (3221501308, 1046454, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:23.838315)（2 行） |
| 12 | 窗口1 | A 请求 2 号：阻塞 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 2;` | **光标停住（阻塞）**；2.1 s 后返回：OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 13 | 窗口2 | B 请求 1 号：成环 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 1;` | **ERROR 1213**: Deadlock |
| 14 | 窗口1 |  | 等该窗口被阻塞的语句返回 | |
| 15 | 窗口2 |  | 等该窗口被阻塞的语句返回 | |
| 16 | 窗口1 | 牺牲者的 COMMIT 预期 6002 | `COMMIT;` | OK, rowcount=0 |
| 17 | 窗口2 | 牺牲者的 COMMIT 预期 6002 | `COMMIT;` | **ERROR 6002**: Transaction rollbacked |
| 18 | 窗口3（监控） | 最终值：谁的修改留下了 | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;` | [s_suppkey, s_acctbal] (1, 5756.94) (2, 4033.68)（2 行） |
| 19 | 窗口3（监控） | test 租户的死锁历史（最近一次事件） | `SELECT event_id, detector_id, report_time, cycle_idx, cycle_size, role, priority_level, priority, create_time, start_delay_us, module, visitor, object, extra_name1, extra_value1, extra_name2, extra_value2 FROM oceanbase.DBA_OB_DEADLOCK_EVENT_HISTORY ORDER BY report_time DESC, cycle_idx LIMIT 2;` | [event_id, detector_id, report_time, cycle_idx, cycle_size, role, priority_level, priority, create_time, start_delay_us, module, visitor, object, extra_name1, extra_value1, extra_name2, extra_value2] (7337921424450528876, 62, 2026-11-17 05:03:25.947455, 1, 2, victim, normal, 18444949181905713300, 2026-11-17 05:03:25.860485, 0, transaction, {txid:1046454}, {"INT":1}, current sql, UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 1, , ) (7337921424450528876, 61, 2026-11-17 05:03:25.947455, 2, 2, witness, normal, 18444949181906227859, 2026-11-17 05:03:23.852921, 0, transaction, {txid:1046451}, {"INT":2}, current sql, UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 2, , )（2 行） |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
