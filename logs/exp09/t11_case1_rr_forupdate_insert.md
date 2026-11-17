# t11_case1_rr_forupdate_insert · T11 选做：指导书 §2.3.1 情况(1)——RR 下 FOR UPDATE 不存在的行后双方插入

- 目的：两个 RR 事务都 `SELECT … WHERE s_suppkey = 2100 FOR UPDATE`（行不存在），再各自插入 2100。InnoDB 在 RR 下会因间隙锁死锁；观察 OB 的表现与锁视图。
- 运行：13:03:33.494 ～ 13:03:37.110（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501339
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t11_case1_rr_forupdate_insert_session1.sql`、`sql/exp09/t11_case1_rr_forupdate_insert_session2.sql`、`sql/exp09/t11_case1_rr_forupdate_insert_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501340 | 3221501341 | root@% | 1 | READ-COMMITTED | RR 事务 T1 |
| s2 | 窗口2 | 3221501342 | 3221501343 | root@% | 1 | READ-COMMITTED | RR 事务 T2 |
| mon | 窗口3（监控） | 3221501344 | 3221501345 | root@% | 1 | READ-COMMITTED | 监控 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:03:33.968 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:33.966510 | 13:03:33.968691 | [conn_id, ac, iso, srv_now] (3221501340, 1, READ-COMMITTED, 2026-11-17 13:03:33.967586)（1 行） | 0.001 s  |  |  |
| 2 | 13:03:33.971 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:33.969759 | 13:03:33.973020 | [conn_id, ac, iso, srv_now] (3221501342, 1, READ-COMMITTED, 2026-11-17 13:03:33.970836)（1 行） | 0.001 s  |  |  |
| 3 | 13:03:33.975 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:33.973020 | 13:03:33.975220 | [conn_id, ac, iso, srv_now] (3221501344, 1, READ-COMMITTED, 2026-11-17 13:03:33.974117)（1 行） | 0.001 s  |  |  |
| 4 | 13:03:33.978 | s1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ` | 13:03:33.976303 | 13:03:33.979555 | OK, rowcount=0 | 0.001 s  |  |  |
| 5 | 13:03:33.981 | s2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ` | 13:03:33.980603 | 13:03:33.982767 | OK, rowcount=0 | 0.001 s  |  |  |
| 6 | 13:03:33.984 | s1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:03:33.983863 | 13:03:33.986034 | [iso, conn_id] (REPEATABLE-READ, 3221501340)（1 行） | 0.001 s  | = REPEATABLE-READ | ✔ |
| 7 | 13:03:33.989 | s2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:03:33.987136 | 13:03:33.990359 | [iso, conn_id] (REPEATABLE-READ, 3221501342)（1 行） | 0.001 s  | = REPEATABLE-READ | ✔ |
| 8 | 13:03:33.993 | s1 |  | `SET ob_query_timeout = 120000000` | 13:03:33.991437 | 13:03:33.994718 | OK, rowcount=0 | 0.001 s  |  |  |
| 9 | 13:03:33.997 | s2 |  | `SET ob_query_timeout = 120000000` | 13:03:33.995806 | 13:03:33.997957 | OK, rowcount=0 | 0.001 s  |  |  |
| 10 | 13:03:34.000 | s1 |  | `START TRANSACTION` | 13:03:33.999030 | 13:03:34.001188 | OK, rowcount=0 | 0.001 s  |  |  |
| 11 | 13:03:34.004 | s2 |  | `START TRANSACTION` | 13:03:34.002330 | 13:03:34.004475 | OK, rowcount=0 | 0.001 s  |  |  |
| 12 | 13:03:34.007 | s1 |  | `SELECT * FROM e09_supplier WHERE s_suppkey = 2100 FOR UPDATE` | 13:03:34.005578 | 13:03:34.007840 | Empty set（列：s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment） | 0.001 s  | 0 行 | ✔ |
| 13 | 13:03:34.010 | s2 | 不阻塞 | `SELECT * FROM e09_supplier WHERE s_suppkey = 2100 FOR UPDATE` | 13:03:34.008912 | 13:03:34.011098 | Empty set（列：s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment） | 0.001 s  | 0 行 | ✔ |
| 14 | 13:03:34.014 | mon | 两次 FOR UPDATE 后锁视图：不存在的行没有锁（无间隙锁） | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2` | 13:03:34.012174 | 13:03:34.020788 | Empty set（列：trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block） | 0.007 s  |  |  |
| 15 | 13:03:34.023 | s1 |  | `INSERT INTO e09_supplier VALUES (2100, 'Supplier#000002100', 'p4 case1', 3, '13-000-000-2100', 0.00, 'T1')` | 13:03:34.021855 | 13:03:34.025096 | OK, rowcount=1 | 0.001 s  | 影响 1 行 | ✔ |
| 16 | 13:03:34.026 | s2 | 同主键：等 T1 | `INSERT INTO e09_supplier VALUES (2100, 'Supplier#000002100', 'p4 case1', 3, '13-000-000-2100', 0.00, 'T2')` | （见返回行） |  | ⏳ 已发出，等待中 |  |  |  |
| 16… | 13:03:37.028 | s2 |  | （主线程探测） | 13:03:37.028906 |  | 仍阻塞：已等 3 s |  |  |  |
| 17 | 13:03:37.031 | mon | T2 等待 T1 新插入的行 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2` | 13:03:37.030001 | 13:03:37.038586 | [trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block] (1046504, TM, 200087, NULL, RX, NONE, 3012962, 3, 0) (1046504, TR, 200087, 1046504-{"INT":2100}, X, NONE, 3009929, 3, 0) (1046504, TX, 1046504, NULL, X, NONE, 3010968, 3, 0) (1046505, TR, 200087, 1046504-{"INT":2100}, NONE, X, 3004240, 3, 1) (1046505, TX, 1046504, NULL, NONE, X, 3004463, 3, 1)（5 行） | 0.007 s  |  |  |
| 18 | 13:03:37.040 | s1 |  | `COMMIT` | 13:03:37.039660 | 13:03:37.049505 | OK, rowcount=0 | 0.009 s  |  |  |
| 19 | 13:03:37.050 | s2 |  | 等待本会话挂起的语句返回 | 13:03:37.050608 |  |  |  |  |  |
| 16↩ | 13:03:37.057 | s2 | 同主键：等 T1 | 步骤 16 返回 | 13:03:34.026196 | 13:03:37.057254 | **ERROR 6235**: can't serialize access for this transaction | 阻塞 3.029 s（服务端 3.031058 s） |  |  |
| 20 | 13:03:37.059 | s2 |  | `SELECT COUNT(*) FROM e09_supplier WHERE s_suppkey = 2100` | 13:03:37.058332 | 13:03:37.061571 | COUNT(*) = 0 | 0.001 s  |  |  |
| 21 | 13:03:37.063 | s2 |  | `ROLLBACK` | 13:03:37.062648 | 13:03:37.064811 | OK, rowcount=0 | 0.001 s  |  |  |
| 22 | 13:03:37.067 | mon |  | `SELECT s_suppkey, s_comment FROM e09_supplier WHERE s_suppkey = 2100` | 13:03:37.065906 | 13:03:37.068100 | [s_suppkey, s_comment] (2100, T1)（1 行） | 0.001 s  |  |  |

## 自动小结

- 预期核对：5 ✔ / 0 ✘
- 步骤 16（s2）阻塞 3.029 s，服务端 3.031058 s，结果：**ERROR 6235**: can't serialize access for this transaction
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=1；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501340, 1, READ-COMMITTED, 2026-11-17 13:03:33.967586)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501342, 1, READ-COMMITTED, 2026-11-17 13:03:33.970836)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501344, 1, READ-COMMITTED, 2026-11-17 13:03:33.974117)（1 行） |
| 4 | 窗口1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;` | OK, rowcount=0 |
| 5 | 窗口2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;` | OK, rowcount=0 |
| 6 | 窗口1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (REPEATABLE-READ, 3221501340)（1 行） |
| 7 | 窗口2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (REPEATABLE-READ, 3221501342)（1 行） |
| 8 | 窗口1 |  | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 9 | 窗口2 |  | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 10 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 11 | 窗口2 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 12 | 窗口1 |  | `SELECT * FROM e09_supplier WHERE s_suppkey = 2100 FOR UPDATE;` | Empty set（列：s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment） |
| 13 | 窗口2 | 不阻塞 | `SELECT * FROM e09_supplier WHERE s_suppkey = 2100 FOR UPDATE;` | Empty set（列：s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment） |
| 14 | 窗口3（监控） | 两次 FOR UPDATE 后锁视图：不存在的行没有锁（无间隙锁） | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;` | Empty set（列：trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block） |
| 15 | 窗口1 |  | `INSERT INTO e09_supplier VALUES (2100, 'Supplier#000002100', 'p4 case1', 3, '13-000-000-2100', 0.00, 'T1');` | OK, rowcount=1 |
| 16 | 窗口2 | 同主键：等 T1 | `INSERT INTO e09_supplier VALUES (2100, 'Supplier#000002100', 'p4 case1', 3, '13-000-000-2100', 0.00, 'T2');` | **光标停住（阻塞）**；3.0 s 后返回：**ERROR 6235**: can't serialize access for this transaction |
| 17 | 窗口3（监控） | T2 等待 T1 新插入的行 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;` | [trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block] (1046504, TM, 200087, NULL, RX, NONE, 3012962, 3, 0) (1046504, TR, 200087, 1046504-{"INT":2100}, X, NONE, 3009929, 3, 0) (1046504, TX, 1046504, NULL, X, NONE, 3010968, 3, 0) …共 5 行 |
| 18 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 19 | 窗口2 |  | 等该窗口被阻塞的语句返回 | |
| 20 | 窗口2 |  | `SELECT COUNT(*) FROM e09_supplier WHERE s_suppkey = 2100;` | COUNT(*) = 0 |
| 21 | 窗口2 |  | `ROLLBACK;` | OK, rowcount=0 |
| 22 | 窗口3（监控） |  | `SELECT s_suppkey, s_comment FROM e09_supplier WHERE s_suppkey = 2100;` | [s_suppkey, s_comment] (2100, T1)（1 行） |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
