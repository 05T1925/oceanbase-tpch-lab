# t3_create_drop_table · T3 显式事务中 CREATE TABLE / DROP TABLE + ROLLBACK（指导书 §2.1.3 扩展）

- 目的：START TRANSACTION → CREATE TABLE → ROLLBACK：表是否还在；START TRANSACTION → DROP TABLE → ROLLBACK：表是否回来。
- 运行：13:01:53.500 ～ 13:01:55.147（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501009
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t3_create_drop_table_session1.sql`、`sql/exp09/t3_create_drop_table_session2.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501010 | 3221501011 | root@% | 1 | READ-COMMITTED | 执行 DDL 事务 |
| s2 | 窗口2 | 3221501012 | 3221501013 | root@% | 1 | READ-COMMITTED | 独立会话：查看表是否存在 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DROP TABLE IF EXISTS e09_t3_tmp` → OK, rowcount=0
- `DROP TABLE IF EXISTS e09_nation` → OK, rowcount=0
- `CREATE TABLE e09_nation LIKE nation` → OK, rowcount=0
- `INSERT INTO e09_nation SELECT * FROM nation` → OK, rowcount=25

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:01:54.339 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:01:54.337045 | 13:01:54.343182 | [conn_id, ac, iso, srv_now] (3221501010, 1, READ-COMMITTED, 2026-11-17 13:01:54.340603)（1 行） | 0.005 s  |  |  |
| 2 | 13:01:54.349 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:01:54.346551 | 13:01:54.350991 | [conn_id, ac, iso, srv_now] (3221501012, 1, READ-COMMITTED, 2026-11-17 13:01:54.348772)（1 行） | 0.002 s  |  |  |
| 3 | 13:01:54.355 | s1 |  | `START TRANSACTION` | 13:01:54.353188 | 13:01:54.356557 | OK, rowcount=0 | 0.002 s  |  |  |
| 4 | 13:01:54.360 | s1 |  | `CREATE TABLE e09_t3_tmp (id INT PRIMARY KEY, note VARCHAR(20))` | 13:01:54.358813 | 13:01:54.606346 | OK, rowcount=0 | 0.247 s  |  |  |
| 5 | 13:01:54.610 | s1 |  | `INSERT INTO e09_t3_tmp VALUES (1, 'row in txn')` | 13:01:54.608538 | 13:01:54.635958 | OK, rowcount=1 | 0.026 s  | 影响 1 行 | ✔ |
| 6 | 13:01:54.640 | s1 |  | `ROLLBACK` | 13:01:54.638153 | 13:01:54.642886 | OK, rowcount=0 | 0.003 s  |  |  |
| 7 | 13:01:54.649 | s2 | CREATE TABLE 未被回滚 | `SELECT COUNT(*) AS tbl FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name = 'e09_t3_tmp'` | 13:01:54.646160 | 13:01:54.668201 | tbl = 1 | 0.019 s  | = 1 | ✔ |
| 8 | 13:01:54.672 | s2 | CREATE 隐式提交后事务已结束，INSERT 在自动提交下执行——ROLLBACK 撤不掉它？ | `SELECT * FROM e09_t3_tmp` | 13:01:54.670441 | 13:01:54.679374 | [id, note] (1, row in txn)（1 行） | 0.008 s  |  |  |
| 9 | 13:01:54.683 | s1 |  | `START TRANSACTION` | 13:01:54.681581 | 13:01:54.684933 | OK, rowcount=0 | 0.002 s  |  |  |
| 10 | 13:01:54.688 | s1 |  | `DROP TABLE e09_t3_tmp` | 13:01:54.686094 | 13:01:54.788851 | OK, rowcount=0 | 0.101 s  |  |  |
| 11 | 13:01:54.793 | s1 |  | `ROLLBACK` | 13:01:54.791162 | 13:01:54.793415 | OK, rowcount=0 | 0.002 s  |  |  |
| 12 | 13:01:54.797 | s2 | DROP TABLE 未被回滚（recyclebin=0，表彻底删除） | `SELECT COUNT(*) AS tbl FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name = 'e09_t3_tmp'` | 13:01:54.795678 | 13:01:54.801179 | tbl = 0 | 0.004 s  | = 0 | ✔ |

## 自动小结

- 预期核对：3 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0
- 清理（管理连接）：`DROP TABLE IF EXISTS e09_t3_tmp` → OK, rowcount=0；`DROP TABLE IF EXISTS e09_nation` → OK, rowcount=0；`CREATE TABLE e09_nation LIKE nation` → OK, rowcount=0；`INSERT INTO e09_nation SELECT * FROM nation` → OK, rowcount=25
- 观察要点：CREATE/DROP TABLE 同样立即生效，ROLLBACK 无法撤销；CREATE 隐式结束了显式事务，之后的 INSERT 落在自动提交模式下。

## 人工复现步骤（供截图）

开 2 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DROP TABLE IF EXISTS e09_t3_tmp;`<br>`DROP TABLE IF EXISTS e09_nation;`<br>`CREATE TABLE e09_nation LIKE nation;`<br>`INSERT INTO e09_nation SELECT * FROM nation;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501010, 1, READ-COMMITTED, 2026-11-17 13:01:54.340603)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501012, 1, READ-COMMITTED, 2026-11-17 13:01:54.348772)（1 行） |
| 3 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 4 | 窗口1 |  | `CREATE TABLE e09_t3_tmp (id INT PRIMARY KEY, note VARCHAR(20));` | OK, rowcount=0 |
| 5 | 窗口1 |  | `INSERT INTO e09_t3_tmp VALUES (1, 'row in txn');` | OK, rowcount=1 |
| 6 | 窗口1 |  | `ROLLBACK;` | OK, rowcount=0 |
| 7 | 窗口2 | CREATE TABLE 未被回滚 | `SELECT COUNT(*) AS tbl FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name = 'e09_t3_tmp';` | tbl = 1 |
| 8 | 窗口2 | CREATE 隐式提交后事务已结束，INSERT 在自动提交下执行——ROLLBACK 撤不掉它？ | `SELECT * FROM e09_t3_tmp;` | [id, note] (1, row in txn)（1 行） |
| 9 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 10 | 窗口1 |  | `DROP TABLE e09_t3_tmp;` | OK, rowcount=0 |
| 11 | 窗口1 |  | `ROLLBACK;` | OK, rowcount=0 |
| 12 | 窗口2 | DROP TABLE 未被回滚（recyclebin=0，表彻底删除） | `SELECT COUNT(*) AS tbl FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name = 'e09_t3_tmp';` | tbl = 0 |
| 末 | 窗口1 | 清理 | `DROP TABLE IF EXISTS e09_t3_tmp;`<br>`DROP TABLE IF EXISTS e09_nation;`<br>`CREATE TABLE e09_nation LIKE nation;`<br>`INSERT INTO e09_nation SELECT * FROM nation;` |  |
