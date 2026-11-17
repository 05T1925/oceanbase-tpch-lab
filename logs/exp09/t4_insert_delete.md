# t4_insert_delete · T4 多条 insert/delete：自动提交 vs 显式事务（指导书 §2.1.4）

- 目的：e09_customer 中 c_acctbal < -990 的客户（23 个）：查询 → 插入一个余额 -995 的新客户 → 删除它 → 再查询；先在自动提交模式、再在显式事务中各做一遍；s2 在插入之后、删除之前查询，观察中间状态是否对外可见。
- 运行：13:01:56.704 ～ 13:01:57.530（宿主机 2026-11-17） ｜ harness 1.1（scripts/txn_harness.py + txn_scenarios.py）｜ pymysql 1.2.4 ｜ 服务器 5.7.25-OceanBase_CE-v4.2.1.7 ｜ 管理连接 CONNECTION_ID=3221501019
- 约定：所有会话 `autocommit=True`（pymysql 显式设置），事务一律显式 `START TRANSACTION`；**客户端时间**=宿主机时钟；**NOW(6) 前/后**=服务器时钟，由该会话的旁路连接在语句执行前后各取一次（不进入被测事务）。阻塞时长取客户端 `perf_counter` 差值，括号内为服务端 NOW(6) 差值。
- 生成文件：本文件（时序表 + 人工复现步骤）、同名 `.log`（原始结果）、`sql/exp09/t4_insert_delete_session1.sql`、`sql/exp09/t4_insert_delete_session2.sql`

## 会话

| 会话 | 人工复现窗口 | CONNECTION_ID | 旁路连接 | 用户 | @@autocommit | @@transaction_isolation（连接时） | 角色 |
|---|---|---|---|---|---|---|---|
| s1 | 窗口1 | 3221501020 | 3221501021 | root@% | 1 | READ-COMMITTED | 执行 查询→插入→删除→查询 |
| s2 | 窗口2 | 3221501022 | 3221501023 | root@% | 1 | READ-COMMITTED | 独立会话：观察中间状态 |

## 准备（管理连接，自动提交；把本场景用到的 e09_ 行重置为已知值）

- `DELETE FROM e09_customer WHERE c_custkey > 30000` → OK, rowcount=0
- `UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment` → OK, rowcount=0

## 时序表

| # | 客户端时间 | 会话 | 说明 | 语句 / 动作 | NOW(6) 前 | NOW(6) 后 | 结果 | 耗时 / 阻塞 | 预期 | 核对 |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | 13:01:57.282 | s1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:01:57.279831 | 13:01:57.283127 | [conn_id, ac, iso, srv_now] (3221501020, 1, READ-COMMITTED, 2026-11-17 13:01:57.282041)（1 行） | 0.002 s  |  |  |
| 2 | 13:01:57.287 | s2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now` | 13:01:57.285396 | 13:01:57.288723 | [conn_id, ac, iso, srv_now] (3221501022, 1, READ-COMMITTED, 2026-11-17 13:01:57.286556)（1 行） | 0.002 s  |  |  |
| 3 | 13:01:57.292 | s1 | (1) 自动提交模式 Step1 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990` | 13:01:57.289833 | 13:01:57.331371 | [n, total] (23, -22866.19)（1 行） | 0.040 s  | = 23 | ✔ |
| 4 | 13:01:57.338 | s1 | Step2 插入（立即提交） | `INSERT INTO e09_customer (c_custkey, c_name, c_address, c_nationkey, c_phone, c_acctbal, c_mktsegment, c_comment) VALUES (30001, 'Customer#000030001', 'p4 t4 addr', 0, '10-000-000-0001', -995.00, 'BUILDING', 'p4 t4 insert/delete')` | 13:01:57.335775 | 13:01:57.348872 | OK, rowcount=1 | 0.011 s  | 影响 1 行 | ✔ |
| 5 | 13:01:57.352 | s2 | 中间状态对外可见 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990` | 13:01:57.349974 | 13:01:57.356507 | [n, total] (24, -23861.19)（1 行） | 0.004 s  | = 24 | ✔ |
| 6 | 13:01:57.359 | s1 | Step3 删除（立即提交） | `DELETE FROM e09_customer WHERE c_custkey = 30001` | 13:01:57.357610 | 13:01:57.368568 | OK, rowcount=1 | 0.010 s  | 影响 1 行 | ✔ |
| 7 | 13:01:57.372 | s1 | Step4 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990` | 13:01:57.370723 | 13:01:57.376181 | [n, total] (23, -22866.19)（1 行） | 0.004 s  | = 23 | ✔ |
| 8 | 13:01:57.379 | s1 | (2) 显式事务 | `START TRANSACTION` | 13:01:57.378335 | 13:01:57.381551 | OK, rowcount=0 | 0.002 s  |  |  |
| 9 | 13:01:57.385 | s1 | Step1 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990` | 13:01:57.383720 | 13:01:57.390259 | [n, total] (23, -22866.19)（1 行） | 0.005 s  | = 23 | ✔ |
| 10 | 13:01:57.394 | s1 | Step2 插入（未提交） | `INSERT INTO e09_customer (c_custkey, c_name, c_address, c_nationkey, c_phone, c_acctbal, c_mktsegment, c_comment) VALUES (30001, 'Customer#000030001', 'p4 t4 addr', 0, '10-000-000-0001', -995.00, 'BUILDING', 'p4 t4 insert/delete')` | 13:01:57.392434 | 13:01:57.395748 | OK, rowcount=1 | 0.002 s  | 影响 1 行 | ✔ |
| 11 | 13:01:57.399 | s1 | 本事务内看得到 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990` | 13:01:57.396822 | 13:01:57.404581 | [n, total] (24, -23861.19)（1 行） | 0.006 s  | = 24 | ✔ |
| 12 | 13:01:57.407 | s2 | 中间状态对外不可见（隔离性） | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990` | 13:01:57.405675 | 13:01:57.432177 | [n, total] (23, -22866.19)（1 行） | 0.025 s  | = 23 | ✔ |
| 13 | 13:01:57.436 | s1 | Step3 删除 | `DELETE FROM e09_customer WHERE c_custkey = 30001` | 13:01:57.434376 | 13:01:57.436595 | OK, rowcount=1 | 0.002 s  | 影响 1 行 | ✔ |
| 14 | 13:01:57.440 | s1 | Step4 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990` | 13:01:57.438803 | 13:01:57.444253 | [n, total] (23, -22866.19)（1 行） | 0.004 s  | = 23 | ✔ |
| 15 | 13:01:57.447 | s1 |  | `COMMIT` | 13:01:57.445342 | 13:01:57.457405 | OK, rowcount=0 | 0.010 s  |  |  |
| 16 | 13:01:57.460 | s2 | 提交后 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990` | 13:01:57.458497 | 13:01:57.463931 | [n, total] (23, -22866.19)（1 行） | 0.004 s  | = 23 | ✔ |

## 自动小结

- 预期核对：12 ✔ / 0 ✘
- 场景结束时各会话 ROLLBACK：s1 → OK, rowcount=0；s2 → OK, rowcount=0
- 清理（管理连接）：`DELETE FROM e09_customer WHERE c_custkey > 30000` → OK, rowcount=0；`UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment` → OK, rowcount=0
- 观察要点：两种方式最终结果相同（指导书的结论只到这一步）；区别在中间状态：自动提交时插入的行曾对其他会话可见，显式事务中从未可见。

## 人工复现步骤（供截图）

开 2 个 Git Bash 窗口，在 `Experiment/lab` 下分别执行 窗口1：`bash scripts/ob_sql.sh`；窗口2：`bash scripts/ob_sql.sh`。每个窗口先执行对应 SQL 文件开头的身份查询，再**按下表步骤号**逐条粘贴执行（不要整份粘贴）。obclient 的 autocommit 默认就是 1，与 harness 一致。

| 步骤 | 窗口 | 说明 | 执行 | 应看到（harness 实测） |
|---|---|---|---|---|
| 0 | 窗口1 | 准备数据（自动提交） | `DELETE FROM e09_customer WHERE c_custkey > 30000;`<br>`UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment;` |  |
| 1 | 窗口1 | 窗口1 身份：CONNECTION_ID / autocommit / 隔离级别 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501020, 1, READ-COMMITTED, 2026-11-17 13:01:57.282041)（1 行） |
| 2 | 窗口2 | 窗口2 身份 | `SELECT CONNECTION_ID() AS conn_id, @@autocommit AS ac, @@transaction_isolation AS iso, NOW(6) AS srv_now;` | [conn_id, ac, iso, srv_now] (3221501022, 1, READ-COMMITTED, 2026-11-17 13:01:57.286556)（1 行） |
| 3 | 窗口1 | (1) 自动提交模式 Step1 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990;` | [n, total] (23, -22866.19)（1 行） |
| 4 | 窗口1 | Step2 插入（立即提交） | `INSERT INTO e09_customer (c_custkey, c_name, c_address, c_nationkey, c_phone, c_acctbal, c_mktsegment, c_comment) VALUES (30001, 'Customer#000030001', 'p4 t4 addr', 0, '10-000-000-0001', -995.00, 'BUILDING', 'p4 t4 insert/delete');` | OK, rowcount=1 |
| 5 | 窗口2 | 中间状态对外可见 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990;` | [n, total] (24, -23861.19)（1 行） |
| 6 | 窗口1 | Step3 删除（立即提交） | `DELETE FROM e09_customer WHERE c_custkey = 30001;` | OK, rowcount=1 |
| 7 | 窗口1 | Step4 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990;` | [n, total] (23, -22866.19)（1 行） |
| 8 | 窗口1 | (2) 显式事务 | `START TRANSACTION;` | OK, rowcount=0 |
| 9 | 窗口1 | Step1 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990;` | [n, total] (23, -22866.19)（1 行） |
| 10 | 窗口1 | Step2 插入（未提交） | `INSERT INTO e09_customer (c_custkey, c_name, c_address, c_nationkey, c_phone, c_acctbal, c_mktsegment, c_comment) VALUES (30001, 'Customer#000030001', 'p4 t4 addr', 0, '10-000-000-0001', -995.00, 'BUILDING', 'p4 t4 insert/delete');` | OK, rowcount=1 |
| 11 | 窗口1 | 本事务内看得到 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990;` | [n, total] (24, -23861.19)（1 行） |
| 12 | 窗口2 | 中间状态对外不可见（隔离性） | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990;` | [n, total] (23, -22866.19)（1 行） |
| 13 | 窗口1 | Step3 删除 | `DELETE FROM e09_customer WHERE c_custkey = 30001;` | OK, rowcount=1 |
| 14 | 窗口1 | Step4 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990;` | [n, total] (23, -22866.19)（1 行） |
| 15 | 窗口1 |  | `COMMIT;` | OK, rowcount=0 |
| 16 | 窗口2 | 提交后 | `SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990;` | [n, total] (23, -22866.19)（1 行） |
| 末 | 窗口1 | 清理 | `DELETE FROM e09_customer WHERE c_custkey > 30000;`<br>`UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment;` |  |
