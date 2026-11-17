# t7_rr_write_skew · T7 加做：可重复读（REPEATABLE READ）× 写偏斜

- 目的：业务约束：供应商 1、2 的余额之和 ≥ 0（初值各 100）。T1、T2 各读两行之和（200），各自判断'扣 150 后仍 ≥ 0'，T1 扣 1 号、T2 扣 2 号，都提交。真正可串行化应拒绝其一；若都成功，和变为 -100，约束被破坏。
- 运行：13:02:09.806 ～ 13:02:11.051（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501126
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t7_rr_write_skew_session1.sql`、`sql/exp09/t7_rr_write_skew_session2.sql`、`sql/exp09/t7_rr_write_skew_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501127 | 3221501128 | root@% | 1 | READ-COMMITTED | 事务 T1（扣 1 号） |
| s2 | 窗口2 | 3221501129 | 3221501130 | root@% | 1 | READ-COMMITTED | 事务 T2（扣 2 号） |
| mon | 窗口3（监控） | 3221501131 | 3221501132 | root@% | 1 | READ-COMMITTED | 监控 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0
- `UPDATE e09_supplier SET s_acctbal = 100 WHERE s_suppkey IN (1, 2)` → OK, rowcount=2

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:02:10.777 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:10.774976 | 13:02:10.783009 | [conn_id, ac, iso, srv_now] (3221501127, 1, READ-COMMITTED, 2026-11-17 13:02:10.779658)（1 行） | 0.004 s  |  |  |
| 2 | 13:02:10.788 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:10.785193 | 13:02:10.792940 | [conn_id, ac, iso, srv_now] (3221501129, 1, READ-COMMITTED, 2026-11-17 13:02:10.789623)（1 行） | 0.003 s  |  |  |
| 3 | 13:02:10.804 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:10.798533 | 13:02:10.809797 | [conn_id, ac, iso, srv_now] (3221501131, 1, READ-COMMITTED, 2026-11-17 13:02:10.806290)（1 行） | 0.003 s  |  |  |
| 4 | 13:02:10.814 | s1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ` | 13:02:10.813332 | 13:02:10.819168 | OK, rowcount=0 | 0.004 s  |  |  |
| 5 | 13:02:10.823 | s2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ` | 13:02:10.821517 | 13:02:10.827182 | OK, rowcount=0 | 0.002 s  |  |  |
| 6 | 13:02:10.832 | s1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:02:10.831658 | 13:02:10.835054 | [iso, conn_id] (REPEATABLE-READ, 3221501127)（1 行） | 0.002 s  | = REPEATABLE-READ | ✔ |
| 7 | 13:02:10.839 | s2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:02:10.838403 | 13:02:10.842945 | [iso, conn_id] (REPEATABLE-READ, 3221501129)（1 行） | 0.002 s  | = REPEATABLE-READ | ✔ |
| 8 | 13:02:10.847 | s1 |  | `START TRANSACTION` | 13:02:10.845329 | 13:02:10.850976 | OK, rowcount=0 | 0.003 s  |  |  |
| 9 | 13:02:10.855 | s2 |  | `START TRANSACTION` | 13:02:10.853271 | 13:02:10.858706 | OK, rowcount=0 | 0.002 s  |  |  |
| 10 | 13:02:10.862 | s1 | T1 检查：和 = 200，扣 150 后 50 ≥ 0 | `SELECT SUM(s_acctbal) AS sum12 FROM e09_supplier WHERE s_suppkey IN (1, 2)` | 13:02:10.860890 | 13:02:10.867534 | sum12 = 200.00 | 0.004 s  | = 200.00 | ✔ |
| 11 | 13:02:10.871 | s2 | T2 检查：同样通过 | `SELECT SUM(s_acctbal) AS sum12 FROM e09_supplier WHERE s_suppkey IN (1, 2)` | 13:02:10.870918 | 13:02:10.876565 | sum12 = 200.00 | 0.004 s  | = 200.00 | ✔ |
| 12 | 13:02:10.881 | s1 | T1 扣 1 号 | `UPDATE e09_supplier SET s_acctbal = s_acctbal - 150 WHERE s_suppkey = 1` | 13:02:10.880046 | 13:02:10.886852 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.004 s  |  |  |
| 13 | 13:02:10.891 | s2 | T2 扣 2 号（不同行，无锁冲突） | `UPDATE e09_supplier SET s_acctbal = s_acctbal - 150 WHERE s_suppkey = 2` | 13:02:10.890258 | 13:02:10.894869 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.003 s  |  |  |
| 14 | 13:02:10.899 | mon |  | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501127, 3221501129) ORDER BY session_id` | 13:02:10.898253 | 13:02:10.907251 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501127, 1046081, EXPLICIT_ACTIVE, REPEATABLE READ, 1794891730864875121, 2026-11-17 13:02:10.848606) (3221501129, 1046082, EXPLICIT_ACTIVE, REPEATABLE READ, 1794891730874061104, 2026-11-17 13:02:10.856526)（2 行） | 0.007 s  |  |  |
| 15 | 13:02:10.911 | s1 |  | `COMMIT` | 13:02:10.910601 | 13:02:10.925183 | OK, rowcount=0 | 0.012 s  |  |  |
| 16 | 13:02:10.928 | s2 | 若成功则两事务都提交 | `COMMIT` | 13:02:10.927388 | 13:02:10.945410 | OK, rowcount=0 | 0.015 s  |  |  |
| 17 | 13:02:10.949 | mon |  | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey` | 13:02:10.948732 | 13:02:10.953336 | [s_suppkey, s_acctbal] (1, -50.00) (2, -50.00)（2 行） | 0.003 s  |  |  |
| 18 | 13:02:10.957 | mon | 和为 -100.00 即发生写偏斜 | `SELECT SUM(s_acctbal) AS sum12 FROM e09_supplier WHERE s_suppkey IN (1, 2)` | 13:02:10.955578 | 13:02:10.962239 | sum12 = -100.00 | 0.005 s  |  |  |

## 自动小结

- 预期核对：4 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=2

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;`<br>`UPDATE e09_supplier SET s_acctbal = 100 WHERE s_suppkey IN (1, 2);` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501127, 1, READ-COMMITTED, 2026-11-17 13:02:10.779658)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501129, 1, READ-COMMITTED, 2026-11-17 13:02:10.789623)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501131, 1, READ-COMMITTED, 2026-11-17 13:02:10.806290)（1 行） |
| 4 | 窗口1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;` | OK, rowcount=0 |
| 5 | 窗口2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;` | OK, rowcount=0 |
| 6 | 窗口1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (REPEATABLE-READ, 3221501127)（1 行） |
| 7 | 窗口2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (REPEATABLE-READ, 3221501129)（1 行） |
| 8 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 9 | 窗口2 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 10 | 窗口1 | T1 检查：和 = 200，扣 150 后 50 ≥ 0 | `SELECT SUM(s_acctbal) AS sum12 FROM e09_supplier WHERE s_suppkey IN (1, 2);` | sum12 = 200.00 |
| 11 | 窗口2 | T2 检查：同样通过 | `SELECT SUM(s_acctbal) AS sum12 FROM e09_supplier WHERE s_suppkey IN (1, 2);` | sum12 = 200.00 |
| 12 | 窗口1 | T1 扣 1 号 | `UPDATE e09_supplier SET s_acctbal = s_acctbal - 150 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 13 | 窗口2 | T2 扣 2 号（不同行，无锁冲突） | `UPDATE e09_supplier SET s_acctbal = s_acctbal - 150 WHERE s_suppkey = 2;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 14 | 窗口3（监控） |  | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501127, 1046081, EXPLICIT_ACTIVE, REPEATABLE READ, 1794891730864875121, 2026-11-17 13:02:10.848606) (3221501129, 1046082, EXPLICIT_ACTIVE, REPEATABLE READ, 1794891730874061104, 2026-11-17 13:02:10.856526)（2 行） |
| 15 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 16 | 窗口2 | 若成功则两事务都提交 | `COMMIT;` | OK, rowcount=0 |
| 17 | 窗口3（监控） |  | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;` | [s_suppkey, s_acctbal] (1, -50.00) (2, -50.00)（2 行） |
| 18 | 窗口3（监控） | 和为 -100.00 即发生写偏斜 | `SELECT SUM(s_acctbal) AS sum12 FROM e09_supplier WHERE s_suppkey IN (1, 2);` | sum12 = -100.00 |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
