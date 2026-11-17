# t7_rr_phantom · T7 可重复读（REPEATABLE READ）× 幻读

- 目的：指导书 §2.2 (3)：T1 范围查询 s_suppkey ∈ [1991, 2010]（10 行）→ T2 插入 2005 并提交 → T1 再查。预测（§1.2.3）：不发生幻读。
- 运行：13:02:01.896 ～ 13:02:02.649（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501077
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t7_rr_phantom_session1.sql`、`sql/exp09/t7_rr_phantom_session2.sql`、`sql/exp09/t7_rr_phantom_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501078 | 3221501079 | root@% | 1 | READ-COMMITTED | 事务 T1（两次范围查询） |
| s2 | 窗口2 | 3221501080 | 3221501081 | root@% | 1 | READ-COMMITTED | 事务 T2（插入并提交） |
| mon | 窗口3（监控） | 3221501082 | 3221501083 | root@% | 1 | READ-COMMITTED | 监控：服务端登记的事务隔离级别与快照 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:02:02.473 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:02.472147 | 13:02:02.474403 | [conn_id, ac, iso, srv_now] (3221501078, 1, READ-COMMITTED, 2026-11-17 13:02:02.473287)（1 行） | 0.002 s  |  |  |
| 2 | 13:02:02.478 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:02.476652 | 13:02:02.479923 | [conn_id, ac, iso, srv_now] (3221501080, 1, READ-COMMITTED, 2026-11-17 13:02:02.478849)（1 行） | 0.002 s  |  |  |
| 3 | 13:02:02.484 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:02.483254 | 13:02:02.487660 | [conn_id, ac, iso, srv_now] (3221501082, 1, READ-COMMITTED, 2026-11-17 13:02:02.485445)（1 行） | 0.002 s  |  |  |
| 4 | 13:02:02.491 | s1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ` | 13:02:02.489913 | 13:02:02.494248 | OK, rowcount=0 | 0.003 s  |  |  |
| 5 | 13:02:02.496 | s2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ` | 13:02:02.495290 | 13:02:02.497503 | OK, rowcount=0 | 0.001 s  |  |  |
| 6 | 13:02:02.501 | s1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:02:02.499735 | 13:02:02.503063 | [iso, conn_id] (REPEATABLE-READ, 3221501078)（1 行） | 0.001 s  | = REPEATABLE-READ | ✔ |
| 7 | 13:02:02.505 | s2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:02:02.504118 | 13:02:02.507407 | [iso, conn_id] (REPEATABLE-READ, 3221501080)（1 行） | 0.002 s  | = REPEATABLE-READ | ✔ |
| 8 | 13:02:02.509 | s1 |  | `START TRANSACTION` | 13:02:02.508516 | 13:02:02.510641 | OK, rowcount=0 | 0.001 s  |  |  |
| 9 | 13:02:02.515 | s2 | Step1 创建并发事务 T1、T2 | `START TRANSACTION` | 13:02:02.512919 | 13:02:02.517403 | OK, rowcount=0 | 0.002 s  |  |  |
| 10 | 13:02:02.521 | s1 | Step2 T1 范围查询 | `SELECT COUNT(*) AS n, GROUP_CONCAT(s_suppkey ORDER BY s_suppkey) AS suppkeys FROM e09_supplier WHERE s_suppkey BETWEEN 1991 AND 2010` | 13:02:02.519647 | 13:02:02.523035 | [n, suppkeys] (10, 1991,1992,1993,1994,1995,1996,1997,1998,1999,2000)（1 行） | 0.002 s  | = 10 | ✔ |
| 11 | 13:02:02.526 | s2 | Step3 T2 插入范围内的新行 | `INSERT INTO e09_supplier (s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment) VALUES (2005, 'Supplier#000002005', 'p4 phantom', 3, '13-000-000-2005', 100.00, 'inserted by T2')` | 13:02:02.525251 | 13:02:02.528611 | OK, rowcount=1 | 0.002 s  | 影响 1 行 | ✔ |
| 12 | 13:02:02.532 | s2 | Step3 T2 提交 | `COMMIT` | 13:02:02.530791 | 13:02:02.547395 | OK, rowcount=0 | 0.015 s  |  |  |
| 13 | 13:02:02.551 | s1 | Step4 T1 再查：多出 2005 即幻读 | `SELECT COUNT(*) AS n, GROUP_CONCAT(s_suppkey ORDER BY s_suppkey) AS suppkeys FROM e09_supplier WHERE s_suppkey BETWEEN 1991 AND 2010` | 13:02:02.549583 | 13:02:02.553952 | [n, suppkeys] (10, 1991,1992,1993,1994,1995,1996,1997,1998,1999,2000)（1 行） | 0.002 s  | = 10 | ✔ |
| 14 | 13:02:02.558 | mon | T1 的服务端隔离级别与快照版本 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501078, 3221501080) ORDER BY session_id` | 13:02:02.556209 | 13:02:02.563912 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501078, 1046006, EXPLICIT_ACTIVE, REPEATABLE READ, 1794891722521857794, 2026-11-17 13:02:02.509579)（1 行） | 0.006 s  |  |  |
| 15 | 13:02:02.568 | s1 | Step4 T1 提交 | `COMMIT` | 13:02:02.567252 | 13:02:02.569490 | OK, rowcount=0 | 0.002 s  |  |  |
| 16 | 13:02:02.574 | s1 | T1 结束后再查 | `SELECT COUNT(*) AS n, GROUP_CONCAT(s_suppkey ORDER BY s_suppkey) AS suppkeys FROM e09_supplier WHERE s_suppkey BETWEEN 1991 AND 2010` | 13:02:02.572884 | 13:02:02.580052 | [n, suppkeys] (11, 1991,1992,1993,1994,1995,1996,1997,1998,1999,2000,2005)（1 行） | 0.006 s  | = 11 | ✔ |

## 自动小结

- 预期核对：6 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=1；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501078, 1, READ-COMMITTED, 2026-11-17 13:02:02.473287)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501080, 1, READ-COMMITTED, 2026-11-17 13:02:02.478849)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501082, 1, READ-COMMITTED, 2026-11-17 13:02:02.485445)（1 行） |
| 4 | 窗口1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;` | OK, rowcount=0 |
| 5 | 窗口2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;` | OK, rowcount=0 |
| 6 | 窗口1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (REPEATABLE-READ, 3221501078)（1 行） |
| 7 | 窗口2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (REPEATABLE-READ, 3221501080)（1 行） |
| 8 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 9 | 窗口2 | Step1 创建并发事务 T1、T2 | `START TRANSACTION;` | OK, rowcount=0 |
| 10 | 窗口1 | Step2 T1 范围查询 | `SELECT COUNT(*) AS n, GROUP_CONCAT(s_suppkey ORDER BY s_suppkey) AS suppkeys FROM e09_supplier WHERE s_suppkey BETWEEN 1991 AND 2010;` | [n, suppkeys] (10, 1991,1992,1993,1994,1995,1996,1997,1998,1999,2000)（1 行） |
| 11 | 窗口2 | Step3 T2 插入范围内的新行 | `INSERT INTO e09_supplier (s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment) VALUES (2005, 'Supplier#000002005', 'p4 phantom', 3, '13-000-000-2005', 100.00, 'inserted by T2');` | OK, rowcount=1 |
| 12 | 窗口2 | Step3 T2 提交 | `COMMIT;` | OK, rowcount=0 |
| 13 | 窗口1 | Step4 T1 再查：多出 2005 即幻读 | `SELECT COUNT(*) AS n, GROUP_CONCAT(s_suppkey ORDER BY s_suppkey) AS suppkeys FROM e09_supplier WHERE s_suppkey BETWEEN 1991 AND 2010;` | [n, suppkeys] (10, 1991,1992,1993,1994,1995,1996,1997,1998,1999,2000)（1 行） |
| 14 | 窗口3（监控） | T1 的服务端隔离级别与快照版本 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501078, 1046006, EXPLICIT_ACTIVE, REPEATABLE READ, 1794891722521857794, 2026-11-17 13:02:02.509579)（1 行） |
| 15 | 窗口1 | Step4 T1 提交 | `COMMIT;` | OK, rowcount=0 |
| 16 | 窗口1 | T1 结束后再查 | `SELECT COUNT(*) AS n, GROUP_CONCAT(s_suppkey ORDER BY s_suppkey) AS suppkeys FROM e09_supplier WHERE s_suppkey BETWEEN 1991 AND 2010;` | [n, suppkeys] (11, 1991,1992,1993,1994,1995,1996,1997,1998,1999,2000,2005)（1 行） |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
