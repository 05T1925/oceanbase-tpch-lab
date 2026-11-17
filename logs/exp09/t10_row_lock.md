# t10_row_lock · T10 锁粒度：FOR UPDATE 只锁满足条件的行；同行不同列也互斥

- 目的：T1 `SELECT … WHERE s_nationkey = 5 FOR UPDATE`（非主键条件，全表扫描）；T2 依次：锁 nationkey=6 的行、更新 nationkey 不为 5 的某行、更新 nationkey=5 的某行（同一行）、更新该行的另一列。mon 统计 T1 持有的行锁数。
- 运行：13:02:55.032 ～ 13:03:01.458（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501239
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t10_row_lock_session1.sql`、`sql/exp09/t10_row_lock_session2.sql`、`sql/exp09/t10_row_lock_monitor.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501240 | 3221501241 | root@% | 1 | READ-COMMITTED | 事务 T1 |
| s2 | 窗口2 | 3221501242 | 3221501243 | root@% | 1 | READ-COMMITTED | 事务 T2（自动提交的单条语句） |
| mon | 窗口3（监控） | 3221501244 | 3221501245 | root@% | 1 | READ-COMMITTED | 监控 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0
- `UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:02:55.495 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:55.492472 | 13:02:55.495742 | [conn_id, ac, iso, srv_now] (3221501240, 1, READ-COMMITTED, 2026-11-17 13:02:55.494669)（1 行） | 0.001 s  |  |  |
| 2 | 13:02:55.498 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:55.496819 | 13:02:55.500048 | [conn_id, ac, iso, srv_now] (3221501242, 1, READ-COMMITTED, 2026-11-17 13:02:55.497896)（1 行） | 0.001 s  |  |  |
| 3 | 13:02:55.502 | mon | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:02:55.501117 | 13:02:55.503278 | [conn_id, ac, iso, srv_now] (3221501244, 1, READ-COMMITTED, 2026-11-17 13:02:55.502195)（1 行） | 0.001 s  |  |  |
| 4 | 13:02:55.506 | s1 |  | `SET ob_query_timeout = 120000000` | 13:02:55.504355 | 13:02:55.506509 | OK, rowcount=0 | 0.001 s  |  |  |
| 5 | 13:02:55.509 | s2 | T2 用自动提交单条语句：其锁等待只受语句超时约束（见 t11_lockwait_autocommit），设 3 s 便于逐条观察 | `SET ob_query_timeout = 3000000` | 13:02:55.507560 | 13:02:55.509734 | OK, rowcount=0 | 0.001 s  |  |  |
| 6 | 13:02:55.512 | mon | 两组行的规模 | `SELECT s_nationkey, COUNT(*) AS n, MIN(s_suppkey) AS min_key, MAX(s_suppkey) AS max_key FROM e09_supplier WHERE s_nationkey IN (5, 6) GROUP BY s_nationkey ORDER BY s_nationkey` | 13:02:55.510812 | 13:02:55.518393 | [s_nationkey, n, min_key, max_key] (5, 72, 2, 1978) (6, 78, 70, 1968)（2 行） | 0.006 s  |  |  |
| 7 | 13:02:55.522 | s1 |  | `START TRANSACTION` | 13:02:55.520553 | 13:02:55.522740 | OK, rowcount=0 | 0.001 s  |  |  |
| 8 | 13:02:55.525 | s1 | T1 锁 nationkey=5 的行 | `SELECT s_suppkey FROM e09_supplier WHERE s_nationkey = 5 FOR UPDATE` | 13:02:55.523843 | 13:02:55.528228 | [s_suppkey] (2) (63) (78) (132) (150) (156) …共 72 行 | 0.003 s  |  |  |
| 9 | 13:02:55.531 | mon | T1 持有的锁：TR 行锁的个数 | `SELECT trans_id, type, lmode, COUNT(*) AS n, MIN(id2) AS sample_rowkey FROM oceanbase.GV$OB_LOCKS GROUP BY trans_id, type, lmode` | 13:02:55.529306 | 13:02:55.537896 | [trans_id, type, lmode, n, sample_rowkey] (1046311, TR, X, 72, 1046311-{"INT":1026}) (1046311, TX, X, 1, NULL) (1046311, TM, RX, 1, NULL)（3 行） | 0.007 s  |  |  |
| 10 | 13:02:55.541 | s2 | ① 锁另一组行（自动提交，语句结束即释放）：不阻塞 | `SELECT s_suppkey FROM e09_supplier WHERE s_nationkey = 6 FOR UPDATE` | 13:02:55.540061 | 13:02:55.558474 | [s_suppkey] (70) (90) (104) (121) (134) (145) …共 78 行 | 0.017 s  |  |  |
| 11 | 13:02:55.562 | s2 | 取一个不在 nationkey=5 的行 | `SELECT s_suppkey FROM e09_supplier WHERE s_nationkey <> 5 ORDER BY s_suppkey LIMIT 1` | 13:02:55.560626 | 13:02:55.562820 | s_suppkey = 1 | 0.001 s  |  |  |
| 12 | 13:02:55.566 | s2 | ② 更新未被锁的行：不阻塞 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 0.01 WHERE s_suppkey = 1` | 13:02:55.563871 | 13:02:55.580286 | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） | 0.014 s  | 影响 1 行 | ✔ |
| 13 | 13:02:55.583 | s2 |  | `SELECT MIN(s_suppkey) FROM e09_supplier WHERE s_nationkey = 5` | 13:02:55.581384 | 13:02:55.584616 | MIN(s_suppkey) = 2 | 0.002 s  |  |  |
| 14 | 13:02:55.587 | s2 | ③ 更新被锁的行：阻塞约 3 s 后 1205 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 0.01 WHERE s_suppkey = 2` | 13:02:55.585688 | 13:02:58.496874 | **ERROR 1205**: Lock wait timeout exceeded; try restarting transaction | 2.910 s （在 5 s 探测窗口内返回） | 报错 1205 | ✔ |
| 15 | 13:02:58.499 | s2 | ④ 同一行的另一列：同样互斥 | `UPDATE e09_supplier SET s_comment = 'other column' WHERE s_suppkey = 2` | 13:02:58.497950 | 13:03:01.403392 | **ERROR 1205**: Lock wait timeout exceeded; try restarting transaction | 2.904 s （在 5 s 探测窗口内返回） | 报错 1205 | ✔ |
| 16 | 13:03:01.405 | s2 | ⑤ 普通读不加锁：不阻塞（MVCC） | `SELECT s_acctbal, s_comment FROM e09_supplier WHERE s_suppkey = 2` | 13:03:01.404480 | 13:03:01.406632 | [s_acctbal, s_comment] (4032.68,  slyly bold instructions. idle dependen)（1 行） | 0.001 s  |  |  |
| 17 | 13:03:01.409 | s1 |  | `COMMIT` | 13:03:01.407703 | 13:03:01.420693 | OK, rowcount=0 | 0.011 s  |  |  |

## 自动小结

- 预期核对：3 ✔ / 0 ✘
- 步骤 14（s2）阻塞 2.910 s，服务端 2.911186 s，结果：**ERROR 1205**: Lock wait timeout exceeded; try restarting transaction
- 步骤 15（s2）阻塞 2.904 s，服务端 2.905442 s，结果：**ERROR 1205**: Lock wait timeout exceeded; try restarting transaction
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0；mon → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_supplier WHERE s_suppkey > 2000` → OK, rowcount=0；`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment` → OK, rowcount=1

## 人工复现步骤（供截图）

开 3 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`；窗口3（监控）：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501240, 1, READ-COMMITTED, 2026-11-17 13:02:55.494669)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501242, 1, READ-COMMITTED, 2026-11-17 13:02:55.497896)（1 行） |
| 3 | 窗口3（监控） | 监控窗口身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501244, 1, READ-COMMITTED, 2026-11-17 13:02:55.502195)（1 行） |
| 4 | 窗口1 |  | `SET ob_query_timeout = 120000000;` | OK, rowcount=0 |
| 5 | 窗口2 | T2 用自动提交单条语句：其锁等待只受语句超时约束（见 t11_lockwait_autocommit），设 3 s 便于逐条观察 | `SET ob_query_timeout = 3000000;` | OK, rowcount=0 |
| 6 | 窗口3（监控） | 两组行的规模 | `SELECT s_nationkey, COUNT(*) AS n, MIN(s_suppkey) AS min_key, MAX(s_suppkey) AS max_key FROM e09_supplier WHERE s_nationkey IN (5, 6) GROUP BY s_nationkey ORDER BY s_nationkey;` | [s_nationkey, n, min_key, max_key] (5, 72, 2, 1978) (6, 78, 70, 1968)（2 行） |
| 7 | 窗口1 |  | `START TRANSACTION;` | OK, rowcount=0 |
| 8 | 窗口1 | T1 锁 nationkey=5 的行 | `SELECT s_suppkey FROM e09_supplier WHERE s_nationkey = 5 FOR UPDATE;` | [s_suppkey] (2) (63) (78) …共 72 行 |
| 9 | 窗口3（监控） | T1 持有的锁：TR 行锁的个数 | `SELECT trans_id, type, lmode, COUNT(*) AS n, MIN(id2) AS sample_rowkey FROM oceanbase.GV$OB_LOCKS GROUP BY trans_id, type, lmode;` | [trans_id, type, lmode, n, sample_rowkey] (1046311, TR, X, 72, 1046311-{"INT":1026}) (1046311, TX, X, 1, NULL) (1046311, TM, RX, 1, NULL)（3 行） |
| 10 | 窗口2 | ① 锁另一组行（自动提交，语句结束即释放）：不阻塞 | `SELECT s_suppkey FROM e09_supplier WHERE s_nationkey = 6 FOR UPDATE;` | [s_suppkey] (70) (90) (104) …共 78 行 |
| 11 | 窗口2 | 取一个不在 nationkey=5 的行 | `SELECT s_suppkey FROM e09_supplier WHERE s_nationkey <> 5 ORDER BY s_suppkey LIMIT 1;` | s_suppkey = 1 |
| 12 | 窗口2 | ② 更新未被锁的行：不阻塞 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 0.01 WHERE s_suppkey = 1;` | OK, rowcount=1（ Rows matched: 1  Changed: 1  Warnings: 0） |
| 13 | 窗口2 |  | `SELECT MIN(s_suppkey) FROM e09_supplier WHERE s_nationkey = 5;` | MIN(s_suppkey) = 2 |
| 14 | 窗口2 | ③ 更新被锁的行：阻塞约 3 s 后 1205 | `UPDATE e09_supplier SET s_acctbal = s_acctbal + 0.01 WHERE s_suppkey = <上一步的 MIN>;` | **光标停住（阻塞）**；2.9 s 后返回：**ERROR 1205**: Lock wait timeout exceeded; try restarting transaction |
| 15 | 窗口2 | ④ 同一行的另一列：同样互斥 | `UPDATE e09_supplier SET s_comment = 'other column' WHERE s_suppkey = <同上>;` | **光标停住（阻塞）**；2.9 s 后返回：**ERROR 1205**: Lock wait timeout exceeded; try restarting transaction |
| 16 | 窗口2 | ⑤ 普通读不加锁：不阻塞（MVCC） | `SELECT s_acctbal, s_comment FROM e09_supplier WHERE s_suppkey = <同上>;` | [s_acctbal, s_comment] (4032.68,  slyly bold instructions. idle dependen)（1 行） |
| 17 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_supplier WHERE s_suppkey > 2000;`<br>`UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment;` |  |
