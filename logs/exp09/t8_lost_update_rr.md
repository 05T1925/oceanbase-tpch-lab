# t8_lost_update_rr · T8 丢失修改：应用层'读-改-写'（可重复读 REPEATABLE READ）

- 目的：客户 100 余额 9889.89。T1、T2 各自把余额读进应用（harness 的 Python 变量），各扣 100 后写回 `SET c_acctbal = <读到的值-100>`。T1 先写（未提交）→ T2 写被行锁阻塞 → T1 提交 → T2 写入并提交。正确结果应为 9689.89。
- 运行：13:02:17.150 ～ 13:02:20.708（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501165
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t8_lost_update_rr_session1.sql`、`sql/exp09/t8_lost_update_rr_session2.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501166 | 3221501167 | root@% | 1 | READ-COMMITTED | 事务 T1（扣款 100） |
| s2 | 窗口2 | 3221501168 | 3221501169 | root@% | 1 | READ-COMMITTED | 事务 T2（扣款 100） |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_customer WHERE c_custkey > 30000` → OK, rowcount=0
- `UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:02:17.529 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:17.529601 | 13:02:17.531756 | [conn_id, ac, iso, srv_now] (3221501166, 1, READ-COMMITTED, 2026-11-17 13:02:17.530688)（1 行） | 0.001 s  |  |  |
| 2 | 13:02:17.533 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:17.532837 | 13:02:17.537231 | [conn_id, ac, iso, srv_now] (3221501168, 1, READ-COMMITTED, 2026-11-17 13:02:17.533916)（1 行） | 0.004 s  |  |  |
| 3 | 13:02:17.539 | s1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ` | 13:02:17.539383 | 13:02:17.541514 | OK, rowcount=0 | 0.001 s  |  |  |
| 4 | 13:02:17.542 | s2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ` | 13:02:17.542598 | 13:02:17.544941 | OK, rowcount=0 | 0.001 s  |  |  |
| 5 | 13:02:17.546 | s1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:02:17.546019 | 13:02:17.548161 | [iso, conn_id] (REPEATABLE-READ, 3221501166)（1 行） | 0.001 s  | = REPEATABLE-READ | ✔ |
| 6 | 13:02:17.549 | s2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:02:17.549240 | 13:02:17.551417 | [iso, conn_id] (REPEATABLE-READ, 3221501168)（1 行） | 0.001 s  | = REPEATABLE-READ | ✔ |
| 7 | 13:02:17.553 | s1 | 持锁方调大语句超时（预探结论 5） | `SET ob_query_timeout = 120000000` | 13:02:17.553576 | 13:02:17.556820 | OK, rowcount=0 | 0.002 s  |  |  |
| 8 | 13:02:17.558 | s2 |  | `SET ob_query_timeout = 120000000` | 13:02:17.557948 | 13:02:17.561234 | OK, rowcount=0 | 0.001 s  |  |  |
| 9 | 13:02:17.562 | s1 |  | `START TRANSACTION` | 13:02:17.562315 | 13:02:17.564481 | OK, rowcount=0 | 0.001 s  |  |  |
| 10 | 13:02:17.565 | s2 |  | `START TRANSACTION` | 13:02:17.565566 | 13:02:17.567710 | OK, rowcount=0 | 0.001 s  |  |  |
| 11 | 13:02:17.568 | s1 | T1 读到应用层：b1 | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100` | 13:02:17.568804 | 13:02:17.571110 | c_acctbal = 9889.89 | 0.001 s  | = 9889.89 | ✔ |
| 12 | 13:02:17.572 | s2 | T2 读到应用层：b2 | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100` | 13:02:17.572228 | 13:02:17.574408 | c_acctbal = 9889.89 | 0.001 s  | = 9889.89 | ✔ |
| 13 | 13:02:17.575 | s1 | T1 写回 b1-100 | `UPDATE e09_customer SET c_acctbal = 9889.89 - 100 WHERE c_custkey = 100` | 13:02:17.575501 | 13:02:17.577650 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.001 s  | 影响 1 行 | ✔ |
| 14 | 13:02:17.578 | s2 | T2 写回 b2-100：等 T1 的行锁 | `UPDATE e09_customer SET c_acctbal = 9889.89 - 100 WHERE c_custkey = 100` | （见返回行） |  | ⏳ 已发出，等待中 |  |  |  |
| 14… | 13:02:20.579 | s2 |  | （主线程探测） | 13:02:20.578951 |  | 仍阻塞：已等 3 s |  |  |  |
| 15 | 13:02:20.582 | s1 | T1 提交，释放行锁 | `COMMIT` | 13:02:20.580007 | 13:02:20.590963 | OK, rowcount=0 | 0.009 s  |  |  |
| 14↩ | 13:02:20.592 | s2 | T2 写回 b2-100：等 T1 的行锁 | 步骤 14 返回 | 13:02:17.578733 | 13:02:20.590963 | **ERROR 6235**: can't serialize access for this transaction | 阻塞 3.013 s（服务端 3.012230 s） |  |  |
| 16 | 13:02:20.593 | s2 |  | 等待本会话挂起的语句返回 | 13:02:20.592044 |  |  |  |  |  |
| 17 | 13:02:20.595 | s2 | T2 写后自己读 | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100` | 13:02:20.593158 | 13:02:20.595303 | c_acctbal = 9889.89 | 0.001 s  |  |  |
| 18 | 13:02:20.599 | s2 |  | `COMMIT` | 13:02:20.596399 | 13:02:20.612669 | OK, rowcount=0 | 0.015 s  |  |  |
| 19 | 13:02:20.617 | s1 | 最终值：9789.89 → 一次扣款丢失；9689.89 → 正确 | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100` | 13:02:20.614901 | 13:02:20.617074 | c_acctbal = 9789.89 | 0.001 s  |  |  |

## 自动小结

- 预期核对：5 ✔ / 0 ✘
- 步骤 14（s2）阻塞 3.013 s，服务端 3.012230 s，结果：**ERROR 6235**: can't serialize access for this transaction
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_customer WHERE c_custkey > 30000` → OK, rowcount=0；`UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment` → OK, rowcount=1

## 人工复现步骤（供截图）

开 2 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_customer WHERE c_custkey > 30000;`<br>`UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501166, 1, READ-COMMITTED, 2026-11-17 13:02:17.530688)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501168, 1, READ-COMMITTED, 2026-11-17 13:02:17.533916)（1 行） |
| 3 | 窗口1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;` | OK, rowcount=0 |
| 4 | 窗口2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;` | OK, rowcount=0 |
| 5 | 窗口1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (REPEATABLE-READ, 3221501166)（1 行） |
| 6 | 窗口2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (REPEATABLE-READ, 3221501168)（1 行） |
| 7 | 窗口1 | 持锁方调大语句超时（预探结论 5） | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 8 | 窗口2 |  | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 9 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 10 | 窗口2 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 11 | 窗口1 | T1 读到应用层：b1 | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100;` | c_acctbal = 9889.89 |
| 12 | 窗口2 | T2 读到应用层：b2 | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100;` | c_acctbal = 9889.89 |
| 13 | 窗口1 | T1 写回 b1-100 | `UPDATE e09_customer SET c_acctbal = 9889.89 - 100 WHERE c_custkey = 100;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 14 | 窗口2 | T2 写回 b2-100：等 T1 的行锁 | `UPDATE e09_customer SET c_acctbal = 9889.89 - 100 WHERE c_custkey = 100;` | **光标停住（阻塞）**；3.0 s 后返回：**ERROR 6235**: can't serialize access for this transaction |
| 15 | 窗口1 | T1 提交，释放行锁 | `COMMIT;` | OK, rowcount=0 |
| 16 | 窗口2 |  | 等该窗口被阻塞的语句返回 | |
| 17 | 窗口2 | T2 写后自己读 | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100;` | c_acctbal = 9889.89 |
| 18 | 窗口2 |  | `COMMIT;` | OK, rowcount=0 |
| 19 | 窗口1 | 最终值：9789.89 → 一次扣款丢失；9689.89 → 正确 | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100;` | c_acctbal = 9789.89 |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_customer WHERE c_custkey > 30000;`<br>`UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment;` |  |
