# t7_global_isolation · T7 指导书称'数据库的默认隔离级别无法更改'：SET GLOBAL transaction_isolation 的实测（随即恢复）

- 目的：s1 把租户级 GLOBAL transaction_isolation 改为 REPEATABLE-READ；s2 断开重连，看新连接的默认级别；s1 立刻改回 READ-COMMITTED，s2 再重连核对。teardown 再执行一次恢复语句兜底。这是本阶段唯一的 GLOBAL 变量修改，场景内即恢复。
- 运行：13:04:02.391 ～ 13:04:03.294（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501405
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t7_global_isolation_session1.sql`、`sql/exp09/t7_global_isolation_session2.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501406 | 3221501407 | root@% | 1 | READ-COMMITTED | 改 GLOBAL 的会话 |
| s2 | 窗口2 | 3221501408 | 3221501409 | root@% | 1 | READ-COMMITTED | 新连接：观察默认级别 |
| s2@步骤7 | 重连 | 3221501410 | 3221501411 | root@% | 1 | REPEATABLE-READ | 重新连接后的同一角色 |
| s2@步骤12 | 重连 | 3221501412 | 3221501413 | root@% | 1 | READ-COMMITTED | 重新连接后的同一角色 |

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:04:02.825 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:04:02.824277 | 13:04:02.827521 | [conn_id, ac, iso, srv_now] (3221501406, 1, READ-COMMITTED, 2026-11-17 13:04:02.825383)（1 行） | 0.001 s  |  |  |
| 2 | 13:04:02.830 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:04:02.828615 | 13:04:02.830785 | [conn_id, ac, iso, srv_now] (3221501408, 1, READ-COMMITTED, 2026-11-17 13:04:02.829697)（1 行） | 0.001 s  |  |  |
| 3 | 13:04:02.833 | s1 |  | `SELECT @@global.transaction_isolation AS glob, @@session.transaction_isolation AS sess` | 13:04:02.831841 | 13:04:02.835160 | [glob, sess] (READ-COMMITTED, READ-COMMITTED)（1 行） | 0.001 s  | = READ-COMMITTED | ✔ |
| 4 | 13:04:02.837 | s1 | 修改租户级默认值 | `SET GLOBAL transaction_isolation = 'REPEATABLE-READ'` | 13:04:02.836260 | 13:04:02.880856 | OK, rowcount=0 | 0.038 s  | 成功 | ✔ |
| 5 | 13:04:02.883 | s1 | GLOBAL 变了，当前会话不变 | `SELECT @@global.transaction_isolation AS glob, @@session.transaction_isolation AS sess` | 13:04:02.881941 | 13:04:02.885170 | [glob, sess] (REPEATABLE-READ, READ-COMMITTED)（1 行） | 0.001 s  | = REPEATABLE-READ | ✔ |
| 6 | 13:04:02.886 | s2 | 断开 | **断开连接** | 13:04:02.894937 |  |  |  |  |  |
| 7 | 13:04:02.900 | s2 |  | **重新连接** | 13:04:03.041536 |  | CONNECTION_ID=3221501410, autocommit=1, iso=REPEATABLE-READ |  |  |  |
| 8 | 13:04:03.046 | s2 | 新连接的默认级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:04:03.044780 | 13:04:03.046958 | [conn_id, ac, iso, srv_now] (3221501410, 1, REPEATABLE-READ, 2026-11-17 13:04:03.045877)（1 行） | 0.002 s  |  |  |
| 9 | 13:04:03.050 | s1 | 立即恢复 | `SET GLOBAL transaction_isolation = 'READ-COMMITTED'` | 13:04:03.049118 | 13:04:03.088317 | OK, rowcount=0 | 0.033 s  | 成功 | ✔ |
| 10 | 13:04:03.091 | s1 |  | `SELECT @@global.transaction_isolation AS glob` | 13:04:03.090524 | 13:04:03.092760 | glob = READ-COMMITTED | 0.001 s  | = READ-COMMITTED | ✔ |
| 11 | 13:04:03.094 | s2 | 断开连接（不提交） | **断开连接** | 13:04:03.096094 |  |  |  |  |  |
| 12 | 13:04:03.100 | s2 |  | **重新连接** | 13:04:03.269764 |  | CONNECTION_ID=3221501412, autocommit=1, iso=READ-COMMITTED |  |  |  |
| 13 | 13:04:03.273 | s2 | 恢复后新连接 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:04:03.271938 | 13:04:03.274128 | [conn_id, ac, iso, srv_now] (3221501412, 1, READ-COMMITTED, 2026-11-17 13:04:03.273030)（1 行） | 0.001 s  |  |  |

## 自动小结

- 预期核对：5 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0
- 清理（管理连接）：`SET GLOBAL transaction_isolation = 'READ-COMMITTED'` → OK, rowcount=0

## 人工复现步骤（供截图）

开 2 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501406, 1, READ-COMMITTED, 2026-11-17 13:04:02.825383)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501408, 1, READ-COMMITTED, 2026-11-17 13:04:02.829697)（1 行） |
| 3 | 窗口1 |  | `SELECT @@global.transaction_isolation AS glob, @@session.transaction_isolation AS sess;` | [glob, sess] (READ-COMMITTED, READ-COMMITTED)（1 行） |
| 4 | 窗口1 | 修改租户级默认值 | `SET GLOBAL transaction_isolation = 'REPEATABLE-READ';` | OK, rowcount=0 |
| 5 | 窗口1 | GLOBAL 变了，当前会话不变 | `SELECT @@global.transaction_isolation AS glob, @@session.transaction_isolation AS sess;` | [glob, sess] (REPEATABLE-READ, READ-COMMITTED)（1 行） |
| 6 | 窗口2 | 断开 | 输入 `exit` 退出 obclient（不提交） | |
| 7 | 窗口2 |  | 重新运行 `bash scripts/ob_sql.sh` | |
| 8 | 窗口2 | 新连接的默认级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501410, 1, REPEATABLE-READ, 2026-11-17 13:04:03.045877)（1 行） |
| 9 | 窗口1 | 立即恢复 | `SET GLOBAL transaction_isolation = 'READ-COMMITTED';` | OK, rowcount=0 |
| 10 | 窗口1 |  | `SELECT @@global.transaction_isolation AS glob;` | glob = READ-COMMITTED |
| 11 | 窗口2 | 断开连接（不提交） | 输入 `exit` 退出 obclient（不提交） | |
| 12 | 窗口2 |  | 重新运行 `bash scripts/ob_sql.sh` | |
| 13 | 窗口2 | 恢复后新连接 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501412, 1, READ-COMMITTED, 2026-11-17 13:04:03.273030)（1 行） |
| 末 | 窗口1 | 清理 | `SET GLOBAL transaction_isolation = 'READ-COMMITTED';` |  |
