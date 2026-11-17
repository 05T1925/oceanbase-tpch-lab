# t3_ddl_rollback · T3 显式事务中 DROP + ADD COLUMN，以 ROLLBACK 结束（指导书 §2.1.3）

- 目的：e09_nation（25 行）：START TRANSACTION → DROP COLUMN n_comment → ADD COLUMN n_comment → ROLLBACK；独立会话 s2 在每步之后查列是否存在、原数据是否还在。
- 运行：13:01:50.954 ～ 13:01:53.480（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501004
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t3_ddl_rollback_session1.sql`、`sql/exp09/t3_ddl_rollback_session2.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501005 | 3221501006 | root@% | 1 | READ-COMMITTED | 执行 DDL 事务 |
| s2 | 窗口2 | 3221501007 | 3221501008 | root@% | 1 | READ-COMMITTED | 独立会话：查看表结构与数据 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DROP TABLE IF EXISTS e09_t3_tmp` → OK, rowcount=0
- `DROP TABLE IF EXISTS e09_nation` → OK, rowcount=0
- `CREATE TABLE e09_nation LIKE nation` → OK, rowcount=0
- `INSERT INTO e09_nation SELECT * FROM nation` → OK, rowcount=25

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:01:51.742 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:01:51.740479 | 13:01:51.742663 | [conn_id, ac, iso, srv_now] (3221501005, 1, READ-COMMITTED, 2026-11-17 13:01:51.741559)（1 行） | 0.001 s  |  |  |
| 2 | 13:01:51.747 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:01:51.744856 | 13:01:51.748142 | [conn_id, ac, iso, srv_now] (3221501007, 1, READ-COMMITTED, 2026-11-17 13:01:51.747066)（1 行） | 0.002 s  |  |  |
| 3 | 13:01:51.752 | s2 | 原始数据 | `SELECT n_nationkey, n_name, n_comment FROM e09_nation WHERE n_nationkey <= 1 ORDER BY n_nationkey` | 13:01:51.750309 | 13:01:51.764657 | [n_nationkey, n_name, n_comment] (0, ALGERIA, posits use carefully pending accounts. special deposits haggle. ironic, silent accounts are furio) (1, ARGENTINA, ly bold instructions haggle quickly across the blithely close dep)（2 行） | 0.012 s  |  |  |
| 4 | 13:01:51.768 | s1 |  | `START TRANSACTION` | 13:01:51.765741 | 13:01:51.769025 | OK, rowcount=0 | 0.002 s  |  |  |
| 5 | 13:01:51.773 | s1 | Step1 删除列 | `ALTER TABLE e09_nation DROP COLUMN n_comment` | 13:01:51.770108 | 13:01:52.946149 | OK, rowcount=0 | 1.173 s  |  |  |
| 6 | 13:01:52.950 | s2 | 另一会话：列已不存在 | `SELECT COUNT(*) AS has_n_comment FROM information_schema.COLUMNS WHERE table_schema = DATABASE() AND table_name = 'e09_nation' AND column_name = 'n_comment'` | 13:01:52.947253 | 13:01:52.957047 | has_n_comment = 0 | 0.008 s  | = 0 | ✔ |
| 7 | 13:01:52.960 | s2 | 查被删的列 | `SELECT n_nationkey, n_name, n_comment FROM e09_nation WHERE n_nationkey <= 1 ORDER BY n_nationkey` | 13:01:52.959215 | 13:01:52.962452 | **ERROR 1054**: Unknown column 'n_comment' in 'field list' | 0.002 s  | 报错 1054 | ✔ |
| 8 | 13:01:52.965 | s1 | Step2 加回同名列 | `ALTER TABLE e09_nation ADD COLUMN n_comment VARCHAR(152)` | 13:01:52.963526 | 13:01:53.124004 | OK, rowcount=0 | 0.159 s  |  |  |
| 9 | 13:01:53.129 | s1 |  | `ROLLBACK` | 13:01:53.127239 | 13:01:53.130493 | OK, rowcount=0 | 0.001 s  |  |  |
| 10 | 13:01:53.133 | s2 | ROLLBACK 之后：列存在 | `SELECT COUNT(*) AS has_n_comment FROM information_schema.COLUMNS WHERE table_schema = DATABASE() AND table_name = 'e09_nation' AND column_name = 'n_comment'` | 13:01:53.131573 | 13:01:53.133780 | has_n_comment = 1 | 0.001 s  | = 1 | ✔ |
| 11 | 13:01:53.137 | s2 | 原 n_comment 内容已丢失（新列为 NULL） | `SELECT n_nationkey, n_name, n_comment FROM e09_nation WHERE n_nationkey <= 1 ORDER BY n_nationkey` | 13:01:53.134833 | 13:01:53.157710 | [n_nationkey, n_name, n_comment] (0, ALGERIA, NULL) (1, ARGENTINA, NULL)（2 行） | 0.021 s  |  |  |
| 12 | 13:01:53.162 | s2 |  | `SELECT COUNT(*) AS rows_total, COUNT(n_comment) AS non_null_comment FROM e09_nation` | 13:01:53.159943 | 13:01:53.171888 | [rows_total, non_null_comment] (25, 0)（1 行） | 0.010 s  |  |  |

## 自动小结

- 预期核对：3 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0
- 清理（管理连接）：`DROP TABLE IF EXISTS e09_t3_tmp` → OK, rowcount=0；`DROP TABLE IF EXISTS e09_nation` → OK, rowcount=0；`CREATE TABLE e09_nation LIKE nation` → OK, rowcount=0；`INSERT INTO e09_nation SELECT * FROM nation` → OK, rowcount=25
- 观察要点：DDL 立即生效且不能被 ROLLBACK 撤销；DROP 掉的列数据不可恢复。

## 人工复现步骤（供截图）

开 2 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DROP TABLE IF EXISTS e09_t3_tmp;`<br>`DROP TABLE IF EXISTS e09_nation;`<br>`CREATE TABLE e09_nation LIKE nation;`<br>`INSERT INTO e09_nation SELECT * FROM nation;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501005, 1, READ-COMMITTED, 2026-11-17 13:01:51.741559)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501007, 1, READ-COMMITTED, 2026-11-17 13:01:51.747066)（1 行） |
| 3 | 窗口2 | 原始数据 | `SELECT n_nationkey, n_name, n_comment FROM e09_nation WHERE n_nationkey <= 1 ORDER BY n_nationkey;` | [n_nationkey, n_name, n_comment] (0, ALGERIA, posits use carefully pending accounts. special deposits haggle. ironic, silent accounts are furio) (1, ARGENTINA, ly bold instructions haggle quickly across the blithely close dep)（2 行） |
| 4 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 5 | 窗口1 | Step1 删除列 | `ALTER TABLE e09_nation DROP COLUMN n_comment;` | OK, rowcount=0 |
| 6 | 窗口2 | 另一会话：列已不存在 | `SELECT COUNT(*) AS has_n_comment FROM information_schema.COLUMNS WHERE table_schema = DATABASE() AND table_name = 'e09_nation' AND column_name = 'n_comment';` | has_n_comment = 0 |
| 7 | 窗口2 | 查被删的列 | `SELECT n_nationkey, n_name, n_comment FROM e09_nation WHERE n_nationkey <= 1 ORDER BY n_nationkey;` | **ERROR 1054**: Unknown column 'n_comment' in 'field list' |
| 8 | 窗口1 | Step2 加回同名列 | `ALTER TABLE e09_nation ADD COLUMN n_comment VARCHAR(152);` | OK, rowcount=0 |
| 9 | 窗口1 |  | `ROLLBACK;` | OK, rowcount=0 |
| 10 | 窗口2 | ROLLBACK 之后：列存在 | `SELECT COUNT(*) AS has_n_comment FROM information_schema.COLUMNS WHERE table_schema = DATABASE() AND table_name = 'e09_nation' AND column_name = 'n_comment';` | has_n_comment = 1 |
| 11 | 窗口2 | 原 n_comment 内容已丢失（新列为 NULL） | `SELECT n_nationkey, n_name, n_comment FROM e09_nation WHERE n_nationkey <= 1 ORDER BY n_nationkey;` | [n_nationkey, n_name, n_comment] (0, ALGERIA, NULL) (1, ARGENTINA, NULL)（2 行） |
| 12 | 窗口2 |  | `SELECT COUNT(*) AS rows_total, COUNT(n_comment) AS non_null_comment FROM e09_nation;` | [rows_total, non_null_comment] (25, 0)（1 行） |
| 末 | 窗口1 | 清理 | `DROP TABLE IF EXISTS e09_t3_tmp;`<br>`DROP TABLE IF EXISTS e09_nation;`<br>`CREATE TABLE e09_nation LIKE nation;`<br>`INSERT INTO e09_nation SELECT * FROM nation;` |  |
