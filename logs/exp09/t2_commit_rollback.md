# t2_commit_rollback · T2 两种模式下的 COMMIT / ROLLBACK（指导书 §2.1.2）

- 目的：e09_customer 中 c_custkey 100～109 的 10 个客户余额各加 100：显式事务分别以 COMMIT、ROLLBACK 结束；自动提交模式下每条语句立即提交；SET autocommit=0 后不提交就断开，修改丢失。每一步都由独立会话 s2 核验。
- 运行：13:04:40.050 ～ 13:04:41.965（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501441
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t2_commit_rollback_session1.sql`、`sql/exp09/t2_commit_rollback_session2.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501442 | 3221501443 | root@% | 1 | READ-COMMITTED | 执行事务 T1 |
| s2 | 窗口2 | 3221501444 | 3221501445 | root@% | 1 | READ-COMMITTED | 独立会话：在 T1 之外查询验证 |
| s1@步骤33 | 重连 | 3221501446 | 3221501447 | root@% | 1 | READ-COMMITTED | 重新连接后的同一角色 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_customer WHERE c_custkey > 30000` → OK, rowcount=0
- `UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:04:40.571 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:04:40.571105 | 13:04:40.573297 | [conn_id, ac, iso, srv_now] (3221501442, 1, READ-COMMITTED, 2026-11-17 13:04:40.572212)（1 行） | 0.001 s  |  |  |
| 2 | 13:04:40.575 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:04:40.574377 | 13:04:40.577655 | [conn_id, ac, iso, srv_now] (3221501444, 1, READ-COMMITTED, 2026-11-17 13:04:40.575470)（1 行） | 0.001 s  |  |  |
| 3 | 13:04:40.579 | s1 | (a) 显式事务，以 COMMIT 结束 | `START TRANSACTION` | 13:04:40.578760 | 13:04:40.581042 | OK, rowcount=0 | 0.001 s  |  |  |
| 4 | 13:04:40.583 | s1 | Step1 查询（基准 10 行，合计 44429.76） | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109` | 13:04:40.582154 | 13:04:40.586482 | [n, total] (10, 44429.76)（1 行） | 0.003 s  |  |  |
| 5 | 13:04:40.589 | s1 | Step2 更新 | `UPDATE e09_customer SET c_acctbal = c_acctbal + 100 WHERE c_custkey BETWEEN 100 AND 109` | 13:04:40.588639 | 13:04:40.590837 | OK, rowcount=10（ Rows matched: 10  Changed: 10  Warnings: 0） | 0.002 s  | 影响 10 行 | ✔ |
| 6 | 13:04:40.593 | s1 | Step3 事务内再查（看得到自己的修改） | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109` | 13:04:40.591925 | 13:04:40.595309 | [n, total] (10, 45429.76)（1 行） | 0.002 s  |  |  |
| 7 | 13:04:40.598 | s2 | 提交前，独立会话看不到 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109` | 13:04:40.597459 | 13:04:40.601799 | [n, total] (10, 44429.76)（1 行） | 0.004 s  |  |  |
| 8 | 13:04:40.604 | s1 |  | `COMMIT` | 13:04:40.603935 | 13:04:40.613651 | OK, rowcount=0 | 0.009 s  |  |  |
| 9 | 13:04:40.615 | s2 | 提交后，独立会话看到 +1000 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109` | 13:04:40.614699 | 13:04:40.617975 | [n, total] (10, 45429.76)（1 行） | 0.001 s  |  |  |
| 10 | 13:04:40.619 | s1 | (b) 显式事务，以 ROLLBACK 结束 | `START TRANSACTION` | 13:04:40.619049 | 13:04:40.621225 | OK, rowcount=0 | 0.001 s  |  |  |
| 11 | 13:04:40.623 | s1 |  | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109` | 13:04:40.622313 | 13:04:40.624472 | [n, total] (10, 45429.76)（1 行） | 0.001 s  |  |  |
| 12 | 13:04:40.627 | s1 |  | `UPDATE e09_customer SET c_acctbal = c_acctbal + 100 WHERE c_custkey BETWEEN 100 AND 109` | 13:04:40.626656 | 13:04:40.632074 | OK, rowcount=10（ Rows matched: 10  Changed: 10  Warnings: 0） | 0.004 s  | 影响 10 行 | ✔ |
| 13 | 13:04:40.633 | s1 | 事务内 +1000 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109` | 13:04:40.633140 | 13:04:40.636422 | [n, total] (10, 46429.76)（1 行） | 0.002 s  |  |  |
| 14 | 13:04:40.638 | s1 |  | `ROLLBACK` | 13:04:40.637557 | 13:04:40.639735 | OK, rowcount=0 | 0.001 s  |  |  |
| 15 | 13:04:40.642 | s1 | 回滚后本会话 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109` | 13:04:40.641905 | 13:04:40.644109 | [n, total] (10, 45429.76)（1 行） | 0.001 s  |  |  |
| 16 | 13:04:40.646 | s2 | 回滚后独立会话：仍是 (a) 提交后的值 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109` | 13:04:40.645183 | 13:04:40.649493 | [n, total] (10, 45429.76)（1 行） | 0.003 s  |  |  |
| 17 | 13:04:40.651 | s1 | (c) 自动提交模式：单条 UPDATE | `UPDATE e09_customer SET c_acctbal = c_acctbal + 100 WHERE c_custkey BETWEEN 100 AND 109` | 13:04:40.650584 | 13:04:40.662568 | OK, rowcount=10（ Rows matched: 10  Changed: 10  Warnings: 0） | 0.010 s  | 影响 10 行 | ✔ |
| 18 | 13:04:40.664 | s2 | 立即可见（已自动提交） | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109` | 13:04:40.663689 | 13:04:40.666952 | [n, total] (10, 46429.76)（1 行） | 0.002 s  |  |  |
| 19 | 13:04:40.669 | s1 | 自动提交后再 ROLLBACK：无事务可回滚 | `ROLLBACK` | 13:04:40.669255 | 13:04:40.671430 | OK, rowcount=0 | 0.001 s  |  |  |
| 20 | 13:04:40.673 | s2 | ROLLBACK 无效果 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109` | 13:04:40.672530 | 13:04:40.675889 | [n, total] (10, 46429.76)（1 行） | 0.001 s  |  |  |
| 21 | 13:04:40.677 | s1 | (d) 关闭自动提交（指导书称'不再支持关闭'） | `SET autocommit = 0` | 13:04:40.677046 | 13:04:40.679305 | OK, rowcount=0 | 0.001 s  |  |  |
| 22 | 13:04:40.681 | s1 |  | `SELECT @@autocommit AS ac` | 13:04:40.680358 | 13:04:40.682579 | ac = 0 | 0.001 s  | = 0 | ✔ |
| 23 | 13:04:40.684 | s1 | 没有 START TRANSACTION，但隐式开启了事务 | `UPDATE e09_customer SET c_acctbal = c_acctbal + 100 WHERE c_custkey BETWEEN 100 AND 109` | 13:04:40.683695 | 13:04:40.685854 | OK, rowcount=10（ Rows matched: 10  Changed: 10  Warnings: 0） | 0.002 s  | 影响 10 行 | ✔ |
| 24 | 13:04:40.687 | s1 | 本会话看到 +100×10 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109` | 13:04:40.686971 | 13:04:40.689162 | [n, total] (10, 47429.76)（1 行） | 0.001 s  |  |  |
| 25 | 13:04:40.691 | s2 | 独立会话看不到（未提交） | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109` | 13:04:40.690244 | 13:04:40.692390 | [n, total] (10, 46429.76)（1 行） | 0.001 s  |  |  |
| 26 | 13:04:40.695 | s2 | 服务端：窗口1 有一个活动事务 | `SELECT session_id, tx_id, state FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = 3221501442` | 13:04:40.694648 | 13:04:40.700123 | [session_id, tx_id, state] (3221501442, 1046933, IMPLICIT_ACTIVE)（1 行） | 0.005 s  |  |  |
| 27 | 13:04:40.701 | s1 | 不 COMMIT 直接断开 | **断开连接** | 13:04:40.702299 |  |  |  |  |  |
| 28 | 13:04:40.709 | s2 | 断开后：修改丢失 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109` | 13:04:40.708818 | 13:04:40.711018 | [n, total] (10, 46429.76)（1 行） | 0.001 s  |  |  |
| 29 | 13:04:40.713 | s2 | 断开后立刻查（服务端清理会话是异步的，十几毫秒内可能仍为 1） | `SELECT COUNT(*) AS tx_rows FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = 3221501442` | 13:04:40.712166 | 13:04:40.718670 | tx_rows = 1 | 0.004 s  |  |  |
| 30 | 13:04:40.719 | — | （给服务端 1 s 清理断开的会话） | 主线程等待 1 s | 13:04:40.719774 |  |  |  |  |  |
| 31 | 13:04:41.722 | s2 | 1 s 后：事务已随连接回滚 | `SELECT COUNT(*) AS tx_rows FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = 3221501442` | 13:04:41.721576 | 13:04:41.727002 | tx_rows = 0 | 0.004 s  | = 0 | ✔ |
| 32 | 13:04:41.729 | s2 | 再确认：修改不在 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109` | 13:04:41.729170 | 13:04:41.731339 | [n, total] (10, 46429.76)（1 行） | 0.002 s  |  |  |
| 33 | 13:04:41.732 | s1 |  | **重新连接** | 13:04:41.858510 |  | CONNECTION_ID=3221501446, autocommit=1, iso=READ-COMMITTED |  |  |  |
| 34 | 13:04:41.862 | s1 | 新连接 autocommit 恢复为 1 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:04:41.861726 | 13:04:41.863909 | [conn_id, ac, iso, srv_now] (3221501446, 1, READ-COMMITTED, 2026-11-17 13:04:41.862812)（1 行） | 0.001 s  |  |  |

## 自动小结

- 预期核对：6 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_customer WHERE c_custkey > 30000` → OK, rowcount=0；`UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment` → OK, rowcount=10
- 观察要点：(a) COMMIT 后独立会话可见；(b) ROLLBACK 后回到 (a) 的结果；(c) 自动提交下 ROLLBACK 无效；(d) autocommit=0 可以设置成功，UPDATE 隐式开启事务，断开连接即回滚。

## 人工复现步骤（供截图）

开 2 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_customer WHERE c_custkey > 30000;`<br>`UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501442, 1, READ-COMMITTED, 2026-11-17 13:04:40.572212)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501444, 1, READ-COMMITTED, 2026-11-17 13:04:40.575470)（1 行） |
| 3 | 窗口1 | (a) 显式事务，以 COMMIT 结束 | `START TRANSACTION;` | OK, rowcount=0 |
| 4 | 窗口1 | Step1 查询（基准 10 行，合计 44429.76） | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;` | [n, total] (10, 44429.76)（1 行） |
| 5 | 窗口1 | Step2 更新 | `UPDATE e09_customer SET c_acctbal = c_acctbal + 100 WHERE c_custkey BETWEEN 100 AND 109;` | OK, rowcount=10（ Rows matched: 10  Changed: 10  Warnings: 0） |
| 6 | 窗口1 | Step3 事务内再查（看得到自己的修改） | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;` | [n, total] (10, 45429.76)（1 行） |
| 7 | 窗口2 | 提交前，独立会话看不到 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;` | [n, total] (10, 44429.76)（1 行） |
| 8 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 9 | 窗口2 | 提交后，独立会话看到 +1000 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;` | [n, total] (10, 45429.76)（1 行） |
| 10 | 窗口1 | (b) 显式事务，以 ROLLBACK 结束 | `START TRANSACTION;` | OK, rowcount=0 |
| 11 | 窗口1 |  | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;` | [n, total] (10, 45429.76)（1 行） |
| 12 | 窗口1 |  | `UPDATE e09_customer SET c_acctbal = c_acctbal + 100 WHERE c_custkey BETWEEN 100 AND 109;` | OK, rowcount=10（ Rows matched: 10  Changed: 10  Warnings: 0） |
| 13 | 窗口1 | 事务内 +1000 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;` | [n, total] (10, 46429.76)（1 行） |
| 14 | 窗口1 |  | `ROLLBACK;` | OK, rowcount=0 |
| 15 | 窗口1 | 回滚后本会话 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;` | [n, total] (10, 45429.76)（1 行） |
| 16 | 窗口2 | 回滚后独立会话：仍是 (a) 提交后的值 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;` | [n, total] (10, 45429.76)（1 行） |
| 17 | 窗口1 | (c) 自动提交模式：单条 UPDATE | `UPDATE e09_customer SET c_acctbal = c_acctbal + 100 WHERE c_custkey BETWEEN 100 AND 109;` | OK, rowcount=10（ Rows matched: 10  Changed: 10  Warnings: 0） |
| 18 | 窗口2 | 立即可见（已自动提交） | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;` | [n, total] (10, 46429.76)（1 行） |
| 19 | 窗口1 | 自动提交后再 ROLLBACK：无事务可回滚 | `ROLLBACK;` | OK, rowcount=0 |
| 20 | 窗口2 | ROLLBACK 无效果 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;` | [n, total] (10, 46429.76)（1 行） |
| 21 | 窗口1 | (d) 关闭自动提交（指导书称'不再支持关闭'） | `SET autocommit = 0;` | OK, rowcount=0 |
| 22 | 窗口1 |  | `SELECT @@autocommit AS ac;` | ac = 0 |
| 23 | 窗口1 | 没有 START TRANSACTION，但隐式开启了事务 | `UPDATE e09_customer SET c_acctbal = c_acctbal + 100 WHERE c_custkey BETWEEN 100 AND 109;` | OK, rowcount=10（ Rows matched: 10  Changed: 10  Warnings: 0） |
| 24 | 窗口1 | 本会话看到 +100×10 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;` | [n, total] (10, 47429.76)（1 行） |
| 25 | 窗口2 | 独立会话看不到（未提交） | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;` | [n, total] (10, 46429.76)（1 行） |
| 26 | 窗口2 | 服务端：窗口1 有一个活动事务 | `SELECT session_id, tx_id, state FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = <窗口1的CONNECTION_ID>;` | [session_id, tx_id, state] (3221501442, 1046933, IMPLICIT_ACTIVE)（1 行） |
| 27 | 窗口1 | 不 COMMIT 直接断开 | 输入 `exit` 退出 obclient（不提交） | |
| 28 | 窗口2 | 断开后：修改丢失 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;` | [n, total] (10, 46429.76)（1 行） |
| 29 | 窗口2 | 断开后立刻查（服务端清理会话是异步的，十几毫秒内可能仍为 1） | `SELECT COUNT(*) AS tx_rows FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = <窗口1的CONNECTION_ID>;` | tx_rows = 1 |
| 30 | — | （给服务端 1 s 清理断开的会话） | 等待约 1 s | |
| 31 | 窗口2 | 1 s 后：事务已随连接回滚 | `SELECT COUNT(*) AS tx_rows FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = <窗口1的CONNECTION_ID>;` | tx_rows = 0 |
| 32 | 窗口2 | 再确认：修改不在 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109;` | [n, total] (10, 46429.76)（1 行） |
| 33 | 窗口1 |  | 重新运行 `bash scripts/ob_sql.sh` | |
| 34 | 窗口1 | 新连接 autocommit 恢复为 1 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501446, 1, READ-COMMITTED, 2026-11-17 13:04:41.862812)（1 行） |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_customer WHERE c_custkey > 30000;`<br>`UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment;` |  |
