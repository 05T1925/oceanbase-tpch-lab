# t7_set_txn_vs_session · T7 SET TRANSACTION（仅下一个事务）与 SET SESSION（整个会话）的区别

- 目的：用'不可重复读'作为行为探针：RR 生效时第二次读与第一次相同，RC 生效时不同。依次测：SET TRANSACTION 后的第 1、2 个事务；SET SESSION 后的第 1、2 个事务；事务进行中再 SET TRANSACTION。mon 每次查服务端登记的隔离级别。
- 运行：13:02:12.336 ～ 13:02:13.334（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501140
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t7_set_txn_vs_session_session1.sql`、`sql/exp09/t7_set_txn_vs_session_session2.sql`、`sql/exp09/t7_set_txn_vs_session_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501141 | 3221501142 | root@% | 1 | READ-COMMITTED | 被测会话（初始 RC） |
| s2 | 窗口2 | 3221501143 | 3221501144 | root@% | 1 | READ-COMMITTED | 自动提交的修改者（每次 +1000） |
| mon | 窗口3（监控） | 3221501145 | 3221501146 | root@% | 1 | READ-COMMITTED | 监控：服务端登记的隔离级别 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:02:13.065 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:13.065495 | 13:02:13.067676 | [conn_id, ac, iso, srv_now] (3221501141, 1, READ-COMMITTED, 2026-11-17 13:02:13.066583)（1 行） | 0.001 s  |  |  |
| 2 | 13:02:13.070 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:13.069852 | 13:02:13.072019 | [conn_id, ac, iso, srv_now] (3221501143, 1, READ-COMMITTED, 2026-11-17 13:02:13.070937)（1 行） | 0.001 s  |  |  |
| 3 | 13:02:13.073 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:13.073121 | 13:02:13.076392 | [conn_id, ac, iso, srv_now] (3221501145, 1, READ-COMMITTED, 2026-11-17 13:02:13.074200)（1 行） | 0.002 s  |  |  |
| 4 | 13:02:13.078 | s1 | 初始 | `SELECT @@transaction_isolation AS iso, @@session.transaction_isolation AS sess_iso, @@global.transaction_isolation AS glob_iso` | 13:02:13.077492 | 13:02:13.084126 | [iso, sess_iso, glob_iso] (READ-COMMITTED, READ-COMMITTED, READ-COMMITTED)（1 行） | 0.005 s  |  |  |
| 5 | 13:02:13.087 | s1 | ① 只对下一个事务生效 | `SET TRANSACTION ISOLATION LEVEL REPEATABLE READ` | 13:02:13.086320 | 13:02:13.090687 | OK, rowcount=0 | 0.002 s  |  |  |
| 6 | 13:02:13.093 | s1 | 变量能否看出下一个事务的级别？ | `SELECT @@transaction_isolation AS iso, @@session.transaction_isolation AS sess_iso` | 13:02:13.092801 | 13:02:13.096096 | [iso, sess_iso] (READ-COMMITTED, READ-COMMITTED)（1 行） | 0.002 s  |  |  |
| 7 | 13:02:13.097 | s1 | ①-第 1 个事务 | `START TRANSACTION` | 13:02:13.097182 | 13:02:13.100438 | OK, rowcount=0 | 0.002 s  |  |  |
| 8 | 13:02:13.102 | s1 |  | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:13.101541 | 13:02:13.104796 | s_acctbal = 5755.94 | 0.001 s  | = 5755.94 | ✔ |
| 9 | 13:02:13.106 | mon | 服务端级别 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501141, 3221501143) ORDER BY session_id` | 13:02:13.105932 | 13:02:13.111351 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501141, 1046104, EXPLICIT_ACTIVE, REPEATABLE READ, 1794891733103421201, 2026-11-17 13:02:13.098258)（1 行） | 0.004 s  |  |  |
| 10 | 13:02:13.113 | s2 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1` | 13:02:13.112543 | 13:02:13.124553 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.010 s  | 影响 1 行 | ✔ |
| 11 | 13:02:13.126 | s1 | RR 生效则不变 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:13.125631 | 13:02:13.127798 | s_acctbal = 5755.94 | 0.001 s  | = 5755.94 | ✔ |
| 12 | 13:02:13.130 | s1 |  | `COMMIT` | 13:02:13.129997 | 13:02:13.132107 | OK, rowcount=0 | 0.001 s  |  |  |
| 13 | 13:02:13.133 | s1 | ①-第 2 个事务（未再设置） | `START TRANSACTION` | 13:02:13.133180 | 13:02:13.135343 | OK, rowcount=0 | 0.001 s  |  |  |
| 14 | 13:02:13.137 | s1 |  | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:13.137504 | 13:02:13.139691 | s_acctbal = 6755.94 | 0.001 s  | = 6755.94 | ✔ |
| 15 | 13:02:13.141 | mon | 服务端级别 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501141, 3221501143) ORDER BY session_id` | 13:02:13.140771 | 13:02:13.146192 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501141, 1046106, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:13.134265)（1 行） | 0.005 s  |  |  |
| 16 | 13:02:13.148 | s2 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1` | 13:02:13.148349 | 13:02:13.160403 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.010 s  | 影响 1 行 | ✔ |
| 17 | 13:02:13.162 | s1 | 回到 RC：变了 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:13.161486 | 13:02:13.163745 | s_acctbal = 7755.94 | 0.001 s  | = 7755.94 | ✔ |
| 18 | 13:02:13.166 | s1 |  | `COMMIT` | 13:02:13.165971 | 13:02:13.168172 | OK, rowcount=0 | 0.001 s  |  |  |
| 19 | 13:02:13.169 | s1 | ② 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ` | 13:02:13.169253 | 13:02:13.171384 | OK, rowcount=0 | 0.001 s  |  |  |
| 20 | 13:02:13.173 | s1 |  | `SELECT @@transaction_isolation AS iso, @@session.transaction_isolation AS sess_iso` | 13:02:13.173564 | 13:02:13.175716 | [iso, sess_iso] (REPEATABLE-READ, REPEATABLE-READ)（1 行） | 0.001 s  |  |  |
| 21 | 13:02:13.177 | s1 | ②-第 1 个事务 | `START TRANSACTION` | 13:02:13.176815 | 13:02:13.179036 | OK, rowcount=0 | 0.001 s  |  |  |
| 22 | 13:02:13.181 | s1 |  | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:13.180129 | 13:02:13.183338 | s_acctbal = 7755.94 | 0.001 s  | = 7755.94 | ✔ |
| 23 | 13:02:13.186 | s2 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1` | 13:02:13.185586 | 13:02:13.197662 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.010 s  | 影响 1 行 | ✔ |
| 24 | 13:02:13.199 | s1 | RR：不变 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:13.198760 | 13:02:13.202017 | s_acctbal = 7755.94 | 0.001 s  | = 7755.94 | ✔ |
| 25 | 13:02:13.203 | s1 |  | `COMMIT` | 13:02:13.203113 | 13:02:13.205300 | OK, rowcount=0 | 0.001 s  |  |  |
| 26 | 13:02:13.207 | s1 | ②-第 2 个事务 | `START TRANSACTION` | 13:02:13.206368 | 13:02:13.209642 | OK, rowcount=0 | 0.001 s  |  |  |
| 27 | 13:02:13.211 | s1 |  | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:13.210727 | 13:02:13.212884 | s_acctbal = 8755.94 | 0.001 s  | = 8755.94 | ✔ |
| 28 | 13:02:13.215 | mon | 服务端级别 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501141, 3221501143) ORDER BY session_id` | 13:02:13.213971 | 13:02:13.223849 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501141, 1046111, EXPLICIT_ACTIVE, REPEATABLE READ, 1794891733212308481, 2026-11-17 13:02:13.208550)（1 行） | 0.006 s  |  |  |
| 29 | 13:02:13.227 | s2 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1` | 13:02:13.226068 | 13:02:13.241373 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.013 s  | 影响 1 行 | ✔ |
| 30 | 13:02:13.243 | s1 | 仍是 RR | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:13.242447 | 13:02:13.244613 | s_acctbal = 8755.94 | 0.001 s  | = 8755.94 | ✔ |
| 31 | 13:02:13.247 | s1 |  | `COMMIT` | 13:02:13.246785 | 13:02:13.248947 | OK, rowcount=0 | 0.001 s  |  |  |
| 32 | 13:02:13.251 | s1 | ③ 事务内部再设置 | `START TRANSACTION` | 13:02:13.251130 | 13:02:13.254454 | OK, rowcount=0 | 0.002 s  |  |  |
| 33 | 13:02:13.256 | s1 |  | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1` | 13:02:13.255527 | 13:02:13.258815 | s_acctbal = 9755.94 | 0.001 s  |  |  |
| 34 | 13:02:13.260 | s1 | MySQL 会报 1568 | `SET TRANSACTION ISOLATION LEVEL READ COMMITTED` | 13:02:13.259896 | 13:02:13.264363 | **ERROR 1568**: Transaction characteristics can't be changed while a transaction is in progress | 0.003 s  |  |  |
| 35 | 13:02:13.266 | s1 |  | `SELECT @@transaction_isolation AS iso` | 13:02:13.266518 | 13:02:13.269784 | iso = REPEATABLE-READ | 0.002 s  |  |  |
| 36 | 13:02:13.271 | s1 |  | `COMMIT` | 13:02:13.270860 | 13:02:13.273133 | OK, rowcount=0 | 0.001 s  |  |  |
| 37 | 13:02:13.275 | s1 | 复原 | `SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED` | 13:02:13.275320 | 13:02:13.277496 | OK, rowcount=0 | 0.001 s  |  |  |

## 自动小结

- 预期核对：12 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=1

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501141, 1, READ-COMMITTED, 2026-11-17 13:02:13.066583)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501143, 1, READ-COMMITTED, 2026-11-17 13:02:13.070937)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501145, 1, READ-COMMITTED, 2026-11-17 13:02:13.074200)（1 行） |
| 4 | 窗口1 | 初始 | `SELECT @@transaction_isolation AS iso, @@session.transaction_isolation AS sess_iso, @@global.transaction_isolation AS glob_iso;` | [iso, sess_iso, glob_iso] (READ-COMMITTED, READ-COMMITTED, READ-COMMITTED)（1 行） |
| 5 | 窗口1 | ① 只对下一个事务生效 | `SET TRANSACTION ISOLATION LEVEL REPEATABLE READ;` | OK, rowcount=0 |
| 6 | 窗口1 | 变量能否看出下一个事务的级别？ | `SELECT @@transaction_isolation AS iso, @@session.transaction_isolation AS sess_iso;` | [iso, sess_iso] (READ-COMMITTED, READ-COMMITTED)（1 行） |
| 7 | 窗口1 | ①-第 1 个事务 | `START TRANSACTION;` | OK, rowcount=0 |
| 8 | 窗口1 |  | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 5755.94 |
| 9 | 窗口3（监控） | 服务端级别 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501141, 1046104, EXPLICIT_ACTIVE, REPEATABLE READ, 1794891733103421201, 2026-11-17 13:02:13.098258)（1 行） |
| 10 | 窗口2 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 11 | 窗口1 | RR 生效则不变 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 5755.94 |
| 12 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 13 | 窗口1 | ①-第 2 个事务（未再设置） | `START TRANSACTION;` | OK, rowcount=0 |
| 14 | 窗口1 |  | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 6755.94 |
| 15 | 窗口3（监控） | 服务端级别 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501141, 1046106, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:02:13.134265)（1 行） |
| 16 | 窗口2 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 17 | 窗口1 | 回到 RC：变了 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 7755.94 |
| 18 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 19 | 窗口1 | ② 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ;` | OK, rowcount=0 |
| 20 | 窗口1 |  | `SELECT @@transaction_isolation AS iso, @@session.transaction_isolation AS sess_iso;` | [iso, sess_iso] (REPEATABLE-READ, REPEATABLE-READ)（1 行） |
| 21 | 窗口1 | ②-第 1 个事务 | `START TRANSACTION;` | OK, rowcount=0 |
| 22 | 窗口1 |  | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 7755.94 |
| 23 | 窗口2 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 24 | 窗口1 | RR：不变 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 7755.94 |
| 25 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 26 | 窗口1 | ②-第 2 个事务 | `START TRANSACTION;` | OK, rowcount=0 |
| 27 | 窗口1 |  | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 8755.94 |
| 28 | 窗口3（监控） | 服务端级别 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501141, 1046111, EXPLICIT_ACTIVE, REPEATABLE READ, 1794891733212308481, 2026-11-17 13:02:13.208550)（1 行） |
| 29 | 窗口2 |  | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 30 | 窗口1 | 仍是 RR | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 8755.94 |
| 31 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 32 | 窗口1 | ③ 事务内部再设置 | `START TRANSACTION;` | OK, rowcount=0 |
| 33 | 窗口1 |  | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1;` | s_acctbal = 9755.94 |
| 34 | 窗口1 | MySQL 会报 1568 | `SET TRANSACTION ISOLATION LEVEL READ COMMITTED;` | **ERROR 1568**: Transaction characteristics can't be changed while a transaction is in progress |
| 35 | 窗口1 |  | `SELECT @@transaction_isolation AS iso;` | iso = REPEATABLE-READ |
| 36 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 37 | 窗口1 | 复原 | `SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED;` | OK, rowcount=0 |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
