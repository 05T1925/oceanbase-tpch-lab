# t10_lock_tables · T10 加做：LOCK TABLES 是否真的锁表；LOCK IN SHARE MODE 是共享锁还是互斥锁；NOWAIT / WAIT n

- 目的：t10_lock_syntax_err.log 显示 LOCK TABLES 与 LOCK IN SHARE MODE 都能执行，前者在锁视图中没有任何锁、后者持有 X 行锁。这里用第二个会话从行为上验证：①T1 LOCK TABLES … WRITE 期间 T2 能否更新该表；②两个事务对同一行都 LOCK IN SHARE MODE 是否互斥；③T2 对被锁行 FOR UPDATE NOWAIT / WAIT 1 的返回。
- 运行：13:03:59.581 ～ 13:04:02.365（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501398
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t10_lock_tables_session1.sql`、`sql/exp09/t10_lock_tables_session2.sql`、`sql/exp09/t10_lock_tables_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501399 | 3221501400 | root@% | 1 | READ-COMMITTED | T1 |
| s2 | 窗口2 | 3221501401 | 3221501402 | root@% | 1 | READ-COMMITTED | T2 |
| mon | 窗口3（监控） | 3221501403 | 3221501404 | root@% | 1 | READ-COMMITTED | 监控 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:04:00.127 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:04:00.126122 | 13:04:00.128315 | [conn_id, ac, iso, srv_now] (3221501399, 1, READ-COMMITTED, 2026-11-17 13:04:00.127208)（1 行） | 0.002 s  |  |  |
| 2 | 13:04:00.131 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:04:00.130480 | 13:04:00.132705 | [conn_id, ac, iso, srv_now] (3221501401, 1, READ-COMMITTED, 2026-11-17 13:04:00.131594)（1 行） | 0.001 s  |  |  |
| 3 | 13:04:00.135 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:04:00.133792 | 13:04:00.135919 | [conn_id, ac, iso, srv_now] (3221501403, 1, READ-COMMITTED, 2026-11-17 13:04:00.134862)（1 行） | 0.001 s  |  |  |
| 4 | 13:04:00.139 | s1 |  | `SET ob_query_timeout = 120000000` | 13:04:00.138095 | 13:04:00.140214 | OK, rowcount=0 | 0.001 s  |  |  |
| 5 | 13:04:00.142 | s2 | T2 的语句最多等 5 s | `SET ob_query_timeout = 5000000` | 13:04:00.141295 | 13:04:00.143496 | OK, rowcount=0 | 0.001 s  |  |  |
| 6 | 13:04:00.147 | s1 | ① MySQL 表写锁 | `LOCK TABLES e09_supplier WRITE` | 13:04:00.145653 | 13:04:00.147809 | OK, rowcount=0 | 0.001 s  |  |  |
| 7 | 13:04:00.151 | mon | 锁视图 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2` | 13:04:00.149970 | 13:04:00.160825 | Empty set（列：trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block） | 0.010 s  |  |  |
| 8 | 13:04:00.164 | s2 | 若 LOCK TABLES 生效应阻塞 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 0.01 WHERE s_suppkey = 5` | 13:04:00.163083 | 13:04:00.172917 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.009 s （在 7 s 探测窗口内返回） |  |  |
| 9 | 13:04:00.176 | s1 |  | `UNLOCK TABLES` | 13:04:00.175100 | 13:04:00.177303 | OK, rowcount=0 | 0.001 s  |  |  |
| 10 | 13:04:00.180 | s1 | ② 共享锁读 × 2 | `START TRANSACTION` | 13:04:00.179462 | 13:04:00.181609 | OK, rowcount=0 | 0.001 s  |  |  |
| 11 | 13:04:00.184 | s1 |  | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 6 LOCK IN SHARE MODE` | 13:04:00.182706 | 13:04:00.185950 | s_acctbal = 1365.79 | 0.001 s  |  |  |
| 12 | 13:04:00.188 | mon | T1 持有的锁模式 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2` | 13:04:00.187031 | 13:04:00.197077 | [trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block] (1046788, TM, 200087, NULL, RX, NONE, 11134, 0, 0) (1046788, TR, 200087, 1046788-{"INT":6}, X, NONE, 7474, 0, 0) (1046788, TX, 1046788, NULL, X, NONE, 8925, 0, 0)（3 行） | 0.009 s  |  |  |
| 13 | 13:04:00.200 | s2 |  | `START TRANSACTION` | 13:04:00.199241 | 13:04:00.201489 | OK, rowcount=0 | 0.001 s  |  |  |
| 14 | 13:04:00.204 | s2 |  | `SET ob_trx_lock_timeout = 2000000` | 13:04:00.202588 | 13:04:00.205819 | OK, rowcount=0 | 0.001 s  |  |  |
| 15 | 13:04:00.208 | s2 | 若真是共享锁应立即返回；若是互斥锁 2 s 后 1205 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 6 LOCK IN SHARE MODE` | 13:04:00.206855 | 13:04:02.222205 | **ERROR 1205**: Lock wait timeout exceeded; try restarting transaction | 2.014 s （在 4 s 探测窗口内返回） |  |  |
| 16 | 13:04:02.228 | s2 | ③ NOWAIT：立即报错？ | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 6 FOR UPDATE NOWAIT` | 13:04:02.226717 | 13:04:02.232304 | **ERROR 1205**: Lock wait timeout exceeded; try restarting transaction | 0.004 s （在 4 s 探测窗口内返回） |  |  |
| 17 | 13:04:02.235 | s2 | WAIT 1：1 s 后报错？ | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 6 FOR UPDATE WAIT 1` | 13:04:02.233394 | 13:04:02.241102 | **ERROR 1205**: Lock wait timeout exceeded; try restarting transaction | 0.004 s （在 4 s 探测窗口内返回） |  |  |
| 18 | 13:04:02.246 | s2 |  | `ROLLBACK` | 13:04:02.244397 | 13:04:02.249857 | OK, rowcount=0 | 0.004 s  |  |  |
| 19 | 13:04:02.255 | s1 |  | `ROLLBACK` | 13:04:02.253213 | 13:04:02.258901 | OK, rowcount=0 | 0.003 s  |  |  |
| 20 | 13:04:02.263 | mon |  | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (5, 6) ORDER BY s_suppkey` | 13:04:02.262204 | 13:04:02.266514 | [s_suppkey, s_acctbal] (5, -283.83) (6, 1365.79)（2 行） | 0.002 s  |  |  |

## 自动小结

- 预期核对：0 ✔ / 0 ✘
- 步骤 15（s2）阻塞 2.014 s，服务端 2.015350 s，结果：**ERROR 1205**: Lock wait timeout exceeded; try restarting transaction
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=1

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501399, 1, READ-COMMITTED, 2026-11-17 13:04:00.127208)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501401, 1, READ-COMMITTED, 2026-11-17 13:04:00.131594)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501403, 1, READ-COMMITTED, 2026-11-17 13:04:00.134862)（1 行） |
| 4 | 窗口1 |  | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 5 | 窗口2 | T2 的语句最多等 5 s | `SET ob_query_timeout = 5000000;` | OK, rowcount=0 |
| 6 | 窗口1 | ① MySQL 表写锁 | `LOCK TABLES e09_supplier WRITE;` | OK, rowcount=0 |
| 7 | 窗口3（监控） | 锁视图 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;` | Empty set（列：trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block） |
| 8 | 窗口2 | 若 LOCK TABLES 生效应阻塞 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 0.01 WHERE s_suppkey = 5;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 9 | 窗口1 |  | `UNLOCK TABLES;` | OK, rowcount=0 |
| 10 | 窗口1 | ② 共享锁读 × 2 | `START TRANSACTION;` | OK, rowcount=0 |
| 11 | 窗口1 |  | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 6 LOCK IN SHARE MODE;` | s_acctbal = 1365.79 |
| 12 | 窗口3（监控） | T1 持有的锁模式 | `SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2;` | [trans_id, type, id1, id2, lmode, request, ctime, ctime_s, block] (1046788, TM, 200087, NULL, RX, NONE, 11134, 0, 0) (1046788, TR, 200087, 1046788-{"INT":6}, X, NONE, 7474, 0, 0) (1046788, TX, 1046788, NULL, X, NONE, 8925, 0, 0)（3 行） |
| 13 | 窗口2 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 14 | 窗口2 |  | `SET ob_trx_lock_timeout = 2000000;` | OK, rowcount=0 |
| 15 | 窗口2 | 若真是共享锁应立即返回；若是互斥锁 2 s 后 1205 | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 6 LOCK IN SHARE MODE;` | **光标停住（阻塞）**；2.0 s 后返回：**ERROR 1205**: Lock wait timeout exceeded; try restarting transaction |
| 16 | 窗口2 | ③ NOWAIT：立即报错？ | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 6 FOR UPDATE NOWAIT;` | **ERROR 1205**: Lock wait timeout exceeded; try restarting transaction |
| 17 | 窗口2 | WAIT 1：1 s 后报错？ | `SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 6 FOR UPDATE WAIT 1;` | **ERROR 1205**: Lock wait timeout exceeded; try restarting transaction |
| 18 | 窗口2 |  | `ROLLBACK;` | OK, rowcount=0 |
| 19 | 窗口1 |  | `ROLLBACK;` | OK, rowcount=0 |
| 20 | 窗口3（监控） |  | `SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (5, 6) ORDER BY s_suppkey;` | [s_suppkey, s_acctbal] (5, -283.83) (6, 1365.79)（2 行） |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
