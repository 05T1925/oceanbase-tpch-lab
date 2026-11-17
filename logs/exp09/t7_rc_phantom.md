# t7_rc_phantom · T7 读已提交（READ COMMITTED）× 幻读

- 目的：指导书 §2.2 (3)：T1 范围查询 s_suppkey ∈ [1991, 2010]（10 行）→ T2 插入 2005 并提交 → T1 再查。预测（§1.2.3）：发生幻读。
- 运行：13:01:59.125 ～ 13:01:59.858（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501056
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t7_rc_phantom_session1.sql`、`sql/exp09/t7_rc_phantom_session2.sql`、`sql/exp09/t7_rc_phantom_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501057 | 3221501058 | root@% | 1 | READ-COMMITTED | 事务 T1（两次范围查询） |
| s2 | 窗口2 | 3221501059 | 3221501060 | root@% | 1 | READ-COMMITTED | 事务 T2（插入并提交） |
| mon | 窗口3（监控） | 3221501061 | 3221501062 | root@% | 1 | READ-COMMITTED | 监控：服务端登记的事务隔离级别与快照 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:01:59.701 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:01:59.699426 | 13:01:59.703779 | [conn_id, ac, iso, srv_now] (3221501057, 1, READ-COMMITTED, 2026-11-17 13:01:59.701612)（1 行） | 0.002 s  |  |  |
| 2 | 13:01:59.706 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:01:59.704858 | 13:01:59.716911 | [conn_id, ac, iso, srv_now] (3221501059, 1, READ-COMMITTED, 2026-11-17 13:01:59.714674)（1 行） | 0.011 s  |  |  |
| 3 | 13:01:59.720 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:01:59.718015 | 13:01:59.721293 | [conn_id, ac, iso, srv_now] (3221501061, 1, READ-COMMITTED, 2026-11-17 13:01:59.720178)（1 行） | 0.002 s  |  |  |
| 4 | 13:01:59.725 | s1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED` | 13:01:59.723512 | 13:01:59.725633 | OK, rowcount=0 | 0.001 s  |  |  |
| 5 | 13:01:59.728 | s2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED` | 13:01:59.726716 | 13:01:59.729971 | OK, rowcount=0 | 0.001 s  |  |  |
| 6 | 13:01:59.732 | s1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:01:59.731064 | 13:01:59.733220 | [iso, conn_id] (READ-COMMITTED, 3221501057)（1 行） | 0.001 s  | = READ-COMMITTED | ✔ |
| 7 | 13:01:59.736 | s2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:01:59.734312 | 13:01:59.737593 | [iso, conn_id] (READ-COMMITTED, 3221501059)（1 行） | 0.001 s  | = READ-COMMITTED | ✔ |
| 8 | 13:01:59.740 | s1 |  | `START TRANSACTION` | 13:01:59.738676 | 13:01:59.740872 | OK, rowcount=0 | 0.001 s  |  |  |
| 9 | 13:01:59.743 | s2 | Step1 创建并发事务 T1、T2 | `START TRANSACTION` | 13:01:59.741950 | 13:01:59.744101 | OK, rowcount=0 | 0.001 s  |  |  |
| 10 | 13:01:59.748 | s1 | Step2 T1 范围查询 | `SELECT COUNT(*) AS n, GROUP_CONCAT(s_suppkey ORDER BY s_suppkey) AS suppkeys FROM e09_supplier WHERE s_suppkey BETWEEN 1991 AND 2010` | 13:01:59.746284 | 13:01:59.750683 | [n, suppkeys] (10, 1991,1992,1993,1994,1995,1996,1997,1998,1999,2000)（1 行） | 0.002 s  | = 10 | ✔ |
| 11 | 13:01:59.753 | s2 | Step3 T2 插入范围内的新行 | `INSERT INTO e09_supplier (s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment) VALUES (2005, 'Supplier#000002005', 'p4 phantom', 3, '13-000-000-2005', 100.00, 'inserted by T2')` | 13:01:59.751774 | 13:01:59.755016 | OK, rowcount=1 | 0.002 s  | 影响 1 行 | ✔ |
| 12 | 13:01:59.759 | s2 | Step3 T2 提交 | `COMMIT` | 13:01:59.758336 | 13:01:59.768194 | OK, rowcount=0 | 0.009 s  |  |  |
| 13 | 13:01:59.771 | s1 | Step4 T1 再查：多出 2005 即幻读 | `SELECT COUNT(*) AS n, GROUP_CONCAT(s_suppkey ORDER BY s_suppkey) AS suppkeys FROM e09_supplier WHERE s_suppkey BETWEEN 1991 AND 2010` | 13:01:59.770382 | 13:01:59.773618 | [n, suppkeys] (11, 1991,1992,1993,1994,1995,1996,1997,1998,1999,2000,2005)（1 行） | 0.002 s  | = 11 | ✔ |
| 14 | 13:01:59.776 | mon | T1 的服务端隔离级别与快照版本 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501057, 3221501059) ORDER BY session_id` | 13:01:59.774655 | 13:01:59.781270 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501057, 1045973, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:01:59.739790)（1 行） | 0.005 s  |  |  |
| 15 | 13:01:59.785 | s1 | Step4 T1 提交 | `COMMIT` | 13:01:59.783441 | 13:01:59.785652 | OK, rowcount=0 | 0.001 s  |  |  |
| 16 | 13:01:59.788 | s1 | T1 结束后再查 | `SELECT COUNT(*) AS n, GROUP_CONCAT(s_suppkey ORDER BY s_suppkey) AS suppkeys FROM e09_supplier WHERE s_suppkey BETWEEN 1991 AND 2010` | 13:01:59.787833 | 13:01:59.791086 | [n, suppkeys] (11, 1991,1992,1993,1994,1995,1996,1997,1998,1999,2000,2005)（1 行） | 0.002 s  | = 11 | ✔ |

## 自动小结

- 预期核对：6 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=1；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501057, 1, READ-COMMITTED, 2026-11-17 13:01:59.701612)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501059, 1, READ-COMMITTED, 2026-11-17 13:01:59.714674)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501061, 1, READ-COMMITTED, 2026-11-17 13:01:59.720178)（1 行） |
| 4 | 窗口1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED;` | OK, rowcount=0 |
| 5 | 窗口2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED;` | OK, rowcount=0 |
| 6 | 窗口1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (READ-COMMITTED, 3221501057)（1 行） |
| 7 | 窗口2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (READ-COMMITTED, 3221501059)（1 行） |
| 8 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 9 | 窗口2 | Step1 创建并发事务 T1、T2 | `START TRANSACTION;` | OK, rowcount=0 |
| 10 | 窗口1 | Step2 T1 范围查询 | `SELECT COUNT(*) AS n, GROUP_CONCAT(s_suppkey ORDER BY s_suppkey) AS suppkeys FROM e09_supplier WHERE s_suppkey BETWEEN 1991 AND 2010;` | [n, suppkeys] (10, 1991,1992,1993,1994,1995,1996,1997,1998,1999,2000)（1 行） |
| 11 | 窗口2 | Step3 T2 插入范围内的新行 | `INSERT INTO e09_supplier (s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment) VALUES (2005, 'Supplier#000002005', 'p4 phantom', 3, '13-000-000-2005', 100.00, 'inserted by T2');` | OK, rowcount=1 |
| 12 | 窗口2 | Step3 T2 提交 | `COMMIT;` | OK, rowcount=0 |
| 13 | 窗口1 | Step4 T1 再查：多出 2005 即幻读 | `SELECT COUNT(*) AS n, GROUP_CONCAT(s_suppkey ORDER BY s_suppkey) AS suppkeys FROM e09_supplier WHERE s_suppkey BETWEEN 1991 AND 2010;` | [n, suppkeys] (11, 1991,1992,1993,1994,1995,1996,1997,1998,1999,2000,2005)（1 行） |
| 14 | 窗口3（监控） | T1 的服务端隔离级别与快照版本 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501057, 1045973, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:01:59.739790)（1 行） |
| 15 | 窗口1 | Step4 T1 提交 | `COMMIT;` | OK, rowcount=0 |
| 16 | 窗口1 | T1 结束后再查 | `SELECT COUNT(*) AS n, GROUP_CONCAT(s_suppkey ORDER BY s_suppkey) AS suppkeys FROM e09_supplier WHERE s_suppkey BETWEEN 1991 AND 2010;` | [n, suppkeys] (11, 1991,1992,1993,1994,1995,1996,1997,1998,1999,2000,2005)（1 行） |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
