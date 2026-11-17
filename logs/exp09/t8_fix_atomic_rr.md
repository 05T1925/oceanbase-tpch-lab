# t8_fix_atomic_rr · T8 修复二：原子 UPDATE … SET c_acctbal = c_acctbal - 100（可重复读 REPEATABLE READ）

- 目的：不把余额读到应用层，直接在 UPDATE 里基于当前值计算。T2 的 UPDATE 等 T1 提交后执行。
- 运行：13:02:28.178 ～ 13:02:31.950（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501193
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t8_fix_atomic_rr_session1.sql`、`sql/exp09/t8_fix_atomic_rr_session2.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501194 | 3221501195 | root@% | 1 | READ-COMMITTED | 事务 T1 |
| s2 | 窗口2 | 3221501196 | 3221501197 | root@% | 1 | READ-COMMITTED | 事务 T2 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_customer WHERE c_custkey > 30000` → OK, rowcount=0
- `UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:02:28.755 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:28.753696 | 13:02:28.755866 | [conn_id, ac, iso, srv_now] (3221501194, 1, READ-COMMITTED, 2026-11-17 13:02:28.754774)（1 行） | 0.001 s  |  |  |
| 2 | 13:02:28.759 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:28.756948 | 13:02:28.760252 | [conn_id, ac, iso, srv_now] (3221501196, 1, READ-COMMITTED, 2026-11-17 13:02:28.759181)（1 行） | 0.001 s  |  |  |
| 3 | 13:02:28.763 | s1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ` | 13:02:28.761324 | 13:02:28.763452 | OK, rowcount=0 | 0.001 s  |  |  |
| 4 | 13:02:28.767 | s2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ` | 13:02:28.765624 | 13:02:28.767883 | OK, rowcount=0 | 0.001 s  |  |  |
| 5 | 13:02:28.771 | s1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:02:28.768966 | 13:02:28.771234 | [iso, conn_id] (REPEATABLE-READ, 3221501194)（1 行） | 0.001 s  | = REPEATABLE-READ | ✔ |
| 6 | 13:02:28.774 | s2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:02:28.772288 | 13:02:28.775531 | [iso, conn_id] (REPEATABLE-READ, 3221501196)（1 行） | 0.001 s  | = REPEATABLE-READ | ✔ |
| 7 | 13:02:28.778 | s1 |  | `SET ob_query_timeout = 120000000` | 13:02:28.776625 | 13:02:28.778821 | OK, rowcount=0 | 0.001 s  |  |  |
| 8 | 13:02:28.782 | s2 |  | `SET ob_query_timeout = 120000000` | 13:02:28.779898 | 13:02:28.783162 | OK, rowcount=0 | 0.001 s  |  |  |
| 9 | 13:02:28.786 | s1 |  | `START TRANSACTION` | 13:02:28.785346 | 13:02:28.787540 | OK, rowcount=0 | 0.002 s  |  |  |
| 10 | 13:02:28.791 | s2 |  | `START TRANSACTION` | 13:02:28.789761 | 13:02:28.791959 | OK, rowcount=0 | 0.001 s  |  |  |
| 11 | 13:02:28.795 | s2 | T2 先读一次（RR 下由此建立快照） | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100` | 13:02:28.793050 | 13:02:28.796412 | c_acctbal = 9889.89 | 0.001 s  | = 9889.89 | ✔ |
| 12 | 13:02:28.799 | s1 |  | `UPDATE e09_customer SET c_acctbal = c_acctbal - 100 WHERE c_custkey = 100` | 13:02:28.797503 | 13:02:28.799690 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.001 s  | 影响 1 行 | ✔ |
| 13 | 13:02:28.801 | s2 | 等 T1 的行锁 | `UPDATE e09_customer SET c_acctbal = c_acctbal - 100 WHERE c_custkey = 100` | （见返回行） |  | ⏳ 已发出，等待中 |  |  |  |
| 13… | 13:02:31.812 | s2 |  | （主线程探测） | 13:02:31.814583 |  | 仍阻塞：已等 3 s |  |  |  |
| 14 | 13:02:31.818 | s1 |  | `COMMIT` | 13:02:31.816866 | 13:02:31.832090 | OK, rowcount=0 | 0.014 s  |  |  |
| 13↩ | 13:02:31.823 | s2 | 等 T1 的行锁 | 步骤 13 返回 | 13:02:28.800787 | 13:02:31.823375 | **ERROR 6235**: can't serialize access for this transaction | 阻塞 3.020 s（服务端 3.022588 s） |  |  |
| 15 | 13:02:31.834 | s2 |  | 等待本会话挂起的语句返回 | 13:02:31.834296 |  |  |  |  |  |
| 16 | 13:02:31.838 | s2 | T2 更新后自己读 | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100` | 13:02:31.836460 | 13:02:31.839749 | c_acctbal = 9889.89 | 0.002 s  |  |  |
| 17 | 13:02:31.842 | s2 |  | `COMMIT` | 13:02:31.840834 | 13:02:31.852783 | OK, rowcount=0 | 0.011 s  |  |  |
| 18 | 13:02:31.856 | s1 | 最终值：9689.89 = 两次扣款都生效；9789.89 = 只有 T1 的扣款生效 | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100` | 13:02:31.854941 | 13:02:31.859305 | c_acctbal = 9789.89 | 0.002 s  |  |  |

## 自动小结

- 预期核对：4 ✔ / 0 ✘
- 步骤 13（s2）阻塞 3.020 s，服务端 3.022588 s，结果：**ERROR 6235**: can't serialize access for this transaction
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_customer WHERE c_custkey > 30000` → OK, rowcount=0；`UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment` → OK, rowcount=1

## 人工复现步骤（供截图）

开 2 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_customer WHERE c_custkey > 30000;`<br>`UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501194, 1, READ-COMMITTED, 2026-11-17 13:02:28.754774)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501196, 1, READ-COMMITTED, 2026-11-17 13:02:28.759181)（1 行） |
| 3 | 窗口1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;` | OK, rowcount=0 |
| 4 | 窗口2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;` | OK, rowcount=0 |
| 5 | 窗口1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (REPEATABLE-READ, 3221501194)（1 行） |
| 6 | 窗口2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (REPEATABLE-READ, 3221501196)（1 行） |
| 7 | 窗口1 |  | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 8 | 窗口2 |  | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 9 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 10 | 窗口2 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 11 | 窗口2 | T2 先读一次（RR 下由此建立快照） | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100;` | c_acctbal = 9889.89 |
| 12 | 窗口1 |  | `UPDATE e09_customer SET c_acctbal = c_acctbal - 100 WHERE c_custkey = 100;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 13 | 窗口2 | 等 T1 的行锁 | `UPDATE e09_customer SET c_acctbal = c_acctbal - 100 WHERE c_custkey = 100;` | **光标停住（阻塞）**；3.0 s 后返回：**ERROR 6235**: can't serialize access for this transaction |
| 14 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 15 | 窗口2 |  | 等该窗口被阻塞的语句返回 | |
| 16 | 窗口2 | T2 更新后自己读 | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100;` | c_acctbal = 9889.89 |
| 17 | 窗口2 |  | `COMMIT;` | OK, rowcount=0 |
| 18 | 窗口1 | 最终值：9689.89 = 两次扣款都生效；9789.89 = 只有 T1 的扣款生效 | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100;` | c_acctbal = 9789.89 |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_customer WHERE c_custkey > 30000;`<br>`UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment;` |  |
