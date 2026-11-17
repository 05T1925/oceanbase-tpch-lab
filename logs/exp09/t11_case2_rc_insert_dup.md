# t11_case2_rc_insert_dup · T11 选做：指导书 §2.3.1 情况(2)——RC 下 FOR UPDATE 判空后双方插入同一主键

- 目的：两个 RC 事务都 FOR UPDATE 判断 2100 不存在后插入；T2 等 T1 提交后报主键冲突。指导书称'这个事务虽然出错，却会获得一个互斥锁'（InnoDB 对重复键加共享锁的行为），用锁视图检查 T2 在报错后是否还持有 2100 的锁。
- 运行：13:03:55.927 ～ 13:03:59.564（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501373
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t11_case2_rc_insert_dup_session1.sql`、`sql/exp09/t11_case2_rc_insert_dup_session2.sql`、`sql/exp09/t11_case2_rc_insert_dup_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501374 | 3221501375 | root@% | 1 | READ-COMMITTED | RC 事务 T1 |
| s2 | 窗口2 | 3221501376 | 3221501377 | root@% | 1 | READ-COMMITTED | RC 事务 T2 |
| mon | 窗口3（监控） | 3221501378 | 3221501379 | root@% | 1 | READ-COMMITTED | 监控 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:03:56.409 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:56.407341 | 13:03:56.409536 | [conn_id, ac, iso, srv_now] (3221501374, 1, READ-COMMITTED, 2026-11-17 13:03:56.408423)（1 行） | 0.001 s  |  |  |
| 2 | 13:03:56.412 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:56.410606 | 13:03:56.412764 | [conn_id, ac, iso, srv_now] (3221501376, 1, READ-COMMITTED, 2026-11-17 13:03:56.411674)（1 行） | 0.001 s  |  |  |
| 3 | 13:03:56.415 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:03:56.413844 | 13:03:56.415992 | [conn_id, ac, iso, srv_now] (3221501378, 1, READ-COMMITTED, 2026-11-17 13:03:56.414916)（1 行） | 0.001 s  |  |  |
| 4 | 13:03:56.418 | s1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED` | 13:03:56.417073 | 13:03:56.419187 | OK, rowcount=0 | 0.001 s  |  |  |
| 5 | 13:03:56.422 | s2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED` | 13:03:56.420296 | 13:03:56.422451 | OK, rowcount=0 | 0.002 s  |  |  |
| 6 | 13:03:56.425 | s1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:03:56.423531 | 13:03:56.426722 | [iso, conn_id] (READ-COMMITTED, 3221501374)（1 行） | 0.001 s  | = READ-COMMITTED | ✔ |
| 7 | 13:03:56.429 | s2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id` | 13:03:56.427818 | 13:03:56.429963 | [iso, conn_id] (READ-COMMITTED, 3221501376)（1 行） | 0.001 s  | = READ-COMMITTED | ✔ |
| 8 | 13:03:56.432 | s1 |  | `SET ob_query_timeout = 120000000` | 13:03:56.431048 | 13:03:56.433224 | OK, rowcount=0 | 0.001 s  |  |  |
| 9 | 13:03:56.436 | s2 |  | `SET ob_query_timeout = 120000000` | 13:03:56.434312 | 13:03:56.436497 | OK, rowcount=0 | 0.001 s  |  |  |
| 10 | 13:03:56.439 | s1 |  | `START TRANSACTION` | 13:03:56.437566 | 13:03:56.439754 | OK, rowcount=0 | 0.001 s  |  |  |
| 11 | 13:03:56.442 | s2 |  | `START TRANSACTION` | 13:03:56.439754 | 13:03:56.441941 | OK, rowcount=0 | 0.001 s  |  |  |
| 12 | 13:03:56.445 | s1 |  | `SELECT * FROM e09_supplier WHERE s_suppkey = 2100 FOR UPDATE` | 13:03:56.443044 | 13:03:56.445205 | Empty set（列：s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment） | 0.001 s  | 0 行 | ✔ |
| 13 | 13:03:56.448 | s2 | 不阻塞 | `SELECT * FROM e09_supplier WHERE s_suppkey = 2100 FOR UPDATE` | 13:03:56.446281 | 13:03:56.448436 | Empty set（列：s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment） | 0.001 s  | 0 行 | ✔ |
| 14 | 13:03:56.451 | s1 |  | `INSERT INTO e09_supplier VALUES (2100, 'Supplier#000002100', 'p4 case2', 3, '13-000-000-2100', 0.00, 'T1')` | 13:03:56.449513 | 13:03:56.452778 | OK, rowcount=1 | 0.002 s  | 影响 1 行 | ✔ |
| 15 | 13:03:56.454 | s2 | 同主键：等 T1 | `INSERT INTO e09_supplier VALUES (2100, 'Supplier#000002100', 'p4 case2', 3, '13-000-000-2100', 0.00, 'T2')` | （见返回行） |  | ⏳ 已发出，等待中 |  |  |  |
| 15… | 13:03:59.469 | s2 |  | （主线程探测） | 13:03:59.470830 |  | 仍阻塞：已等 3 s |  |  |  |
| 16 | 13:03:59.475 | s1 |  | `COMMIT` | 13:03:59.471886 | 13:03:59.486020 | OK, rowcount=0 | 0.011 s  |  |  |
| 17 | 13:03:59.487 | s2 |  | 等待本会话挂起的语句返回 | 13:03:59.487096 |  |  |  |  |  |
| 15↩ | 13:03:59.488 | s2 | 同主键：等 T1 | 步骤 15 返回 | 13:03:56.453879 | 13:03:59.488211 | **ERROR 1062**: Duplicate entry '2100' for key 'PRIMARY' | 阻塞 3.033 s（服务端 3.034332 s） |  |  |
| 18 | 13:03:59.490 | mon | T2 报错后：是否还持有 2100 的锁 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2` | 13:03:59.489314 | 13:03:59.499174 | Empty set（列：trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block） | 0.009 s  |  |  |
| 19 | 13:03:59.502 | mon | T2 事务仍在 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (3221501374, 3221501376) ORDER BY session_id` | 13:03:59.500254 | 13:03:59.505653 | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501376, 1046766, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:56.441941)（1 行） | 0.004 s  |  |  |
| 20 | 13:03:59.508 | s1 | 第三个请求者（复用窗口1） | `START TRANSACTION` | 13:03:59.507804 | 13:03:59.509973 | OK, rowcount=0 | 0.001 s  |  |  |
| 21 | 13:03:59.512 | s1 |  | `SET ob_trx_lock_timeout = 2000000` | 13:03:59.511041 | 13:03:59.513301 | OK, rowcount=0 | 0.001 s  |  |  |
| 22 | 13:03:59.516 | s1 | 若 T2 持有锁则 2 s 后 1205 | `SELECT s_suppkey FROM e09_supplier WHERE s_suppkey = 2100 FOR UPDATE` | 13:03:59.514378 | 13:03:59.516525 | s_suppkey = 2100 | 0.001 s （在 4 s 探测窗口内返回） |  |  |
| 23 | 13:03:59.519 | s1 |  | `ROLLBACK` | 13:03:59.517626 | 13:03:59.519784 | OK, rowcount=0 | 0.001 s  |  |  |
| 24 | 13:03:59.522 | s2 |  | `ROLLBACK` | 13:03:59.520857 | 13:03:59.524089 | OK, rowcount=0 | 0.002 s  |  |  |
| 25 | 13:03:59.527 | mon |  | `SELECT s_suppkey, s_comment FROM e09_supplier WHERE s_suppkey = 2100` | 13:03:59.525198 | 13:03:59.528549 | [s_suppkey, s_comment] (2100, T1)（1 行） | 0.001 s  |  |  |

## 自动小结

- 预期核对：5 ✔ / 0 ✘
- 步骤 15（s2）阻塞 3.033 s，服务端 3.034332 s，结果：**ERROR 1062**: Duplicate entry '2100' for key 'PRIMARY'
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=1；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501374, 1, READ-COMMITTED, 2026-11-17 13:03:56.408423)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501376, 1, READ-COMMITTED, 2026-11-17 13:03:56.411674)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501378, 1, READ-COMMITTED, 2026-11-17 13:03:56.414916)（1 行） |
| 4 | 窗口1 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED;` | OK, rowcount=0 |
| 5 | 窗口2 | 整个会话生效 | `SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED;` | OK, rowcount=0 |
| 6 | 窗口1 | 隔离级别取证（窗口1） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (READ-COMMITTED, 3221501374)（1 行） |
| 7 | 窗口2 | 隔离级别取证（窗口2） | `SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id;` | [iso, conn_id] (READ-COMMITTED, 3221501376)（1 行） |
| 8 | 窗口1 |  | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 9 | 窗口2 |  | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 10 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 11 | 窗口2 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 12 | 窗口1 |  | `SELECT * FROM e09_supplier WHERE s_suppkey = 2100 FOR UPDATE;` | Empty set（列：s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment） |
| 13 | 窗口2 | 不阻塞 | `SELECT * FROM e09_supplier WHERE s_suppkey = 2100 FOR UPDATE;` | Empty set（列：s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment） |
| 14 | 窗口1 |  | `INSERT INTO e09_supplier VALUES (2100, 'Supplier#000002100', 'p4 case2', 3, '13-000-000-2100', 0.00, 'T1');` | OK, rowcount=1 |
| 15 | 窗口2 | 同主键：等 T1 | `INSERT INTO e09_supplier VALUES (2100, 'Supplier#000002100', 'p4 case2', 3, '13-000-000-2100', 0.00, 'T2');` | **光标停住（阻塞）**；3.0 s 后返回：**ERROR 1062**: Duplicate entry '2100' for key 'PRIMARY' |
| 16 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 17 | 窗口2 |  | 等该窗口被阻塞的语句返回 | |
| 18 | 窗口3（监控） | T2 报错后：是否还持有 2100 的锁 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;` | Empty set（列：trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block） |
| 19 | 窗口3（监控） | T2 事务仍在 | `SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN (<窗口1 ID>, <窗口2 ID>) ORDER BY session_id;` | [session_id, tx_id, state, isolation_level, snapshot_version, active_time] (3221501376, 1046766, EXPLICIT_ACTIVE, READ COMMITTED, NULL, 2026-11-17 13:03:56.441941)（1 行） |
| 20 | 窗口1 | 第三个请求者（复用窗口1） | `START TRANSACTION;` | OK, rowcount=0 |
| 21 | 窗口1 |  | `SET ob_trx_lock_timeout = 2000000;` | OK, rowcount=0 |
| 22 | 窗口1 | 若 T2 持有锁则 2 s 后 1205 | `SELECT s_suppkey FROM e09_supplier WHERE s_suppkey = 2100 FOR UPDATE;` | s_suppkey = 2100 |
| 23 | 窗口1 |  | `ROLLBACK;` | OK, rowcount=0 |
| 24 | 窗口2 |  | `ROLLBACK;` | OK, rowcount=0 |
| 25 | 窗口3（监控） |  | `SELECT s_suppkey, s_comment FROM e09_supplier WHERE s_suppkey = 2100;` | [s_suppkey, s_comment] (2100, T1)（1 行） |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
