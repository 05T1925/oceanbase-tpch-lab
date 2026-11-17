# t8_fix_for_update · T8 修复一：SELECT … FOR UPDATE 加锁读（RC）

- 目的：同 t8_lost_update_rc，但读取改为 FOR UPDATE：T2 的加锁读要等 T1 提交，读到的是 T1 写后的值。
- 运行：13:02:20.731 ～ 13:02:24.349（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501170
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t8_fix_for_update_session1.sql`、`sql/exp09/t8_fix_for_update_session2.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501171 | 3221501172 | root@% | 1 | READ-COMMITTED | 事务 T1 |
| s2 | 窗口2 | 3221501173 | 3221501174 | root@% | 1 | READ-COMMITTED | 事务 T2 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_customer WHERE c_custkey > 30000` → OK, rowcount=0
- `UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:02:21.154 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:21.151757 | 13:02:21.153950 | [conn_id, ac, iso, srv_now] (3221501171, 1, READ-COMMITTED, 2026-11-17 13:02:21.152873)（1 行） | 0.001 s  |  |  |
| 2 | 13:02:21.158 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:21.156104 | 13:02:21.158276 | [conn_id, ac, iso, srv_now] (3221501173, 1, READ-COMMITTED, 2026-11-17 13:02:21.157198)（1 行） | 0.001 s  |  |  |
| 3 | 13:02:21.161 | s1 |  | `SET ob_query_timeout = 120000000` | 13:02:21.159353 | 13:02:21.161506 | OK, rowcount=0 | 0.001 s  |  |  |
| 4 | 13:02:21.165 | s2 |  | `SET ob_query_timeout = 120000000` | 13:02:21.162619 | 13:02:21.164780 | OK, rowcount=0 | 0.001 s  |  |  |
| 5 | 13:02:21.168 | s1 |  | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:02:21.165852 | 13:02:21.168076 | [iso, conn_id] (READ-COMMITTED, 3221501171)（1 行） | 0.001 s  | = READ-COMMITTED | ✔ |
| 6 | 13:02:21.171 | s2 |  | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:02:21.169156 | 13:02:21.171353 | [iso, conn_id] (READ-COMMITTED, 3221501173)（1 行） | 0.001 s  | = READ-COMMITTED | ✔ |
| 7 | 13:02:21.174 | s1 |  | `START TRANSACTION` | 13:02:21.172428 | 13:02:21.174579 | OK, rowcount=0 | 0.001 s  |  |  |
| 8 | 13:02:21.178 | s2 |  | `START TRANSACTION` | 13:02:21.175659 | 13:02:21.177844 | OK, rowcount=0 | 0.001 s  |  |  |
| 9 | 13:02:21.181 | s1 | T1 加锁读 | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100 FOR UPDATE` | 13:02:21.178921 | 13:02:21.183223 | c_acctbal = 9889.89 | 0.002 s  | = 9889.89 | ✔ |
| 10 | 13:02:21.185 | s2 | T2 加锁读：被阻塞 | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100 FOR UPDATE` | （见返回行） |  | ⏳ 已发出，等待中 |  |  |  |
| 10… | 13:02:24.192 | s2 |  | （主线程探测） | 13:02:24.191562 |  | 仍阻塞：已等 3 s |  |  |  |
| 11 | 13:02:24.195 | s1 |  | `UPDATE e09_customer SET c_acctbal = 9889.89 - 100 WHERE c_custkey = 100` | 13:02:24.192638 | 13:02:24.195878 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.001 s  | 影响 1 行 | ✔ |
| 12 | 13:02:24.199 | s1 |  | `COMMIT` | 13:02:24.196954 | 13:02:24.251156 | OK, rowcount=0 | 0.053 s  |  |  |
| 10↩ | 13:02:24.209 | s2 | T2 加锁读：被阻塞 | 步骤 10 返回 | 13:02:21.184302 | 13:02:24.207806 | c_acctbal = 9789.89 | 阻塞 3.022 s（服务端 3.023504 s） |  |  |
| 13 | 13:02:24.253 | s2 |  | 等待本会话挂起的语句返回 | 13:02:24.252238 |  |  |  |  |  |
| 14 | 13:02:24.256 | s2 | T2 用自己读到的值（应为 9789.89）写回 | `UPDATE e09_customer SET c_acctbal = 9789.89 - 100 WHERE c_custkey = 100` | 13:02:24.253319 | 13:02:24.257683 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.003 s  | 影响 1 行 | ✔ |
| 15 | 13:02:24.261 | s2 |  | `COMMIT` | 13:02:24.258780 | 13:02:24.268625 | OK, rowcount=0 | 0.009 s  |  |  |
| 16 | 13:02:24.273 | s1 | 两次扣款都生效 | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100` | 13:02:24.270792 | 13:02:24.272961 | c_acctbal = 9689.89 | 0.001 s  | = 9689.89 | ✔ |

## 自动小结

- 预期核对：6 ✔ / 0 ✘
- 步骤 10（s2）阻塞 3.022 s，服务端 3.023504 s，结果：c_acctbal = 9789.89
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_customer WHERE c_custkey > 30000` → OK, rowcount=0；`UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment` → OK, rowcount=1

## 人工复现步骤（供截图）

开 2 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_customer WHERE c_custkey > 30000;`<br>`UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501171, 1, READ-COMMITTED, 2026-11-17 13:02:21.152873)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501173, 1, READ-COMMITTED, 2026-11-17 13:02:21.157198)（1 行） |
| 3 | 窗口1 |  | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 4 | 窗口2 |  | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 5 | 窗口1 |  | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (READ-COMMITTED, 3221501171)（1 行） |
| 6 | 窗口2 |  | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (READ-COMMITTED, 3221501173)（1 行） |
| 7 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 8 | 窗口2 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 9 | 窗口1 | T1 加锁读 | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100 FOR UPDATE;` | c_acctbal = 9889.89 |
| 10 | 窗口2 | T2 加锁读：被阻塞 | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100 FOR UPDATE;` | **光标停住（阻塞）**；3.0 s 后返回：c_acctbal = 9789.89 |
| 11 | 窗口1 |  | `UPDATE e09_customer SET c_acctbal = 9889.89 - 100 WHERE c_custkey = 100;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 12 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 13 | 窗口2 |  | 等该窗口被阻塞的语句返回 | |
| 14 | 窗口2 | T2 用自己读到的值（应为 9789.89）写回 | `UPDATE e09_customer SET c_acctbal = 9789.89 - 100 WHERE c_custkey = 100  -- 9789.89 为上一步读到的值;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 15 | 窗口2 |  | `COMMIT;` | OK, rowcount=0 |
| 16 | 窗口1 | 两次扣款都生效 | `SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100;` | c_acctbal = 9689.89 |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_customer WHERE c_custkey > 30000;`<br>`UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment;` |  |
