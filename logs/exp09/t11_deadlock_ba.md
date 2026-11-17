# t11_deadlock_ba · T11 真死锁②：交换开始顺序，B 先开始

- 目的：真死锁：A 锁 1 号 → B 锁 2 号 → A 请求 2 号（阻塞）→ B 请求 1 号，形成环。B 先开始事务并先加锁，其余步骤不变（仍由 B 的请求闭合环）。若牺牲者变为 A，则规则是'牺牲开始最晚者'而非'牺牲闭环者'。
- 运行：13:03:26.051 ～ 13:03:29.202（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501312
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t11_deadlock_ba_session1.sql`、`sql/exp09/t11_deadlock_ba_session2.sql`、`sql/exp09/t11_deadlock_ba_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501313 | 3221501314 | root@% | 1 | READ-COMMITTED | 事务 A |
| s2 | 窗口2 | 3221501315 | 3221501316 | root@% | 1 | READ-COMMITTED | 事务 B |
| mon | 窗口3（监控） | 3221501317 | 3221501318 | root@% | 1 | READ-COMMITTED | 监控：事务表与死锁历史 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:03:26.489 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:26.487076 | 13:03:26.490318 | [conn_id, ac, iso, srv_now] (3221501313, 1, READ-COMMITTED, 2026-11-17 13:03:26.488155)（1 行） | 0.001 s  |  |  |
| 2 | 13:03:26.493 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:26.491412 | 13:03:26.493566 | [conn_id, ac, iso, srv_now] (3221501315, 1, READ-COMMITTED, 2026-11-17 13:03:26.492491)（1 行） | 0.001 s  |  |  |
| 3 | 13:03:26.496 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:26.494643 | 13:03:26.496839 | [conn_id, ac, iso, srv_now] (3221501317, 1, READ-COMMITTED, 2026-11-17 13:03:26.495723)（1 行） | 0.001 s  |  |  |
| 4 | 13:03:26.500 | s1 | 双方都调大语句超时，排除超时干扰 | `SET ob_query_timeout = 120000000` | 13:03:26.497937 | 13:03:26.501177 | OK, rowcount=0 | 0.001 s  |  |  |
| 5 | 13:03:26.504 | s2 |  | `SET ob_query_timeout = 120000000` | 13:03:26.502251 | 13:03:26.504407 | OK, rowcount=0 | 0.001 s  |  |  |
| 6 | 13:03:26.507 | s2 | B 先开始 | `START TRANSACTION` | 13:03:26.505508 | 13:03:26.507704 | OK, rowcount=0 | 0.001 s  |  |  |
| 7 | 13:03:26.510 | s2 | B 锁 2 号 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 2` | 13:03:26.508776 | 13:03:26.510928 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.001 s  | 影响 1 行 | ✔ |
| 8 | 13:03:26.513 | — | （间隔 0.5 s） | 主线程等待 0.5 s | 13:03:26.512004 |  |  |  |  |  |
| 9 | 13:03:27.016 | s1 | A 后开始 | `START TRANSACTION` | 13:03:27.014070 | 13:03:27.017329 | OK, rowcount=0 | 0.001 s  |  |  |
| 10 | 13:03:27.021 | s1 | A 锁 1 号 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1` | 13:03:27.018416 | 13:03:27.021669 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.002 s  | 影响 1 行 | ✔ |
| 11 | 13:03:27.025 | mon | 两事务的 tx_id 与开始时间（active_time） | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501313, 3221501315) ORDER BY session_id` | 13:03:27.023833 | 13:03:27.029243 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501313, 1046472, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:27.016231) (3221501315, 1046465, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:26.506593)（2 行） | 0.004 s  |  |  |
| 12 | 13:03:27.031 | s1 | A 请求 2 号：阻塞 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 2` | （见返回行） |  | ⏳ 已发出，等待中 |  |  |  |
| 12… | 13:03:29.043 | s1 |  | （主线程探测） | 13:03:29.042660 |  | 仍阻塞：已等 2 s |  |  |  |
| 13 | 13:03:29.046 | s2 | B 请求 1 号：成环 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 1` | 13:03:29.044812 | 13:03:29.135740 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.090 s （在 6 s 探测窗口内返回） |  |  |
| 14 | 13:03:29.137 | s1 |  | 等待本会话挂起的语句返回 | 13:03:29.136816 |  |  |  |  |  |
| 12↩ | 13:03:29.141 | s1 | A 请求 2 号：阻塞 | 步骤 12 返回 | 13:03:27.030328 | 13:03:29.141116 | **ERROR 1213**: Deadlock | 阻塞 2.108 s（服务端 2.110788 s） |  |  |
| 15 | 13:03:29.142 | s2 |  | 等待本会话挂起的语句返回 | 13:03:29.142219 |  |  |  |  |  |
| 16 | 13:03:29.144 | s1 | 牺牲者的 COMMIT 预期 6002 | `COMMIT` | 13:03:29.143294 | 13:03:29.145455 | **ERROR 6002**: Transaction rollbacked | 0.001 s  |  |  |
| 17 | 13:03:29.148 | s2 | 牺牲者的 COMMIT 预期 6002 | `COMMIT` | 13:03:29.146538 | 13:03:29.156323 | OK, rowcount=0 | 0.009 s  |  |  |
| 18 | 13:03:29.159 | mon | 最终值：谁的修改留下了 | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey` | 13:03:29.157403 | 13:03:29.160713 | [s_suppkey, s_acctbal] (1, 5765.94) (2, 4042.68)（2 行） | 0.002 s  |  |  |
| 19 | 13:03:29.163 | mon | test 租户的死锁历史（最近一次事件） | `SELECT event_id, detector_id, report_time, cycle_idx, cycle_size, role, priority_level, priority, create_time, start_delay_us, module, visitor, object, extra_name1, extra_value1, extra_name2, extra_value2 FROM oceanbase.DBA_OB_DEADLOCK_EVENT_HISTORY ORDER BY report_time DESC, cycle_idx LIMIT 2` | 13:03:29.161815 | 13:03:29.166118 | [event_id, detector_id, report_time, cycle_idx, cycle_size, role, priority_level, priority, create_time, start_delay_us, module, visitor, object, extra_name1, extra_value1, extra_name2, extra_value2] (13493195177013020029, 63, 2026-11-17 05:03:29.106711, 1, 2, victim, normal, 18444949181902535384, 2026-11-17 05:03:27.343650, 0, transaction, {txid:1046472}, {"INT":2}, current sql, UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 2, , ) (13493195177013020029, 64, 2026-11-17 05:03:29.106711, 2, 2, witness, normal, 18444949181903045022, 2026-11-17 05:03:29.479380, 0, transaction, {txid:1046465}, {"INT":1}, current sql, UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 1, , )（2 行） | 0.003 s  |  |  |

## 自动小结

- 预期核对：2 ✔ / 0 ✘
- 步骤 12（s1）阻塞 2.108 s，服务端 2.110788 s，结果：**ERROR 1213**: Deadlock
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=2

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501313, 1, READ-COMMITTED, 2026-11-17 13:03:26.488155)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501315, 1, READ-COMMITTED, 2026-11-17 13:03:26.492491)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501317, 1, READ-COMMITTED, 2026-11-17 13:03:26.495723)（1 行） |
| 4 | 窗口1 | 双方都调大语句超时，排除超时干扰 | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 5 | 窗口2 |  | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 6 | 窗口2 | B 先开始 | `START TRANSACTION;` | OK, rowcount=0 |
| 7 | 窗口2 | B 锁 2 号 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 2;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 8 | — | （间隔 0.5 s） | 等待约 0.5 s | |
| 9 | 窗口1 | A 后开始 | `START TRANSACTION;` | OK, rowcount=0 |
| 10 | 窗口1 | A 锁 1 号 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 11 | 窗口3（监控） | 两事务的 tx_id 与开始时间（active_time） | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501313, 1046472, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:27.016231) (3221501315, 1046465, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:26.506593)（2 行） |
| 12 | 窗口1 | A 请求 2 号：阻塞 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 2;` | **光标停住（阻塞）**；2.1 s 后返回：**ERROR 1213**: Deadlock |
| 13 | 窗口2 | B 请求 1 号：成环 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 14 | 窗口1 |  | 等该窗口被阻塞的语句返回 | |
| 15 | 窗口2 |  | 等该窗口被阻塞的语句返回 | |
| 16 | 窗口1 | 牺牲者的 COMMIT 预期 6002 | `COMMIT;` | **ERROR 6002**: Transaction rollbacked |
| 17 | 窗口2 | 牺牲者的 COMMIT 预期 6002 | `COMMIT;` | OK, rowcount=0 |
| 18 | 窗口3（监控） | 最终值：谁的修改留下了 | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;` | [s_suppkey, s_acctbal] (1, 5765.94) (2, 4042.68)（2 行） |
| 19 | 窗口3（监控） | test 租户的死锁历史（最近一次事件） | `SELECT event_id, detector_id, report_time, cycle_idx, cycle_size, role, priority_level, priority, create_time, start_delay_us, module, visitor, object, extra_name1, extra_value1, extra_name2, extra_value2 FROM oceanbase.DBA_OB_DEADLOCK_EVENT_HISTORY ORDER BY report_time DESC, cycle_idx LIMIT 2;` | [event_id, detector_id, report_time, cycle_idx, cycle_size, role, priority_level, priority, create_time, start_delay_us, module, visitor, object, extra_name1, extra_value1, extra_name2, extra_value2] (13493195177013020029, 63, 2026-11-17 05:03:29.106711, 1, 2, victim, normal, 18444949181902535384, 2026-11-17 05:03:27.343650, 0, transaction, {txid:1046472}, {"INT":2}, current sql, UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 2, , ) (13493195177013020029, 64, 2026-11-17 05:03:29.106711, 2, 2, witness, normal, 18444949181903045022, 2026-11-17 05:03:29.479380, 0, transaction, {txid:1046465}, {"INT":1}, current sql, UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 1, , )（2 行） |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
