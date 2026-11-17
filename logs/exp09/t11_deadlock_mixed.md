# t11_deadlock_mixed · T11 真死锁③：A 先 START TRANSACTION、B 先执行第一条 DML

- 目的：真死锁：A 锁 1 号 → B 锁 2 号 → A 请求 2 号（阻塞）→ B 请求 1 号，形成环。区分'开始时间'指 START TRANSACTION 还是第一条语句；死锁后牺牲者先执行一条普通查询再 COMMIT。
- 运行：13:03:29.220 ～ 13:03:33.478（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501332
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t11_deadlock_mixed_session1.sql`、`sql/exp09/t11_deadlock_mixed_session2.sql`、`sql/exp09/t11_deadlock_mixed_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501333 | 3221501334 | root@% | 1 | READ-COMMITTED | 事务 A |
| s2 | 窗口2 | 3221501335 | 3221501336 | root@% | 1 | READ-COMMITTED | 事务 B |
| mon | 窗口3（监控） | 3221501337 | 3221501338 | root@% | 1 | READ-COMMITTED | 监控：事务表与死锁历史 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:03:29.737 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:29.735213 | 13:03:29.738518 | [conn_id, ac, iso, srv_now] (3221501333, 1, READ-COMMITTED, 2026-11-17 13:03:29.737414)（1 行） | 0.001 s  |  |  |
| 2 | 13:03:29.741 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:29.739616 | 13:03:29.741770 | [conn_id, ac, iso, srv_now] (3221501335, 1, READ-COMMITTED, 2026-11-17 13:03:29.740687)（1 行） | 0.001 s  |  |  |
| 3 | 13:03:29.745 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:29.742850 | 13:03:29.745011 | [conn_id, ac, iso, srv_now] (3221501337, 1, READ-COMMITTED, 2026-11-17 13:03:29.743929)（1 行） | 0.001 s  |  |  |
| 4 | 13:03:29.748 | s1 | 双方都调大语句超时，排除超时干扰 | `SET ob_query_timeout = 120000000` | 13:03:29.747164 | 13:03:29.749320 | OK, rowcount=0 | 0.001 s  |  |  |
| 5 | 13:03:29.752 | s2 |  | `SET ob_query_timeout = 120000000` | 13:03:29.751589 | 13:03:29.753232 | OK, rowcount=0 | 0.001 s  |  |  |
| 6 | 13:03:29.757 | s1 | A 先 START | `START TRANSACTION` | 13:03:29.755410 | 13:03:29.758646 | OK, rowcount=0 | 0.001 s  |  |  |
| 7 | 13:03:29.760 | — |  | 主线程等待 0.5 s | 13:03:29.759728 |  |  |  |  |  |
| 8 | 13:03:30.263 | s2 | B 后 START | `START TRANSACTION` | 13:03:30.261658 | 13:03:30.264907 | OK, rowcount=0 | 0.001 s  |  |  |
| 9 | 13:03:30.266 | — |  | 主线程等待 0.5 s | 13:03:30.265989 |  |  |  |  |  |
| 10 | 13:03:30.770 | s2 | B 锁 2 号 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 2` | 13:03:30.768748 | 13:03:30.770951 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.001 s  | 影响 1 行 | ✔ |
| 11 | 13:03:30.773 | — | （B 先执行第一条 DML） | 主线程等待 0.5 s | 13:03:30.772030 |  |  |  |  |  |
| 12 | 13:03:31.276 | s1 | A 锁 1 号 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1` | 13:03:31.274547 | 13:03:31.276705 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.001 s  | 影响 1 行 | ✔ |
| 13 | 13:03:31.279 | mon | 两事务的 tx_id 与开始时间（active_time） | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501333, 3221501335) ORDER BY session_id` | 13:03:31.277789 | 13:03:31.283233 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501333, 1046484, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:29.756488) (3221501335, 1046485, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:30.262745)（2 行） | 0.004 s  |  |  |
| 14 | 13:03:31.284 | s1 | A 请求 2 号：阻塞 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 2` | （见返回行） |  | ⏳ 已发出，等待中 |  |  |  |
| 14… | 13:03:33.299 | s1 |  | （主线程探测） | 13:03:33.299367 |  | 仍阻塞：已等 2 s |  |  |  |
| 15 | 13:03:33.302 | s2 | B 请求 1 号：成环 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 1` | 13:03:33.301525 | 13:03:33.407560 | **ERROR 1213**: Deadlock | 0.106 s （在 6 s 探测窗口内返回） |  |  |
| 14↩ | 13:03:33.399 | s1 | A 请求 2 号：阻塞 | 步骤 14 返回 | 13:03:31.284325 | 13:03:33.398887 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 阻塞 2.114 s（服务端 2.114562 s） |  |  |
| 16 | 13:03:33.409 | s1 |  | 等待本会话挂起的语句返回 | 13:03:33.408674 |  |  |  |  |  |
| 17 | 13:03:33.410 | s2 |  | 等待本会话挂起的语句返回 | 13:03:33.409760 |  |  |  |  |  |
| 18 | 13:03:33.412 | s1 | 死锁之后、COMMIT 之前先执行一条普通查询 | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey` | 13:03:33.410836 | 13:03:33.412995 | [s_suppkey, s_acctbal] (1, 5756.94) (2, 4033.68)（2 行） | 0.001 s  |  |  |
| 19 | 13:03:33.415 | s1 | 牺牲者的 COMMIT 预期 6002 | `COMMIT` | 13:03:33.414074 | 13:03:33.423846 | OK, rowcount=0 | 0.009 s  |  |  |
| 20 | 13:03:33.428 | s2 | 死锁之后、COMMIT 之前先执行一条普通查询 | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey` | 13:03:33.426045 | 13:03:33.429384 | **ERROR 1213**: Deadlock | 0.001 s  |  |  |
| 21 | 13:03:33.432 | s2 | 牺牲者的 COMMIT 预期 6002 | `COMMIT` | 13:03:33.430486 | 13:03:33.432718 | **ERROR 6002**: Transaction rollbacked | 0.002 s  |  |  |
| 22 | 13:03:33.435 | mon | 最终值：谁的修改留下了 | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey` | 13:03:33.433957 | 13:03:33.436115 | [s_suppkey, s_acctbal] (1, 5756.94) (2, 4033.68)（2 行） | 0.001 s  |  |  |
| 23 | 13:03:33.439 | mon | test 租户的死锁历史（最近一次事件） | `SELECT event_id, detector_id, report_time, cycle_idx, cycle_size, role, priority_level, priority, create_time, start_delay_us, module, visitor, object, extra_name1, extra_value1, extra_name2, extra_value2 FROM oceanbase.DBA_OB_DEADLOCK_EVENT_HISTORY ORDER BY report_time DESC, cycle_idx LIMIT 2` | 13:03:33.437190 | 13:03:33.440420 | [event_id, detector_id, report_time, cycle_idx, cycle_size, role, priority_level, priority, create_time, start_delay_us, module, visitor, object, extra_name1, extra_value1, extra_name2, extra_value2] (10459076603336246629, 66, 2026-11-17 05:03:33.379664, 1, 2, victim, normal, 18444949181899288870, 2026-11-17 05:03:33.304063, 0, transaction, {txid:1046485}, {"INT":1}, current sql, UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 1, , ) (10459076603336246629, 65, 2026-11-17 05:03:33.379664, 2, 2, witness, normal, 18444949181899795127, 2026-11-17 05:03:31.287838, 0, transaction, {txid:1046484}, {"INT":2}, current sql, UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 2, , )（2 行） | 0.002 s  |  |  |

## 自动小结

- 预期核对：2 ✔ / 0 ✘
- 步骤 14（s1）阻塞 2.114 s，服务端 2.114562 s，结果：OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0）
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=2

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501333, 1, READ-COMMITTED, 2026-11-17 13:03:29.737414)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501335, 1, READ-COMMITTED, 2026-11-17 13:03:29.740687)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501337, 1, READ-COMMITTED, 2026-11-17 13:03:29.743929)（1 行） |
| 4 | 窗口1 | 双方都调大语句超时，排除超时干扰 | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 5 | 窗口2 |  | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 6 | 窗口1 | A 先 START | `START TRANSACTION;` | OK, rowcount=0 |
| 7 | — |  | 等待约 0.5 s | |
| 8 | 窗口2 | B 后 START | `START TRANSACTION;` | OK, rowcount=0 |
| 9 | — |  | 等待约 0.5 s | |
| 10 | 窗口2 | B 锁 2 号 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 2;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 11 | — | （B 先执行第一条 DML） | 等待约 0.5 s | |
| 12 | 窗口1 | A 锁 1 号 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 13 | 窗口3（监控） | 两事务的 tx_id 与开始时间（active_time） | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501333, 1046484, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:29.756488) (3221501335, 1046485, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:30.262745)（2 行） |
| 14 | 窗口1 | A 请求 2 号：阻塞 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 2;` | **光标停住（阻塞）**；2.1 s 后返回：OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 15 | 窗口2 | B 请求 1 号：成环 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 1;` | **ERROR 1213**: Deadlock |
| 16 | 窗口1 |  | 等该窗口被阻塞的语句返回 | |
| 17 | 窗口2 |  | 等该窗口被阻塞的语句返回 | |
| 18 | 窗口1 | 死锁之后、COMMIT 之前先执行一条普通查询 | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;` | [s_suppkey, s_acctbal] (1, 5756.94) (2, 4033.68)（2 行） |
| 19 | 窗口1 | 牺牲者的 COMMIT 预期 6002 | `COMMIT;` | OK, rowcount=0 |
| 20 | 窗口2 | 死锁之后、COMMIT 之前先执行一条普通查询 | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;` | **ERROR 1213**: Deadlock |
| 21 | 窗口2 | 牺牲者的 COMMIT 预期 6002 | `COMMIT;` | **ERROR 6002**: Transaction rollbacked |
| 22 | 窗口3（监控） | 最终值：谁的修改留下了 | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;` | [s_suppkey, s_acctbal] (1, 5756.94) (2, 4033.68)（2 行） |
| 23 | 窗口3（监控） | test 租户的死锁历史（最近一次事件） | `SELECT event_id, detector_id, report_time, cycle_idx, cycle_size, role, priority_level, priority, create_time, start_delay_us, module, visitor, object, extra_name1, extra_value1, extra_name2, extra_value2 FROM oceanbase.DBA_OB_DEADLOCK_EVENT_HISTORY ORDER BY report_time DESC, cycle_idx LIMIT 2;` | [event_id, detector_id, report_time, cycle_idx, cycle_size, role, priority_level, priority, create_time, start_delay_us, module, visitor, object, extra_name1, extra_value1, extra_name2, extra_value2] (10459076603336246629, 66, 2026-11-17 05:03:33.379664, 1, 2, victim, normal, 18444949181899288870, 2026-11-17 05:03:33.304063, 0, transaction, {txid:1046485}, {"INT":1}, current sql, UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 1, , ) (10459076603336246629, 65, 2026-11-17 05:03:33.379664, 2, 2, witness, normal, 18444949181899795127, 2026-11-17 05:03:31.287838, 0, transaction, {txid:1046484}, {"INT":2}, current sql, UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 2, , )（2 行） |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
