# t11_lockwait_3s · T11 锁等待超时：ob_trx_lock_timeout = 3 s

- 目的：T1 更新供应商 1 并持有；T2 先改供应商 2（自己的修改），再请求供应商 1。等待前后各取 NOW(6)；超时后检查 T2 自己的修改是否还在、事务是否存活、能否提交。等待方设 ob_trx_lock_timeout = 3 s（语句超时仍 10 s）。
- 运行：13:03:13.336 ～ 13:03:17.163（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501291
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t11_lockwait_3s_session1.sql`、`sql/exp09/t11_lockwait_3s_session2.sql`、`sql/exp09/t11_lockwait_3s_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501292 | 3221501293 | root@% | 1 | READ-COMMITTED | 事务 T1（持锁） |
| s2 | 窗口2 | 3221501294 | 3221501295 | root@% | 1 | READ-COMMITTED | 事务 T2（等锁） |
| mon | 窗口3（监控） | 3221501296 | 3221501297 | root@% | 1 | READ-COMMITTED | 监控：SQL 审计与事务表 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:03:14.002 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:14.002153 | 13:03:14.005437 | [conn_id, ac, iso, srv_now] (3221501292, 1, READ-COMMITTED, 2026-11-17 13:03:14.003230)（1 行） | 0.002 s  |  |  |
| 2 | 13:03:14.007 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:14.006519 | 13:03:14.009806 | [conn_id, ac, iso, srv_now] (3221501294, 1, READ-COMMITTED, 2026-11-17 13:03:14.008700)（1 行） | 0.002 s  |  |  |
| 3 | 13:03:14.012 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:14.012001 | 13:03:14.015273 | [conn_id, ac, iso, srv_now] (3221501296, 1, READ-COMMITTED, 2026-11-17 13:03:14.013082)（1 行） | 0.002 s  |  |  |
| 4 | 13:03:14.016 | s1 | 持锁方调大语句超时（预探结论 5） | `SET ob_query_timeout = 120000000` | 13:03:14.016339 | 13:03:14.019594 | OK, rowcount=0 | 0.002 s  |  |  |
| 5 | 13:03:14.021 | s2 |  | `SET ob_trx_lock_timeout = 3000000` | 13:03:14.021795 | 13:03:14.024112 | OK, rowcount=0 | 0.002 s  |  |  |
| 6 | 13:03:14.027 | s2 | 等待方的三个超时参数 | `SELECT @@ob_query_timeout AS qt, @@ob_trx_lock_timeout AS lock_t, @@ob_trx_timeout AS trx_t` | 13:03:14.026296 | 13:03:14.030711 | [qt, lock_t, trx_t] (10000000, 3000000, 86400000000)（1 行） | 0.002 s  |  |  |
| 7 | 13:03:14.033 | s1 |  | `START TRANSACTION` | 13:03:14.032926 | 13:03:14.036252 | OK, rowcount=0 | 0.001 s  |  |  |
| 8 | 13:03:14.038 | s1 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1` | 13:03:14.037339 | 13:03:14.040659 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.002 s  | 影响 1 行 | ✔ |
| 9 | 13:03:14.043 | s2 |  | `START TRANSACTION` | 13:03:14.042829 | 13:03:14.046155 | OK, rowcount=0 | 0.001 s  |  |  |
| 10 | 13:03:14.048 | s2 | T2 自己的修改 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 2` | 13:03:14.047210 | 13:03:14.054989 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.005 s  | 影响 1 行 | ✔ |
| 11 | 13:03:14.057 | mon | 等待前 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501292, 3221501294) ORDER BY session_id` | 13:03:14.057170 | 13:03:14.063783 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501292, 1046408, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:14.034047) (3221501294, 1046409, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:14.043946)（2 行） | 0.006 s  |  |  |
| 12 | 13:03:14.066 | s2 | 等待前 NOW(6) | `SELECT NOW(6) AS before_wait` | 13:03:14.065955 | 13:03:14.070323 | before_wait = 2026-11-17 13:03:14.068141 | 0.002 s  |  |  |
| 13 | 13:03:14.071 | s2 | 请求 T1 持有的行 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1` | 13:03:14.071410 | 13:03:17.076735 | **ERROR 1205**: Lock wait timeout exceeded; try restarting transaction | 3.004 s （在 6 s 探测窗口内返回） | 报错 1205 | ✔ |
| 14 | 13:03:17.078 | s2 | 等待后 NOW(6) | `SELECT NOW(6) AS after_wait` | 13:03:17.077838 | 13:03:17.079986 | after_wait = 2026-11-17 13:03:17.078910 | 0.001 s  |  |  |
| 15 | 13:03:17.081 | s2 | T2 的修改（2 号 4034.68）还在；1 号仍是已提交原值 | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey` | 13:03:17.081069 | 13:03:17.083223 | [s_suppkey, s_acctbal] (1, 5755.94) (2, 4034.68)（2 行） | 0.001 s  |  |  |
| 16 | 13:03:17.084 | mon | T2 的 tx_id 不变 → 事务存活 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501292, 3221501294) ORDER BY session_id` | 13:03:17.084297 | 13:03:17.089676 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501292, 1046408, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:14.034047) (3221501294, 1046409, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:14.043946)（2 行） | 0.004 s  |  |  |
| 17 | 13:03:17.091 | mon | 服务端 SQL 审计：被拒语句的耗时与内部错误码 | `SELECT sid, ret_code, ROUND(elapsed_time/1000000, 6) AS elapsed_s, ROUND(execute_time/1000000, 6) AS exec_s, retry_cnt, SUBSTR(query_sql, 1, 70) AS q FROM oceanbase.GV$OB_SQL_AUDIT WHERE sid = 3221501294 AND query_sql LIKE 'UPDATE%' ORDER BY request_time DESC LIMIT 2` | 13:03:17.090752 | 13:03:17.097218 | [sid, ret_code, elapsed_s, exec_s, retry_cnt, q] (3221501294, -6003, 3.002730, 0.003586, 3, UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1) (3221501294, 0, 0.000584, 0.000463, 0, UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 2)（2 行） | 0.005 s  |  |  |
| 18 | 13:03:17.098 | s2 | T2 正常提交 | `COMMIT` | 13:03:17.098295 | 13:03:17.115596 | OK, rowcount=0 | 0.016 s  | 成功 | ✔ |
| 19 | 13:03:17.116 | s1 |  | `COMMIT` | 13:03:17.116672 | 13:03:17.126378 | OK, rowcount=0 | 0.009 s  | 成功 | ✔ |
| 20 | 13:03:17.127 | mon | 最终：1 号 5756.94（T1 +1）、2 号 4034.68（T2 +2） | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey` | 13:03:17.127484 | 13:03:17.129646 | [s_suppkey, s_acctbal] (1, 5756.94) (2, 4034.68)（2 行） | 0.001 s  |  |  |

## 自动小结

- 预期核对：5 ✔ / 0 ✘
- 步骤 13（s2）阻塞 3.004 s，服务端 3.005325 s，结果：**ERROR 1205**: Lock wait timeout exceeded; try restarting transaction
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=2

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501292, 1, READ-COMMITTED, 2026-11-17 13:03:14.003230)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501294, 1, READ-COMMITTED, 2026-11-17 13:03:14.008700)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501296, 1, READ-COMMITTED, 2026-11-17 13:03:14.013082)（1 行） |
| 4 | 窗口1 | 持锁方调大语句超时（预探结论 5） | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 5 | 窗口2 |  | `SET ob_trx_lock_timeout = 3000000;` | OK, rowcount=0 |
| 6 | 窗口2 | 等待方的三个超时参数 | `SELECT @@ob_query_timeout AS qt, @@ob_trx_lock_timeout AS lock_t, @@ob_trx_timeout AS trx_t;` | [qt, lock_t, trx_t] (10000000, 3000000, 86400000000)（1 行） |
| 7 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 8 | 窗口1 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 9 | 窗口2 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 10 | 窗口2 | T2 自己的修改 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 2;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 11 | 窗口3（监控） | 等待前 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501292, 1046408, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:14.034047) (3221501294, 1046409, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:14.043946)（2 行） |
| 12 | 窗口2 | 等待前 NOW(6) | `SELECT NOW(6) AS before_wait;` | before_wait = 2026-11-17 13:03:14.068141 |
| 13 | 窗口2 | 请求 T1 持有的行 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1;` | **光标停住（阻塞）**；3.0 s 后返回：**ERROR 1205**: Lock wait timeout exceeded; try restarting transaction |
| 14 | 窗口2 | 等待后 NOW(6) | `SELECT NOW(6) AS after_wait;` | after_wait = 2026-11-17 13:03:17.078910 |
| 15 | 窗口2 | T2 的修改（2 号 4034.68）还在；1 号仍是已提交原值 | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;` | [s_suppkey, s_acctbal] (1, 5755.94) (2, 4034.68)（2 行） |
| 16 | 窗口3（监控） | T2 的 tx_id 不变 → 事务存活 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501292, 1046408, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:14.034047) (3221501294, 1046409, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:14.043946)（2 行） |
| 17 | 窗口3（监控） | 服务端 SQL 审计：被拒语句的耗时与内部错误码 | `SELECT sid, ret_code, ROUND(elapsed_time/1000000, 6) AS elapsed_s, retry_cnt, SUBSTR(query_sql,1,70) q FROM oceanbase.GV$OB_SQL_AUDIT WHERE sid = <窗口2 ID> AND query_sql LIKE 'UPDATE%' ORDER BY request_time DESC LIMIT 2;` | [sid, ret_code, elapsed_s, exec_s, retry_cnt, q] (3221501294, -6003, 3.002730, 0.003586, 3, UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1) (3221501294, 0, 0.000584, 0.000463, 0, UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 2)（2 行） |
| 18 | 窗口2 | T2 正常提交 | `COMMIT;` | OK, rowcount=0 |
| 19 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 20 | 窗口3（监控） | 最终：1 号 5756.94（T1 +1）、2 号 4034.68（T2 +2） | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;` | [s_suppkey, s_acctbal] (1, 5756.94) (2, 4034.68)（2 行） |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
