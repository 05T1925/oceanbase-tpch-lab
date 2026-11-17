# t11_lockwait_autocommit · T11 追加探针：ob_trx_lock_timeout 对自动提交语句与显式事务中的语句是否都生效

- 目的：t6_stmt_timeout 中发现：设了 ob_trx_lock_timeout = 1 s 的自动提交 UPDATE 等了 3 s 直到持锁方提交才返回。本探针固定持锁方，等待方先后用 ①自动提交单条 UPDATE、②显式事务中的 UPDATE，两次都设 ob_trx_lock_timeout = 2 s，语句超时 8 s；比较返回时刻与错误码。
- 运行：13:03:37.130 ～ 13:03:47.768（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501346
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t11_lockwait_autocommit_session1.sql`、`sql/exp09/t11_lockwait_autocommit_session2.sql`、`sql/exp09/t11_lockwait_autocommit_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501347 | 3221501348 | root@% | 1 | READ-COMMITTED | 事务 T1（持锁，全程不提交） |
| s2 | 窗口2 | 3221501349 | 3221501350 | root@% | 1 | READ-COMMITTED | 等待方 |
| mon | 窗口3（监控） | 3221501351 | 3221501352 | root@% | 1 | READ-COMMITTED | 监控：SQL 审计 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:03:37.764 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:37.762786 | 13:03:37.764966 | [conn_id, ac, iso, srv_now] (3221501347, 1, READ-COMMITTED, 2026-11-17 13:03:37.763868)（1 行） | 0.001 s  |  |  |
| 2 | 13:03:37.768 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:37.767143 | 13:03:37.769350 | [conn_id, ac, iso, srv_now] (3221501349, 1, READ-COMMITTED, 2026-11-17 13:03:37.768268)（1 行） | 0.001 s  |  |  |
| 3 | 13:03:37.772 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:37.770432 | 13:03:37.773712 | [conn_id, ac, iso, srv_now] (3221501351, 1, READ-COMMITTED, 2026-11-17 13:03:37.772598)（1 行） | 0.001 s  |  |  |
| 4 | 13:03:37.776 | s1 |  | `SET ob_query_timeout = 120000000` | 13:03:37.774816 | 13:03:37.776970 | OK, rowcount=0 | 0.001 s  |  |  |
| 5 | 13:03:37.779 | s2 |  | `SET ob_query_timeout = 8000000` | 13:03:37.778058 | 13:03:37.781313 | OK, rowcount=0 | 0.001 s  |  |  |
| 6 | 13:03:37.783 | s2 |  | `SET ob_trx_lock_timeout = 2000000` | 13:03:37.782395 | 13:03:37.784536 | OK, rowcount=0 | 0.001 s  |  |  |
| 7 | 13:03:37.787 | s2 |  | `SELECT @@autocommit AS ac, @@ob_query_timeout AS qt, @@ob_trx_lock_timeout AS lock_t` | 13:03:37.785627 | 13:03:37.788872 | [ac, qt, lock_t] (1, 8000000, 2000000)（1 行） | 0.001 s  |  |  |
| 8 | 13:03:37.791 | s1 |  | `START TRANSACTION` | 13:03:37.789955 | 13:03:37.793204 | OK, rowcount=0 | 0.001 s  |  |  |
| 9 | 13:03:37.795 | s1 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1` | 13:03:37.794286 | 13:03:37.796490 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.001 s  | 影响 1 行 | ✔ |
| 10 | 13:03:37.799 | s2 | ① 自动提交单条语句：2 s 后 1205？还是等到 8 s 语句超时？ | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1` | 13:03:37.798672 | 13:03:45.703865 | **ERROR 1205**: Lock wait timeout exceeded; try restarting transaction | 7.904 s （在 10 s 探测窗口内返回） |  |  |
| 11 | 13:03:45.706 | s2 | ② 显式事务 | `START TRANSACTION` | 13:03:45.706025 | 13:03:45.708172 | OK, rowcount=0 | 0.001 s  |  |  |
| 12 | 13:03:45.709 | s2 | ② 显式事务中的同一语句 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1` | 13:03:45.709240 | 13:03:47.726056 | **ERROR 1205**: Lock wait timeout exceeded; try restarting transaction | 2.015 s （在 10 s 探测窗口内返回） |  |  |
| 13 | 13:03:47.727 | s2 |  | `ROLLBACK` | 13:03:47.727137 | 13:03:47.730394 | OK, rowcount=0 | 0.002 s  |  |  |
| 14 | 13:03:47.731 | mon |  | `SELECT sid, ret_code, ROUND(elapsed_time/1000000, 6) AS elapsed_s, retry_cnt, SUBSTR(query_sql, 1, 70) AS q FROM oceanbase.GV$OB_SQL_AUDIT WHERE sid = 3221501349 AND query_sql LIKE 'UPDATE%' ORDER BY request_time` | 13:03:47.731471 | 13:03:47.735823 | [sid, ret_code, elapsed_s, retry_cnt, q] (3221501349, -6003, 7.903466, 12, UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1) (3221501349, -6003, 2.014224, 3, UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1)（2 行） | 0.004 s  |  |  |
| 15 | 13:03:47.737 | s1 |  | `ROLLBACK` | 13:03:47.737997 | 13:03:47.740166 | OK, rowcount=0 | 0.001 s  |  |  |

## 自动小结

- 预期核对：1 ✔ / 0 ✘
- 步骤 10（s2）阻塞 7.904 s，服务端 7.905193 s，结果：**ERROR 1205**: Lock wait timeout exceeded; try restarting transaction
- 步骤 12（s2）阻塞 2.015 s，服务端 2.016816 s，结果：**ERROR 1205**: Lock wait timeout exceeded; try restarting transaction
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501347, 1, READ-COMMITTED, 2026-11-17 13:03:37.763868)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501349, 1, READ-COMMITTED, 2026-11-17 13:03:37.768268)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501351, 1, READ-COMMITTED, 2026-11-17 13:03:37.772598)（1 行） |
| 4 | 窗口1 |  | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 5 | 窗口2 |  | `SET ob_query_timeout = 8000000;` | OK, rowcount=0 |
| 6 | 窗口2 |  | `SET ob_trx_lock_timeout = 2000000;` | OK, rowcount=0 |
| 7 | 窗口2 |  | `SELECT @@autocommit AS ac, @@ob_query_timeout AS qt, @@ob_trx_lock_timeout AS lock_t;` | [ac, qt, lock_t] (1, 8000000, 2000000)（1 行） |
| 8 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 9 | 窗口1 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 10 | 窗口2 | ① 自动提交单条语句：2 s 后 1205？还是等到 8 s 语句超时？ | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1;` | **光标停住（阻塞）**；7.9 s 后返回：**ERROR 1205**: Lock wait timeout exceeded; try restarting transaction |
| 11 | 窗口2 | ② 显式事务 | `START TRANSACTION;` | OK, rowcount=0 |
| 12 | 窗口2 | ② 显式事务中的同一语句 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1;` | **光标停住（阻塞）**；2.0 s 后返回：**ERROR 1205**: Lock wait timeout exceeded; try restarting transaction |
| 13 | 窗口2 |  | `ROLLBACK;` | OK, rowcount=0 |
| 14 | 窗口3（监控） |  | `SELECT sid, ret_code, ROUND(elapsed_time/1000000, 6) AS elapsed_s, retry_cnt, SUBSTR(query_sql,1,70) q FROM oceanbase.GV$OB_SQL_AUDIT WHERE sid = <窗口2 ID> AND query_sql LIKE 'UPDATE%' ORDER BY request_time;` | [sid, ret_code, elapsed_s, retry_cnt, q] (3221501349, -6003, 7.903466, 12, UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1) (3221501349, -6003, 2.014224, 3, UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1)（2 行） |
| 15 | 窗口1 |  | `ROLLBACK;` | OK, rowcount=0 |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
