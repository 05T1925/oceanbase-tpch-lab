# t6_trx_timeout · T6 失败类型：事务超时（ob_trx_timeout = 5 s）

- 目的：T1 设事务超时 5 s，开始事务修改供应商 4 后空闲 7 s，再执行语句与 COMMIT；T2 检查行锁是否已释放。
- 运行：13:02:35.826 ～ 13:02:43.405（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501205
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t6_trx_timeout_session1.sql`、`sql/exp09/t6_trx_timeout_session2.sql`、`sql/exp09/t6_trx_timeout_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501206 | 3221501207 | root@% | 1 | READ-COMMITTED | 事务 T1 |
| s2 | 窗口2 | 3221501208 | 3221501209 | root@% | 1 | READ-COMMITTED | 探测者 |
| mon | 窗口3（监控） | 3221501210 | 3221501211 | root@% | 1 | READ-COMMITTED | 监控 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:02:36.284 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:36.282633 | 13:02:36.285890 | [conn_id, ac, iso, srv_now] (3221501206, 1, READ-COMMITTED, 2026-11-17 13:02:36.284817)（1 行） | 0.001 s  |  |  |
| 2 | 13:02:36.288 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:36.287000 | 13:02:36.290320 | [conn_id, ac, iso, srv_now] (3221501208, 1, READ-COMMITTED, 2026-11-17 13:02:36.289169)（1 行） | 0.001 s  |  |  |
| 3 | 13:02:36.292 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:36.291433 | 13:02:36.293610 | [conn_id, ac, iso, srv_now] (3221501210, 1, READ-COMMITTED, 2026-11-17 13:02:36.292533)（1 行） | 0.001 s  |  |  |
| 4 | 13:02:36.296 | s1 | 事务超时 5 s（会话级） | `SET ob_trx_timeout = 5000000` | 13:02:36.294688 | 13:02:36.296847 | OK, rowcount=0 | 0.001 s  |  |  |
| 5 | 13:02:36.299 | s1 |  | `START TRANSACTION` | 13:02:36.297925 | 13:02:36.301176 | OK, rowcount=0 | 0.001 s  |  |  |
| 6 | 13:02:36.303 | s1 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 4` | 13:02:36.302253 | 13:02:36.307650 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.004 s  | 影响 1 行 | ✔ |
| 7 | 13:02:36.310 | mon |  | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501206, 3221501208) ORDER BY session_id` | 13:02:36.308740 | 13:02:36.315251 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501206, 1046229, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:36.299015)（1 行） | 0.004 s  |  |  |
| 8 | 13:02:36.318 | — | （T1 空闲，超过 5 s 事务超时） | 主线程等待 7 s | 13:02:36.318486 |  |  |  |  |  |
| 9 | 13:02:43.322 | mon | 超时后 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501206, 3221501208) ORDER BY session_id` | 13:02:43.321763 | 13:02:43.327143 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501206, 1046229, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:36.299015)（1 行） | 0.004 s  |  |  |
| 10 | 13:02:43.330 | s2 | 锁等待 1 s（只对显式事务生效） | `SET ob_trx_lock_timeout = 1000000` | 13:02:43.328223 | 13:02:43.331488 | OK, rowcount=0 | 0.001 s  |  |  |
| 11 | 13:02:43.333 | s2 |  | `START TRANSACTION` | 13:02:43.332565 | 13:02:43.334711 | OK, rowcount=0 | 0.001 s  |  |  |
| 12 | 13:02:43.336 | s2 | 立即成功 → 行锁已随超时释放；1 s 后 1205 → 仍被持有 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 100 WHERE s_suppkey = 4` | 13:02:43.335783 | 13:02:43.337938 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.001 s （在 3 s 探测窗口内返回） |  |  |
| 13 | 13:02:43.340 | s2 |  | `COMMIT` | 13:02:43.339015 | 13:02:43.348733 | OK, rowcount=0 | 0.008 s  |  |  |
| 14 | 13:02:43.350 | s1 | 超时后 T1 的下一条语句 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 4` | 13:02:43.349809 | 13:02:43.351959 | **ERROR 4012**: Transaction timeout occurred, please rollback the transaction, set the variable ob_trx_timeout to a larger value and then restart the transaction | 0.001 s  |  |  |
| 15 | 13:02:43.353 | s1 | 再写 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 3` | 13:02:43.353033 | 13:02:43.356328 | **ERROR 4012**: Transaction timeout occurred, please rollback the transaction, set the variable ob_trx_timeout to a larger value and then restart the transaction | 0.001 s  |  |  |
| 16 | 13:02:43.358 | s1 |  | `COMMIT` | 13:02:43.357412 | 13:02:43.360693 | **ERROR 6002**: Transaction rollbacked | 0.001 s  |  |  |
| 17 | 13:02:43.362 | s1 | 之后的新语句 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 4` | 13:02:43.361769 | 13:02:43.363935 | s_acctbal = 4741.08 | 0.001 s  |  |  |
| 18 | 13:02:43.365 | mon |  | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (3, 4) ORDER BY s_suppkey` | 13:02:43.365010 | 13:02:43.367160 | [s_suppkey, s_acctbal] (3, 4192.40) (4, 4741.08)（2 行） | 0.001 s  |  |  |

## 自动小结

- 预期核对：1 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=1

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501206, 1, READ-COMMITTED, 2026-11-17 13:02:36.284817)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501208, 1, READ-COMMITTED, 2026-11-17 13:02:36.289169)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501210, 1, READ-COMMITTED, 2026-11-17 13:02:36.292533)（1 行） |
| 4 | 窗口1 | 事务超时 5 s（会话级） | `SET ob_trx_timeout = 5000000;` | OK, rowcount=0 |
| 5 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 6 | 窗口1 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 4;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 7 | 窗口3（监控） |  | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501206, 1046229, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:36.299015)（1 行） |
| 8 | — | （T1 空闲，超过 5 s 事务超时） | 等待约 7 s | |
| 9 | 窗口3（监控） | 超时后 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501206, 1046229, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:36.299015)（1 行） |
| 10 | 窗口2 | 锁等待 1 s（只对显式事务生效） | `SET ob_trx_lock_timeout = 1000000;` | OK, rowcount=0 |
| 11 | 窗口2 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 12 | 窗口2 | 立即成功 → 行锁已随超时释放；1 s 后 1205 → 仍被持有 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 100 WHERE s_suppkey = 4;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 13 | 窗口2 |  | `COMMIT;` | OK, rowcount=0 |
| 14 | 窗口1 | 超时后 T1 的下一条语句 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 4;` | **ERROR 4012**: Transaction timeout occurred, please rollback the transaction, set the variable ob_trx_timeout to a larger value and then restart the transaction |
| 15 | 窗口1 | 再写 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 3;` | **ERROR 4012**: Transaction timeout occurred, please rollback the transaction, set the variable ob_trx_timeout to a larger value and then restart the transaction |
| 16 | 窗口1 |  | `COMMIT;` | **ERROR 6002**: Transaction rollbacked |
| 17 | 窗口1 | 之后的新语句 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 4;` | s_acctbal = 4741.08 |
| 18 | 窗口3（监控） |  | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (3, 4) ORDER BY s_suppkey;` | [s_suppkey, s_acctbal] (3, 4192.40) (4, 4741.08)（2 行） |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
