# t3_ddl_implicit_commit · T3 关键对照：事务中 UPDATE 后执行 ALTER TABLE，UPDATE 是否被隐式提交

- 目的：START TRANSACTION → UPDATE e09_nation（未提交）→ ALTER TABLE → ROLLBACK；s2 在 ALTER 前后、ROLLBACK 后各查一次；并查服务端事务表确认 s1 的事务在 ALTER 时结束。
- 运行：13:01:55.167 ～ 13:01:56.681（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501014
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t3_ddl_implicit_commit_session1.sql`、`sql/exp09/t3_ddl_implicit_commit_session2.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501015 | 3221501016 | root@% | 1 | READ-COMMITTED | 事务：DML 后接 DDL |
| s2 | 窗口2 | 3221501017 | 3221501018 | root@% | 1 | READ-COMMITTED | 独立会话：观察 UPDATE 何时对外可见 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DROP TABLE IF EXISTS e09_t3_tmp` → OK, rowcount=0
- `DROP TABLE IF EXISTS e09_nation` → OK, rowcount=0
- `CREATE TABLE e09_nation LIKE nation` → OK, rowcount=0
- `INSERT INTO e09_nation SELECT * FROM nation` → OK, rowcount=25

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:01:56.061 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:01:56.058874 | 13:01:56.062194 | [conn_id, ac, iso, srv_now] (3221501015, 1, READ-COMMITTED, 2026-11-17 13:01:56.061106)（1 行） | 0.002 s  |  |  |
| 2 | 13:01:56.066 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:01:56.064474 | 13:01:56.067809 | [conn_id, ac, iso, srv_now] (3221501017, 1, READ-COMMITTED, 2026-11-17 13:01:56.065579)（1 行） | 0.002 s  |  |  |
| 3 | 13:01:56.070 | s1 |  | `START TRANSACTION` | 13:01:56.068889 | 13:01:56.072221 | OK, rowcount=0 | 0.002 s  |  |  |
| 4 | 13:01:56.075 | s1 |  | `UPDATE e09_nation SET n_comment = 'T3 uncommitted update' WHERE n_nationkey = 0` | 13:01:56.073342 | 13:01:56.096314 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.021 s  | 影响 1 行 | ✔ |
| 5 | 13:01:56.100 | s2 | ALTER 之前：看不到未提交的修改 | `SELECT n_comment FROM e09_nation WHERE n_nationkey = 0` | 13:01:56.098486 | 13:01:56.127862 | n_comment = posits use carefully pending accounts. special deposits haggle. ironic, silent accounts are furio | 0.028 s  |  |  |
| 6 | 13:01:56.132 | s2 | 窗口1 有活动事务 | `SELECT session_id, tx_id, state FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = 3221501015` | 13:01:56.131131 | 13:01:56.136522 | [session_id, tx_id, state] (3221501015, 1045929, EXPLICIT_ACTIVE)（1 行） | 0.004 s  | 1 行 | ✔ |
| 7 | 13:01:56.139 | s1 | DDL | `ALTER TABLE e09_nation ADD COLUMN n_flag INT` | 13:01:56.137623 | 13:01:56.251206 | OK, rowcount=0 | 0.111 s  |  |  |
| 8 | 13:01:56.255 | s2 | ALTER 之后：UPDATE 已对外可见 → 被隐式提交 | `SELECT n_comment FROM e09_nation WHERE n_nationkey = 0` | 13:01:56.253345 | 13:01:56.268762 | n_comment = T3 uncommitted update | 0.014 s  | = T3 uncommitted update | ✔ |
| 9 | 13:01:56.272 | s2 | 窗口1 的事务已结束 | `SELECT COUNT(*) AS tx_rows FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = 3221501015` | 13:01:56.270965 | 13:01:56.276445 | tx_rows = 0 | 0.005 s  | = 0 | ✔ |
| 10 | 13:01:56.280 | s1 | 此时 ROLLBACK 已无事务可回滚 | `ROLLBACK` | 13:01:56.278615 | 13:01:56.281946 | OK, rowcount=0 | 0.002 s  |  |  |
| 11 | 13:01:56.287 | s2 | ROLLBACK 之后：修改仍在 | `SELECT n_comment FROM e09_nation WHERE n_nationkey = 0` | 13:01:56.285320 | 13:01:56.288661 | n_comment = T3 uncommitted update | 0.002 s  | = T3 uncommitted update | ✔ |
| 12 | 13:01:56.292 | s2 |  | `SELECT COUNT(*) AS has_n_flag FROM information_schema.COLUMNS WHERE table_schema = DATABASE() AND table_name = 'e09_nation' AND column_name = 'n_flag'` | 13:01:56.290838 | 13:01:56.294151 | has_n_flag = 1 | 0.002 s  | = 1 | ✔ |

## 自动小结

- 预期核对：6 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0
- 清理（管理连接）：`DROP TABLE IF EXISTS e09_t3_tmp` → OK, rowcount=0；`DROP TABLE IF EXISTS e09_nation` → OK, rowcount=0；`CREATE TABLE e09_nation LIKE nation` → OK, rowcount=0；`INSERT INTO e09_nation SELECT * FROM nation` → OK, rowcount=25
- 观察要点：DDL 先隐式提交当前事务、再执行，之后的 ROLLBACK 对 DDL 前的 DML 也无效。

## 人工复现步骤（供截图）

开 2 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DROP TABLE IF EXISTS e09_t3_tmp;`<br>`DROP TABLE IF EXISTS e09_nation;`<br>`CREATE TABLE e09_nation LIKE nation;`<br>`INSERT INTO e09_nation SELECT * FROM nation;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501015, 1, READ-COMMITTED, 2026-11-17 13:01:56.061106)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501017, 1, READ-COMMITTED, 2026-11-17 13:01:56.065579)（1 行） |
| 3 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 4 | 窗口1 |  | `UPDATE e09_nation SET n_comment = 'T3 uncommitted update' WHERE n_nationkey = 0;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 5 | 窗口2 | ALTER 之前：看不到未提交的修改 | `SELECT n_comment FROM e09_nation WHERE n_nationkey = 0;` | n_comment = posits use carefully pending accounts. special deposits haggle. ironic, silent accounts are furio |
| 6 | 窗口2 | 窗口1 有活动事务 | `SELECT session_id, tx_id, state FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = <窗口1的CONNECTION_ID>;` | [session_id, tx_id, state] (3221501015, 1045929, EXPLICIT_ACTIVE)（1 行） |
| 7 | 窗口1 | DDL | `ALTER TABLE e09_nation ADD COLUMN n_flag INT;` | OK, rowcount=0 |
| 8 | 窗口2 | ALTER 之后：UPDATE 已对外可见 → 被隐式提交 | `SELECT n_comment FROM e09_nation WHERE n_nationkey = 0;` | n_comment = T3 uncommitted update |
| 9 | 窗口2 | 窗口1 的事务已结束 | `SELECT COUNT(*) AS tx_rows FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = <窗口1的CONNECTION_ID>;` | tx_rows = 0 |
| 10 | 窗口1 | 此时 ROLLBACK 已无事务可回滚 | `ROLLBACK;` | OK, rowcount=0 |
| 11 | 窗口2 | ROLLBACK 之后：修改仍在 | `SELECT n_comment FROM e09_nation WHERE n_nationkey = 0;` | n_comment = T3 uncommitted update |
| 12 | 窗口2 |  | `SELECT COUNT(*) AS has_n_flag FROM information_schema.COLUMNS WHERE table_schema = DATABASE() AND table_name = 'e09_nation' AND column_name = 'n_flag';` | has_n_flag = 1 |
| 末 | 窗口1 | 清理 | `DROP TABLE IF EXISTS e09_t3_tmp;`<br>`DROP TABLE IF EXISTS e09_nation;`<br>`CREATE TABLE e09_nation LIKE nation;`<br>`INSERT INTO e09_nation SELECT * FROM nation;` |  |
