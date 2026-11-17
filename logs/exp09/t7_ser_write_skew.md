# t7_ser_write_skew · T7 加做：可串行化（SERIALIZABLE）× 写偏斜

- 目的：业务约束：供应商 1、2 的余额之和 ≥ 0（初值各 100）。T1、T2 各读两行之和（200），各自判断'扣 150 后仍 ≥ 0'，T1 扣 1 号、T2 扣 2 号，都提交。真正可串行化应拒绝其一；若都成功，和变为 -100，约束被破坏。
- 运行：13:02:11.094 ～ 13:02:12.312（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501133
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t7_ser_write_skew_session1.sql`、`sql/exp09/t7_ser_write_skew_session2.sql`、`sql/exp09/t7_ser_write_skew_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501134 | 3221501135 | root@% | 1 | READ-COMMITTED | 事务 T1（扣 1 号） |
| s2 | 窗口2 | 3221501136 | 3221501137 | root@% | 1 | READ-COMMITTED | 事务 T2（扣 2 号） |
| mon | 窗口3（监控） | 3221501138 | 3221501139 | root@% | 1 | READ-COMMITTED | 监控 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0
- `UPDATE e09_supplier SET s_acctbal = 100 WHERE s_suppkey IN (1, 2)` → OK, rowcount=2

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:02:12.139 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:12.138148 | 13:02:12.141447 | [conn_id, ac, iso, srv_now] (3221501134, 1, READ-COMMITTED, 2026-11-17 13:02:12.140349)（1 行） | 0.002 s  |  |  |
| 2 | 13:02:12.144 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:12.143635 | 13:02:12.145806 | [conn_id, ac, iso, srv_now] (3221501136, 1, READ-COMMITTED, 2026-11-17 13:02:12.144711)（1 行） | 0.002 s  |  |  |
| 3 | 13:02:12.148 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:12.148152 | 13:02:12.151454 | [conn_id, ac, iso, srv_now] (3221501138, 1, READ-COMMITTED, 2026-11-17 13:02:12.149262)（1 行） | 0.002 s  |  |  |
| 4 | 13:02:12.154 | s1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL SERIALIZABLE` | 13:02:12.153736 | 13:02:12.157051 | OK, rowcount=0 | 0.002 s  |  |  |
| 5 | 13:02:12.161 | s2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL SERIALIZABLE` | 13:02:12.160273 | 13:02:12.163552 | OK, rowcount=0 | 0.002 s  |  |  |
| 6 | 13:02:12.165 | s1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:02:12.164643 | 13:02:12.167951 | [iso, conn_id] (SERIALIZABLE, 3221501134)（1 行） | 0.002 s  | = SERIALIZABLE | ✔ |
| 7 | 13:02:12.170 | s2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:02:12.170114 | 13:02:12.173386 | [iso, conn_id] (SERIALIZABLE, 3221501136)（1 行） | 0.002 s  | = SERIALIZABLE | ✔ |
| 8 | 13:02:12.175 | s1 |  | `START TRANSACTION` | 13:02:12.174519 | 13:02:12.177820 | OK, rowcount=0 | 0.001 s  |  |  |
| 9 | 13:02:12.180 | s2 |  | `START TRANSACTION` | 13:02:12.178919 | 13:02:12.183409 | OK, rowcount=0 | 0.002 s  |  |  |
| 10 | 13:02:12.186 | s1 | T1 检查：和 = 200，扣 150 后 50 ≥ 0 | `SELECT SUM(s_acctbal) AS sum12 FROM e09_supplier WHERE s_suppkey IN (1, 2)` | 13:02:12.185635 | 13:02:12.189999 | sum12 = 200.00 | 0.002 s  | = 200.00 | ✔ |
| 11 | 13:02:12.192 | s2 | T2 检查：同样通过 | `SELECT SUM(s_acctbal) AS sum12 FROM e09_supplier WHERE s_suppkey IN (1, 2)` | 13:02:12.192241 | 13:02:12.195536 | sum12 = 200.00 | 0.002 s  | = 200.00 | ✔ |
| 12 | 13:02:12.197 | s1 | T1 扣 1 号 | `UPDATE e09_supplier SET s_acctbal = s_acctbal - 150 WHERE s_suppkey = 1` | 13:02:12.196628 | 13:02:12.201101 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.002 s  |  |  |
| 13 | 13:02:12.203 | s2 | T2 扣 2 号（不同行，无锁冲突） | `UPDATE e09_supplier SET s_acctbal = s_acctbal - 150 WHERE s_suppkey = 2` | 13:02:12.202212 | 13:02:12.205497 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.002 s  |  |  |
| 14 | 13:02:12.208 | mon |  | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501134, 3221501136) ORDER BY session_id` | 13:02:12.207700 | 13:02:12.214175 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501134, 1046096, EXPLICIT_ACTIVE, SERIALIZABLE, 1794891732188218207, 2026-11-17 13:02:12.175634) (3221501136, 1046097, EXPLICIT_ACTIVE, SERIALIZABLE, 1794891732194112531, 2026-11-17 13:02:12.181101)（2 行） | 0.005 s  |  |  |
| 15 | 13:02:12.217 | s1 |  | `COMMIT` | 13:02:12.216380 | 13:02:12.229478 | OK, rowcount=0 | 0.010 s  |  |  |
| 16 | 13:02:12.231 | s2 | 若成功则两事务都提交 | `COMMIT` | 13:02:12.230582 | 13:02:12.242614 | OK, rowcount=0 | 0.010 s  |  |  |
| 17 | 13:02:12.245 | mon |  | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey` | 13:02:12.244814 | 13:02:12.248064 | [s_suppkey, s_acctbal] (1, -50.00) (2, -50.00)（2 行） | 0.002 s  |  |  |
| 18 | 13:02:12.251 | mon | 和为 -100.00 即发生写偏斜 | `SELECT SUM(s_acctbal) AS sum12 FROM e09_supplier WHERE s_suppkey IN (1, 2)` | 13:02:12.250361 | 13:02:12.253560 | sum12 = -100.00 | 0.002 s  |  |  |

## 自动小结

- 预期核对：4 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=2

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;`<br>`UPDATE e09_supplier SET s_acctbal = 100 WHERE s_suppkey IN (1, 2);` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501134, 1, READ-COMMITTED, 2026-11-17 13:02:12.140349)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501136, 1, READ-COMMITTED, 2026-11-17 13:02:12.144711)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501138, 1, READ-COMMITTED, 2026-11-17 13:02:12.149262)（1 行） |
| 4 | 窗口1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL SERIALIZABLE;` | OK, rowcount=0 |
| 5 | 窗口2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL SERIALIZABLE;` | OK, rowcount=0 |
| 6 | 窗口1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (SERIALIZABLE, 3221501134)（1 行） |
| 7 | 窗口2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (SERIALIZABLE, 3221501136)（1 行） |
| 8 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 9 | 窗口2 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 10 | 窗口1 | T1 检查：和 = 200，扣 150 后 50 ≥ 0 | `SELECT SUM(s_acctbal) AS sum12 FROM e09_supplier WHERE s_suppkey IN (1, 2);` | sum12 = 200.00 |
| 11 | 窗口2 | T2 检查：同样通过 | `SELECT SUM(s_acctbal) AS sum12 FROM e09_supplier WHERE s_suppkey IN (1, 2);` | sum12 = 200.00 |
| 12 | 窗口1 | T1 扣 1 号 | `UPDATE e09_supplier SET s_acctbal = s_acctbal - 150 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 13 | 窗口2 | T2 扣 2 号（不同行，无锁冲突） | `UPDATE e09_supplier SET s_acctbal = s_acctbal - 150 WHERE s_suppkey = 2;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 14 | 窗口3（监控） |  | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501134, 1046096, EXPLICIT_ACTIVE, SERIALIZABLE, 1794891732188218207, 2026-11-17 13:02:12.175634) (3221501136, 1046097, EXPLICIT_ACTIVE, SERIALIZABLE, 1794891732194112531, 2026-11-17 13:02:12.181101)（2 行） |
| 15 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 16 | 窗口2 | 若成功则两事务都提交 | `COMMIT;` | OK, rowcount=0 |
| 17 | 窗口3（监控） |  | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey;` | [s_suppkey, s_acctbal] (1, -50.00) (2, -50.00)（2 行） |
| 18 | 窗口3（监控） | 和为 -100.00 即发生写偏斜 | `SELECT SUM(s_acctbal) AS sum12 FROM e09_supplier WHERE s_suppkey IN (1, 2);` | sum12 = -100.00 |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
