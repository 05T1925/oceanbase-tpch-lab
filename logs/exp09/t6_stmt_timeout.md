# t6_stmt_timeout · T6 失败类型：语句超时（ob_query_timeout）发生在显式事务中

- 目的：T1 修改供应商 4（+1）后，把本会话语句超时设为 2 s，执行 SELECT SLEEP(5) 触发超时；随后检查：之前的修改还在吗、事务还在吗、行锁还被持有吗（T2 以 1 s 锁超时去抢），COMMIT 的结果。
- 运行：13:02:31.972 ～ 13:02:35.810（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501198
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t6_stmt_timeout_session1.sql`、`sql/exp09/t6_stmt_timeout_session2.sql`、`sql/exp09/t6_stmt_timeout_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501199 | 3221501200 | root@% | 1 | READ-COMMITTED | 事务 T1 |
| s2 | 窗口2 | 3221501201 | 3221501202 | root@% | 1 | READ-COMMITTED | 探测者：能否拿到供应商 4 的行锁 |
| mon | 窗口3（监控） | 3221501203 | 3221501204 | root@% | 1 | READ-COMMITTED | 监控 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:02:32.688 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:32.686102 | 13:02:32.689413 | [conn_id, ac, iso, srv_now] (3221501199, 1, READ-COMMITTED, 2026-11-17 13:02:32.688297)（1 行） | 0.002 s  |  |  |
| 2 | 13:02:32.692 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:32.690495 | 13:02:32.693748 | [conn_id, ac, iso, srv_now] (3221501201, 1, READ-COMMITTED, 2026-11-17 13:02:32.692670)（1 行） | 0.001 s  |  |  |
| 3 | 13:02:32.696 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:32.694821 | 13:02:32.698079 | [conn_id, ac, iso, srv_now] (3221501203, 1, READ-COMMITTED, 2026-11-17 13:02:32.695903)（1 行） | 0.001 s  |  |  |
| 4 | 13:02:32.700 | s1 |  | `START TRANSACTION` | 13:02:32.699198 | 13:02:32.701357 | OK, rowcount=0 | 0.001 s  |  |  |
| 5 | 13:02:32.704 | s1 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 4` | 13:02:32.702456 | 13:02:32.705757 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.001 s  | 影响 1 行 | ✔ |
| 6 | 13:02:32.709 | mon |  | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501199, 3221501201) ORDER BY session_id` | 13:02:32.706855 | 13:02:32.712415 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501199, 1046215, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:32.700281)（1 行） | 0.004 s  |  |  |
| 7 | 13:02:32.715 | s1 | 语句超时 2 s | `SET ob_query_timeout = 2000000` | 13:02:32.714578 | 13:02:32.716727 | OK, rowcount=0 | 0.002 s  |  |  |
| 8 | 13:02:32.720 | s1 | 2 s 后被中断 | `SELECT SLEEP(5)` | 13:02:32.718864 | 13:02:34.726374 | **ERROR 4012**: Timeout, query has reached the maximum query timeout: 2000000(us), maybe you can adjust the session variable ob_query_timeout or query_timeout hint, and try again. | 2.006 s （在 4 s 探测窗口内返回） | 报错 4012 | ✔ |
| 9 | 13:02:34.729 | mon | T1 的事务还在吗 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501199, 3221501201) ORDER BY session_id` | 13:02:34.727449 | 13:02:34.731755 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501199, 1046215, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:32.700281)（1 行） | 0.003 s  |  |  |
| 10 | 13:02:34.734 | s1 |  | `SET ob_query_timeout = 10000000` | 13:02:34.732839 | 13:02:34.734989 | OK, rowcount=0 | 0.001 s  |  |  |
| 11 | 13:02:34.737 | s1 | T1 自己读：4642.08 → +1 还在 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 4` | 13:02:34.736102 | 13:02:34.738254 | s_acctbal = 4642.08 | 0.001 s  |  |  |
| 12 | 13:02:34.740 | s2 | 锁等待 1 s（只对显式事务生效，见 t11_lockwait_autocommit） | `SET ob_trx_lock_timeout = 1000000` | 13:02:34.739338 | 13:02:34.741515 | OK, rowcount=0 | 0.001 s  |  |  |
| 13 | 13:02:34.743 | s2 |  | `START TRANSACTION` | 13:02:34.741515 | 13:02:34.743663 | OK, rowcount=0 | 0.001 s  |  |  |
| 14 | 13:02:34.746 | s2 | 1 s 后 1205 → 行锁仍被 T1 持有；立即成功 → 已释放 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 100 WHERE s_suppkey = 4` | 13:02:34.744736 | 13:02:35.748963 | **ERROR 1205**: Lock wait timeout exceeded; try restarting transaction | 1.003 s （在 3 s 探测窗口内返回） |  |  |
| 15 | 13:02:35.753 | s2 |  | `ROLLBACK` | 13:02:35.752273 | 13:02:35.755510 | OK, rowcount=0 | 0.002 s  |  |  |
| 16 | 13:02:35.758 | s1 | COMMIT 成功/6002 | `COMMIT` | 13:02:35.757683 | 13:02:35.766320 | OK, rowcount=0 | 0.008 s  |  |  |
| 17 | 13:02:35.769 | mon | 最终值 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 4` | 13:02:35.767395 | 13:02:35.770608 | s_acctbal = 4642.08 | 0.001 s  |  |  |

## 自动小结

- 预期核对：2 ✔ / 0 ✘
- 步骤 8（s1）阻塞 2.006 s，服务端 2.007510 s，结果：**ERROR 4012**: Timeout, query has reached the maximum query timeout: 2000000(us), maybe you can adjust the session variable ob_query_timeout or query_timeout hint, and try again.
- 步骤 14（s2）阻塞 1.003 s，服务端 1.004227 s，结果：**ERROR 1205**: Lock wait timeout exceeded; try restarting transaction
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=1

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501199, 1, READ-COMMITTED, 2026-11-17 13:02:32.688297)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501201, 1, READ-COMMITTED, 2026-11-17 13:02:32.692670)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501203, 1, READ-COMMITTED, 2026-11-17 13:02:32.695903)（1 行） |
| 4 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 5 | 窗口1 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 4;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 6 | 窗口3（监控） |  | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501199, 1046215, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:32.700281)（1 行） |
| 7 | 窗口1 | 语句超时 2 s | `SET ob_query_timeout = 2000000;` | OK, rowcount=0 |
| 8 | 窗口1 | 2 s 后被中断 | `SELECT SLEEP(5);` | **光标停住（阻塞）**；2.0 s 后返回：**ERROR 4012**: Timeout, query has reached the maximum query timeout: 2000000(us), maybe you can adjust the session variable ob_query_timeout or query_timeout hint, and try again. |
| 9 | 窗口3（监控） | T1 的事务还在吗 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501199, 1046215, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:32.700281)（1 行） |
| 10 | 窗口1 |  | `SET ob_query_timeout = 10000000;` | OK, rowcount=0 |
| 11 | 窗口1 | T1 自己读：4642.08 → +1 还在 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 4;` | s_acctbal = 4642.08 |
| 12 | 窗口2 | 锁等待 1 s（只对显式事务生效，见 t11_lockwait_autocommit） | `SET ob_trx_lock_timeout = 1000000;` | OK, rowcount=0 |
| 13 | 窗口2 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 14 | 窗口2 | 1 s 后 1205 → 行锁仍被 T1 持有；立即成功 → 已释放 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 100 WHERE s_suppkey = 4;` | **光标停住（阻塞）**；1.0 s 后返回：**ERROR 1205**: Lock wait timeout exceeded; try restarting transaction |
| 15 | 窗口2 |  | `ROLLBACK;` | OK, rowcount=0 |
| 16 | 窗口1 | COMMIT 成功/6002 | `COMMIT;` | OK, rowcount=0 |
| 17 | 窗口3（监控） | 最终值 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 4;` | s_acctbal = 4642.08 |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
