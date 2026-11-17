# t11_lockwait_qt5 · T11 锁等待超时：ob_trx_lock_timeout = -1、语句超时改为 5 s

- 目的：T1 更新供应商 1 并持有；T2 先改供应商 2（自己的修改），再请求供应商 1。等待前后各取 NOW(6)；超时后检查 T2 自己的修改是否还在、事务是否存活、能否提交。等待方只把语句超时改为 5 s：看锁等待被语句超时截断时报 1205 还是 4012。
- 运行：13:03:17.178 ～ 13:03:22.794（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501298
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t11_lockwait_qt5_session1.sql`、`sql/exp09/t11_lockwait_qt5_session2.sql`、`sql/exp09/t11_lockwait_qt5_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501299 | 3221501300 | root@% | 1 | READ-COMMITTED | 事务 T1（持锁） |
| s2 | 窗口2 | 3221501301 | 3221501302 | root@% | 1 | READ-COMMITTED | 事务 T2（等锁） |
| mon | 窗口3（监控） | 3221501303 | 3221501304 | root@% | 1 | READ-COMMITTED | 监控：SQL 审计与事务表 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:03:17.705 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:17.705261 | 13:03:17.707424 | [conn_id, ac, iso, srv_now] (3221501299, 1, READ-COMMITTED, 2026-11-17 13:03:17.706340)（1 行） | 0.001 s  |  |  |
| 2 | 13:03:17.709 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:17.708497 | 13:03:17.711732 | [conn_id, ac, iso, srv_now] (3221501301, 1, READ-COMMITTED, 2026-11-17 13:03:17.710653)（1 行） | 0.001 s  |  |  |
| 3 | 13:03:17.712 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:17.712844 | 13:03:17.715023 | [conn_id, ac, iso, srv_now] (3221501303, 1, READ-COMMITTED, 2026-11-17 13:03:17.713940)（1 行） | 0.001 s  |  |  |
| 4 | 13:03:17.715 | s1 | 持锁方调大语句超时（预探结论 5） | `SET ob_query_timeout = 120000000` | 13:03:17.716096 | 13:03:17.719325 | OK, rowcount=0 | 0.002 s  |  |  |
| 5 | 13:03:17.720 | s2 |  | `SET ob_query_timeout = 5000000` | 13:03:17.720405 | 13:03:17.722543 | OK, rowcount=0 | 0.001 s  |  |  |
| 6 | 13:03:17.723 | s2 | 等待方的三个超时参数 | `SELECT @@ob_query_timeout AS qt, @@ob_trx_lock_timeout AS lock_t, @@ob_trx_timeout AS trx_t` | 13:03:17.723646 | 13:03:17.726950 | [qt, lock_t, trx_t] (5000000, -1, 86400000000)（1 行） | 0.002 s  |  |  |
| 7 | 13:03:17.728 | s1 |  | `START TRANSACTION` | 13:03:17.728058 | 13:03:17.731340 | OK, rowcount=0 | 0.002 s  |  |  |
| 8 | 13:03:17.732 | s1 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1` | 13:03:17.732450 | 13:03:17.734620 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.001 s  | 影响 1 行 | ✔ |
| 9 | 13:03:17.736 | s2 |  | `START TRANSACTION` | 13:03:17.735699 | 13:03:17.738975 | OK, rowcount=0 | 0.001 s  |  |  |
| 10 | 13:03:17.740 | s2 | T2 自己的修改 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 2` | 13:03:17.740090 | 13:03:17.742242 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.001 s  | 影响 1 行 | ✔ |
| 11 | 13:03:17.744 | mon | 等待前 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501299, 3221501301) ORDER BY session_id` | 13:03:17.744412 | 13:03:17.749875 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501299, 1046428, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:17.730233) (3221501301, 1046429, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:17.737886)（2 行） | 0.004 s  |  |  |
| 12 | 13:03:17.750 | s2 | 等待前 NOW(6) | `SELECT NOW(6) AS before_wait` | 13:03:17.750967 | 13:03:17.753129 | before_wait = 2026-11-17 13:03:17.752049 | 0.001 s  |  |  |
| 13 | 13:03:17.754 | s2 | 请求 T1 持有的行 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1` | 13:03:17.754201 | 13:03:22.666739 | **ERROR 1205**: Lock wait timeout exceeded; try restarting transaction | 4.913 s （在 8 s 探测窗口内返回） | 报错 1205 | ✔ |
| 14 | 13:03:22.670 | s2 | 等待后 NOW(6) | `SELECT NOW(6) AS after_wait` | 13:03:22.667838 | 13:03:22.669988 | after_wait = 2026-11-17 13:03:22.668908 | 0.001 s  |  |  |
| 15 | 13:03:22.674 | s2 | T2 的修改（2 号 4034.68）还在；1 号仍是已提交原值 | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey` | 13:03:22.671111 | 13:03:22.676575 | [s_suppkey, s_acctbal] (1, 5755.94) (2, 4034.68)（2 行） | 0.003 s  |  |  |
| 16 | 13:03:22.679 | mon | T2 的 tx_id 不变 → 事务存活 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501299, 3221501301) ORDER BY session_id` | 13:03:22.677718 | 13:03:22.685334 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501299, 1046428, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:17.730233) (3221501301, 1046429, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:17.737886)（2 行） | 0.007 s  |  |  |
| 17 | 13:03:22.688 | mon | 服务端 SQL 审计：被拒语句的耗时与内部错误码 | `SELECT sid, ret_code, ROUND(elapsed_time/1000000, 6) AS elapsed_s, ROUND(execute_time/1000000, 6) AS exec_s, retry_cnt, SUBSTR(query_sql, 1, 70) AS q FROM oceanbase.GV$OB_SQL_AUDIT WHERE sid = 3221501301 AND query_sql LIKE 'UPDATE%' ORDER BY request_time DESC LIMIT 2` | 13:03:22.686413 | 13:03:22.691788 | [sid, ret_code, elapsed_s, exec_s, retry_cnt, q] (3221501301, -6003, 4.909151, 0.007321, 3, UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1) (3221501301, 0, 0.000370, 0.000263, 0, UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 2)（2 行） | 0.004 s  |  |  |
| 18 | 13:03:22.695 | s2 | T2 正常提交 | `COMMIT` | 13:03:22.693944 | 13:03:22.711315 | OK, rowcount=0 | 0.017 s  | 成功 | ✔ |
| 19 | 13:03:22.715 | s1 |  | `COMMIT` | 13:03:22.712400 | 13:03:22.725429 | OK, rowcount=0 | 0.012 s  | 成功 | ✔ |
| 20 | 13:03:22.729 | mon | 最终：1 号 5756.94（T1 +1）、2 号 4034.68（T2 +2） | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey` | 13:03:22.726550 | 13:03:22.729858 | [s_suppkey, s_acctbal] (1, 5756.94) (2, 4034.68)（2 行） | 0.001 s  |  |  |

## 自动小结

- 预期核对：5 ✔ / 0 ✘
- 步骤 13（s2）阻塞 4.913 s，服务端 4.912538 s，结果：**ERROR 1205**: Lock wait timeout exceeded; try restarting transaction
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=2

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501299, 1, READ-COMMITTED, 2026-11-17 13:03:17.706340)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501301, 1, READ-COMMITTED, 2026-11-17 13:03:17.710653)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501303, 1, READ-COMMITTED, 2026-11-17 13:03:17.713940)（1 行） |
| 4 | 窗口1 | 持锁方调大语句超时（预探结论 5） | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 5 | 窗口2 |  | `SET ob_query_timeout = 5000000;` | OK, rowcount=0 |
| 6 | 窗口2 | 等待方的三个超时参数 | `SELECT @@ob_query_timeout AS qt, @@ob_trx_lock_timeout AS lock_t, @@ob_trx_timeout AS trx_t;` | [qt, lock_t, trx_t] (5000000, -1, 86400000000)（1 行） |
| 7 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 8 | 窗口1 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 9 | 窗口2 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 10 | 窗口2 | T2 自己的修改 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 2;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 11 | 窗口3（监控） | 等待前 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501299, 1046428, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:17.730233) (3221501301, 1046429, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:17.737886)（2 行） |
| 12 | 窗口2 | 等待前 NOW(6) | `SELECT NOW(6) AS before_wait;` | before_wait = 2026-11-17 13:03:17.752049 |
| 13 | 窗口2 | 请求 T1 持有的行 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1;` | **光标停住（阻塞）**；4.9 s 后返回：**ERROR 1205**: Lock wait timeout exceeded; try restarting transaction |
| 14 | 窗口2 | 等待后 NOW(6) | `SELECT NOW(6) AS after_wait;` | after_wait = 2026-11-17 13:03:22.668908 |
| 15 | 窗口2 | T2 的修改（2 号 4034.68）还在；1 号仍是已提交原值 | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;` | [s_suppkey, s_acctbal] (1, 5755.94) (2, 4034.68)（2 行） |
| 16 | 窗口3（监控） | T2 的 tx_id 不变 → 事务存活 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501299, 1046428, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:17.730233) (3221501301, 1046429, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:17.737886)（2 行） |
| 17 | 窗口3（监控） | 服务端 SQL 审计：被拒语句的耗时与内部错误码 | `SELECT sid, ret_code, ROUND(elapsed_time/1000000, 6) AS elapsed_s, retry_cnt, SUBSTR(query_sql,1,70) q FROM oceanbase.GV$OB_SQL_AUDIT WHERE sid = <窗口2 ID> AND query_sql LIKE 'UPDATE%' ORDER BY request_time DESC LIMIT 2;` | [sid, ret_code, elapsed_s, exec_s, retry_cnt, q] (3221501301, -6003, 4.909151, 0.007321, 3, UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1) (3221501301, 0, 0.000370, 0.000263, 0, UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 2)（2 行） |
| 18 | 窗口2 | T2 正常提交 | `COMMIT;` | OK, rowcount=0 |
| 19 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 20 | 窗口3（监控） | 最终：1 号 5756.94（T1 +1）、2 号 4034.68（T2 +2） | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;` | [s_suppkey, s_acctbal] (1, 5756.94) (2, 4034.68)（2 行） |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
