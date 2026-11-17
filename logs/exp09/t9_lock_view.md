# t9_lock_view · T9 观察加锁信息：GV$OB_LOCKS 在持锁、等待、提交三个时刻

- 目的：T1 更新供应商 3 并持有；T2 更新同一行被阻塞；T1 提交后 T2 获得锁；T2 提交。mon（test 租户）在每个时刻查 GV$OB_LOCKS，并用 GV$OB_TRANSACTION_SCHEDULERS 把 trans_id 对应到会话、用 DBA_OB_TABLE_LOCATIONS 把 ID1 对应到表。
- 运行：13:02:51.276 ～ 13:02:55.011（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501232
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t9_lock_view_session1.sql`、`sql/exp09/t9_lock_view_session2.sql`、`sql/exp09/t9_lock_view_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501233 | 3221501234 | root@% | 1 | READ-COMMITTED | 事务 T1（持锁） |
| s2 | 窗口2 | 3221501235 | 3221501236 | root@% | 1 | READ-COMMITTED | 事务 T2（等待） |
| mon | 窗口3（监控） | 3221501237 | 3221501238 | root@% | 1 | READ-COMMITTED | 监控（test 租户，自动提交） |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:02:51.739 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:51.737515 | 13:02:51.740770 | [conn_id, ac, iso, srv_now] (3221501233, 1, READ-COMMITTED, 2026-11-17 13:02:51.738595)（1 行） | 0.001 s  |  |  |
| 2 | 13:02:51.743 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:51.741848 | 13:02:51.743998 | [conn_id, ac, iso, srv_now] (3221501235, 1, READ-COMMITTED, 2026-11-17 13:02:51.742924)（1 行） | 0.001 s  |  |  |
| 3 | 13:02:51.746 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:51.745069 | 13:02:51.747245 | [conn_id, ac, iso, srv_now] (3221501237, 1, READ-COMMITTED, 2026-11-17 13:02:51.746157)（1 行） | 0.001 s  |  |  |
| 4 | 13:02:51.750 | s1 | 持锁方调大语句超时 | `SET ob_query_timeout = 120000000` | 13:02:51.748316 | 13:02:51.750624 | OK, rowcount=0 | 0.001 s  |  |  |
| 5 | 13:02:51.754 | s2 | 等待方：60 s 内不会超时 | `SET ob_query_timeout = 60000000` | 13:02:51.751705 | 13:02:51.753869 | OK, rowcount=0 | 0.001 s  |  |  |
| 6 | 13:02:51.757 | mon | ① 实验前：无锁 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2` | 13:02:51.756024 | 13:02:51.784117 | Empty set（列：trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block） | 0.027 s  |  |  |
| 7 | 13:02:51.787 | mon | e09_supplier 的 tablet_id | `SELECT table_name, table_id, tablet_id FROM oceanbase.DBA_OB_TABLE_LOCATIONS WHERE database_name = DATABASE() AND table_name = 'e09_supplier'` | 13:02:51.785186 | 13:02:51.805754 | [table_name, table_id, tablet_id] (e09_supplier, 500175, 200087)（1 行） | 0.019 s  |  |  |
| 8 | 13:02:51.808 | s1 |  | `START TRANSACTION` | 13:02:51.806831 | 13:02:51.808980 | OK, rowcount=0 | 0.001 s  |  |  |
| 9 | 13:02:51.812 | s1 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 3` | 13:02:51.810055 | 13:02:51.812273 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.001 s  | 影响 1 行 | ✔ |
| 10 | 13:02:51.815 | mon | ② T1 持锁 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2` | 13:02:51.813355 | 13:02:51.863175 | [trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block] (1046297, TM, 200087, NULL, RX, NONE, 49800, 0, 0) (1046297, TR, 200087, 1046297-{"INT":3}, X, NONE, 44077, 0, 0) (1046297, TX, 1046297, NULL, X, NONE, 45407, 0, 0)（3 行） | 0.049 s  |  |  |
| 11 | 13:02:51.867 | mon | trans_id ↔ 会话 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501233, 3221501235) ORDER BY session_id` | 13:02:51.864250 | 13:02:51.869722 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501233, 1046297, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:51.807903)（1 行） | 0.004 s  |  |  |
| 12 | 13:02:51.873 | s2 |  | `START TRANSACTION` | 13:02:51.870833 | 13:02:51.872982 | OK, rowcount=0 | 0.001 s  |  |  |
| 13 | 13:02:51.875 | s2 | T2 请求同一行：阻塞 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 3` | （见返回行） |  | ⏳ 已发出，等待中 |  |  |  |
| 13… | 13:02:54.888 | s2 |  | （主线程探测） | 13:02:54.888803 |  | 仍阻塞：已等 3 s |  |  |  |
| 14 | 13:02:54.892 | mon | ③ T2 等待中（全部） | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2` | 13:02:54.889876 | 13:02:54.907128 | [trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block] (1046297, TM, 200087, NULL, RX, NONE, 3093392, 3, 0) (1046297, TR, 200087, 1046297-{"INT":3}, X, NONE, 3090515, 3, 0) (1046297, TX, 1046297, NULL, X, NONE, 3091483, 3, 0) (1046298, TR, 200087, 1046297-{"INT":3}, NONE, X, 3023883, 3, 1) (1046298, TX, 1046297, NULL, NONE, X, 3024114, 3, 1)（5 行） | 0.015 s  |  |  |
| 15 | 13:02:54.910 | mon | ③ 任务卡给出的阻塞现场查询 | `SELECT tenant_id, trans_id, type, id1, id2, lmode, request, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS WHERE block = 1 ORDER BY trans_id` | 13:02:54.908202 | 13:02:54.912510 | [tenant_id, trans_id, type, id1, id2, lmode, request, ctime_s, block] (1002, 1046298, TR, 200087, 1046297-{"INT":3}, NONE, X, 3, 1) (1002, 1046298, TX, 1046297, NULL, NONE, X, 3, 1)（2 行） | 0.003 s  |  |  |
| 16 | 13:02:54.916 | mon |  | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501233, 3221501235) ORDER BY session_id` | 13:02:54.914662 | 13:02:54.920072 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501233, 1046297, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:51.807903) (3221501235, 1046298, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:51.871908)（2 行） | 0.004 s  |  |  |
| 17 | 13:02:54.923 | s1 | T1 提交，释放锁 | `COMMIT` | 13:02:54.921148 | 13:02:54.931049 | OK, rowcount=0 | 0.009 s  |  |  |
| 13↩ | 13:02:54.925 | s2 | T2 请求同一行：阻塞 | 步骤 13 返回 | 13:02:51.874059 | 13:02:54.925465 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 阻塞 3.049 s（服务端 3.051406 s） |  |  |
| 18 | 13:02:54.933 | s2 |  | 等待本会话挂起的语句返回 | 13:02:54.933211 |  |  |  |  |  |
| 19 | 13:02:54.936 | mon | ④ T1 提交后：T2 持锁 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2` | 13:02:54.934286 | 13:02:54.944009 | [trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block] (1046298, TM, 200087, NULL, RX, NONE, 18645, 0, 0) (1046298, TR, 200087, 1046298-{"INT":3}, X, NONE, 3061564, 3, 0) (1046298, TX, 1046298, NULL, X, NONE, 3062708, 3, 0)（3 行） | 0.008 s  |  |  |
| 20 | 13:02:54.946 | s2 |  | `COMMIT` | 13:02:54.945084 | 13:02:54.954932 | OK, rowcount=0 | 0.008 s  |  |  |
| 21 | 13:02:54.957 | mon | ⑤ 全部提交：锁消失 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2` | 13:02:54.956012 | 13:02:54.966927 | Empty set（列：trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block） | 0.010 s  |  |  |
| 22 | 13:02:54.971 | mon |  | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 3` | 13:02:54.969068 | 13:02:54.971232 | s_acctbal = 4195.40 | 0.001 s  | = 4195.40 | ✔ |

## 自动小结

- 预期核对：2 ✔ / 0 ✘
- 步骤 13（s2）阻塞 3.049 s，服务端 3.051406 s，结果：OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0）
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=1

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501233, 1, READ-COMMITTED, 2026-11-17 13:02:51.738595)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501235, 1, READ-COMMITTED, 2026-11-17 13:02:51.742924)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501237, 1, READ-COMMITTED, 2026-11-17 13:02:51.746157)（1 行） |
| 4 | 窗口1 | 持锁方调大语句超时 | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 5 | 窗口2 | 等待方：60 s 内不会超时 | `SET ob_query_timeout = 60000000;` | OK, rowcount=0 |
| 6 | 窗口3（监控） | ① 实验前：无锁 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;` | Empty set（列：trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block） |
| 7 | 窗口3（监控） | e09_supplier 的 tablet_id | `SELECT table_name, table_id, tablet_id FROM oceanbase.DBA_OB_TABLE_LOCATIONS WHERE database_name = DATABASE() AND table_name = 'e09_supplier';` | [table_name, table_id, tablet_id] (e09_supplier, 500175, 200087)（1 行） |
| 8 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 9 | 窗口1 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 3;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 10 | 窗口3（监控） | ② T1 持锁 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;` | [trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block] (1046297, TM, 200087, NULL, RX, NONE, 49800, 0, 0) (1046297, TR, 200087, 1046297-{"INT":3}, X, NONE, 44077, 0, 0) (1046297, TX, 1046297, NULL, X, NONE, 45407, 0, 0)（3 行） |
| 11 | 窗口3（监控） | trans_id ↔ 会话 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501233, 1046297, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:51.807903)（1 行） |
| 12 | 窗口2 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 13 | 窗口2 | T2 请求同一行：阻塞 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 3;` | **光标停住（阻塞）**；3.0 s 后返回：OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 14 | 窗口3（监控） | ③ T2 等待中（全部） | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;` | [trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block] (1046297, TM, 200087, NULL, RX, NONE, 3093392, 3, 0) (1046297, TR, 200087, 1046297-{"INT":3}, X, NONE, 3090515, 3, 0) (1046297, TX, 1046297, NULL, X, NONE, 3091483, 3, 0) …共 5 行 |
| 15 | 窗口3（监控） | ③ 任务卡给出的阻塞现场查询 | `SELECT tenant_id, trans_id, type, id1, id2, lmode, request, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS WHERE block = 1 ORDER BY trans_id;` | [tenant_id, trans_id, type, id1, id2, lmode, request, ctime_s, block] (1002, 1046298, TR, 200087, 1046297-{"INT":3}, NONE, X, 3, 1) (1002, 1046298, TX, 1046297, NULL, NONE, X, 3, 1)（2 行） |
| 16 | 窗口3（监控） |  | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501233, 1046297, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:51.807903) (3221501235, 1046298, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:51.871908)（2 行） |
| 17 | 窗口1 | T1 提交，释放锁 | `COMMIT;` | OK, rowcount=0 |
| 18 | 窗口2 |  | 等该窗口被阻塞的语句返回 | |
| 19 | 窗口3（监控） | ④ T1 提交后：T2 持锁 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;` | [trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block] (1046298, TM, 200087, NULL, RX, NONE, 18645, 0, 0) (1046298, TR, 200087, 1046298-{"INT":3}, X, NONE, 3061564, 3, 0) (1046298, TX, 1046298, NULL, X, NONE, 3062708, 3, 0)（3 行） |
| 20 | 窗口2 |  | `COMMIT;` | OK, rowcount=0 |
| 21 | 窗口3（监控） | ⑤ 全部提交：锁消失 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;` | Empty set（列：trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block） |
| 22 | 窗口3（监控） |  | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 3;` | s_acctbal = 4195.40 |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
