# 第 5 章 · JDBC 驱动对照：MySQL Connector/J 8.4.0 vs OceanBase Connector/J 2.4.19

> 由 `scripts/exp05_compare.py` 从两份运行日志生成，勿手改。同一份程序代码，只有 URL 前缀不同（`jdbc:mysql://` / `jdbc:oceanbase://`）。
> - MySQL Connector/J：`logs/exp05/run_mysql_20261117_142056.log`  
>   `-- run.sh | 2026-11-17 14:20:56 +0800 | driver=mysql (lib/mysql-connector-j-8.4.0.jar) | url=jdbc:mysql://127.0.0.1:2881/tpch_2024212936?characterEncoding=utf8 | user=root@test | password=****** | main=exp05.TpchJdbcDemo | args=--keep`
> - OceanBase Connector/J：`logs/exp05/run_oceanbase_20261117_142304.log`  
>   `-- run.sh | 2026-11-17 14:23:04 +0800 | driver=oceanbase (lib/oceanbase-client-2.4.19.jar) | url=jdbc:oceanbase://127.0.0.1:2881/tpch_2024212936?characterEncoding=utf8 | user=root@test | password=****** | main=exp05.TpchJdbcDemo | args=`

## 1 连接与元数据

| 项 | MySQL Connector/J 8.4.0 | OceanBase Connector/J 2.4.19 | 一致 |
|---|---|---|---|
| `env.drivers` | [com.mysql.cj.jdbc.Driver] | [com.oceanbase.jdbc.Driver] | ✘ 不同 |
| `meta.product` | MySQL 5.7.25 | OceanBase 4.2.1.7 | ✘ 不同 |
| `meta.driver` | MySQL Connector/J mysql-connector-j-8.4.0 (Revision: 1c3f5c149e0bfe31c7fbeb24e2d260cd890972c4) | OceanBase Connector/J 2.4.19 | ✘ 不同 |
| `meta.user` | root@172.17.0.1 | root@test | ✘ 不同 |
| `server.version` | 5.7.25-OceanBase_CE-v4.2.1.7 | 5.7.25-OceanBase_CE-v4.2.1.7 | ✔ |
| `server.user` | root@172.17.0.1 | root@172.17.0.1 | ✔ |
| `meta.defaultIsolation` | REPEATABLE_READ | REPEATABLE_READ | ✔ |
| `default.isolation` | READ_COMMITTED | READ_COMMITTED | ✔ |
| `default.autocommit` | true | true | ✔ |
| `meta.supportsRU` | true | false | ✘ 不同 |
| `user_without_tenant` | tenant=sys | tenant=sys | ✔ |
| `user_without_tenant.test_pwd` | 42000/1045 | 42000/1045 | ✔ |

## 2 隔离级别设置
先设 SERIALIZABLE，再 `setTransactionIsolation(READ_UNCOMMITTED)`。

| 项 | MySQL Connector/J 8.4.0 | OceanBase Connector/J 2.4.19 | 一致 |
|---|---|---|---|
| `iso.ru` | SQLException 0A000/1235 | SQLSyntaxErrorException 42000/-1 | ✘ 不同 |
| `iso.after_ru` | SERIALIZABLE | SERIALIZABLE | ✔ |

## 3 业务结果（两驱动应完全一致）

| 项 | MySQL Connector/J 8.4.0 | OceanBase Connector/J 2.4.19 | 一致 |
|---|---|---|---|
| `q1.JAPAN` | 42 rows, sumkey=44039, sumbal=317128.81 | 42 rows, sumkey=44039, sumbal=317128.81 | ✔ |
| `q1.GERMANY` | 34 rows, sumkey=24290, sumbal=246941.34 | 34 rows, sumkey=24290, sumbal=246941.34 | ✔ |
| `q2.orders_of_10` | 22 | 22 | ✔ |
| `date.order1` | 2019-01-02 / getDate=2019-01-02 / LocalDate=2019-01-02 | 2019-01-02 / getDate=2019-01-02 / LocalDate=2019-01-02 | ✔ |
| `crud.insert` | 3 | 3 | ✔ |
| `crud.update_multi` | 617 rows, delta=30850.00 | 617 rows, delta=30850.00 | ✔ |
| `crud.update_noop_returns` | 10 | 10 | ✔ |
| `crud.delete` | 2 + 84 (expect 84) | 2 + 84 (expect 84) | ✔ |
| `crud.final_rows` | 29917 | 29917 | ✔ |
| `txn.(a)` | 3:7498.12->6998.12, 2:121.65->621.65, sumDelta=0.00 | 3:7498.12->6998.12, 2:121.65->621.65, sumDelta=0.00 | ✔ |
| `txn.(b)` | 3:6998.12->6998.12, 45:9983.38->9983.38, sumDelta=0.00 | 3:6998.12->6998.12, 45:9983.38->9983.38, sumDelta=0.00 | ✔ |
| `txn.(b')` | 3:6998.12->6998.12, 99999:null->null, sumDelta=0.00 | 3:6998.12->6998.12, 99999:null->null, sumDelta=0.00 | ✔ |
| `txn.(c)` | 3:6998.12->6498.12, 45:9983.38->9983.38, sumDelta=-500.00 | 3:6998.12->6498.12, 45:9983.38->9983.38, sumDelta=-500.00 | ✔ |
| `inject.statement.normal` | 1 | 1 | ✔ |
| `inject.statement.bad` | 30000 | 30000 | ✔ |
| `inject.prepared.bad` | 0 | 0 | ✔ |
| `inject.serverps.bad` | 0 | 0 | ✔ |
| `rmw.rc` | attempts=1, final=8294.07 | attempts=1, final=8294.07 | ✔ |
| `rmw.rr` | attempts=2, final=6889.74 | attempts=2, final=6889.74 | ✔ |

## 4 异常：异常类 / SQLState / ErrorCode

| 编号 | 场景 | MySQL Connector/J | OceanBase Connector/J | SQLState、ErrorCode 一致 | 异常类一致 |
|---|---|---|---|---|---|
| E01 | 主键重复（插入 c_custkey = 1） | `SQLIntegrityConstraintViolationException` 23000 / 1062 | `SQLIntegrityConstraintViolationException` 23000 / 1062 | ✔ | ✔ |
| E02 | NOT NULL 违例（c_name = NULL） | `SQLIntegrityConstraintViolationException` 23000 / 1048 | `SQLIntegrityConstraintViolationException` 23000 / 1048 | ✔ | ✔ |
| E03 | 数据过长（c_phone 21 字符 > CHAR(15)） | `MysqlDataTruncation` 22001 / 1406 | `OceanBaseDataTruncation` 22001 / 1406 | ✔ | ✘ |
| E04 | CHECK 违例（余额改为 20000） | `SQLException` HY000 / 3819 | `SQLTransientConnectionException` HY000 / 3819 | ✔ | ✘ |
| E05 | 外键违例：子表引用不存在的父行 | `SQLIntegrityConstraintViolationException` 23000 / 1452 | `SQLIntegrityConstraintViolationException` 23000 / 1452 | ✔ | ✔ |
| E06 | 外键违例：删除仍被引用的父行 | `SQLIntegrityConstraintViolationException` 23000 / 1451 | `SQLIntegrityConstraintViolationException` 23000 / 1451 | ✔ | ✔ |
| E07 | 服务端语法错误：execute("SELEC 1") | `SQLSyntaxErrorException` 42000 / 1064 | `SQLSyntaxErrorException` 42000 / 1064 | ✔ | ✔ |
| E08 | 同一错句改用 executeQuery("SELEC 1") | `SQLException` S1009 / 0 | `SQLSyntaxErrorException` 42000 / 1064 | ✘ | ✘ |
| E09 | 表不存在 | `SQLSyntaxErrorException` 42S02 / 1146 | `SQLSyntaxErrorException` 42S02 / 1146 | ✔ | ✔ |
| E10 | 列不存在 | `SQLSyntaxErrorException` 42S22 / 1054 | `SQLSyntaxErrorException` 42S22 / 1054 | ✔ | ✔ |
| E11 | setTransactionIsolation(READ_UNCOMMITTED) | `SQLException` 0A000 / 1235 | `SQLSyntaxErrorException` 42000 / -1 | ✘ | ✘ |
| E12 | 密码错误 | `SQLSyntaxErrorException` 42000 / 1045 | `SQLSyntaxErrorException` 42000 / 1045 | ✔ | ✔ |
| E13 | 库名写成指导书的 tpc | `SQLSyntaxErrorException` 42000 / 1049 | `SQLSyntaxErrorException` 42000 / 1049 | ✔ | ✔ |
| E14 | 语句超时：SELECT SLEEP(11)，会话默认 10 s | `SQLException` HY000 / 4012 | `SQLTransientConnectionException` HY000 / 4012 | ✔ | ✘ |
| E15 | 驱动超时：setQueryTimeout(1) 后 SELECT SLEEP(3) | `MySQLTimeoutException` null / 0 | `SQLTimeoutException` 70100 / 1317 | ✘ | ✘ |
| E16 | 锁等待超时（c 更新被 v 锁住的 5 号） | `MySQLTransactionRollbackException` 40001 / 1205 | `SQLTransientConnectionException` HY000 / 1205 | ✘ | ✘ |
| E17 | 死锁：会话 v 被选为牺牲者 | `MySQLTransactionRollbackException` 40001 / 1213 | `SQLTransientConnectionException` HY000 / 1213 | ✘ | ✘ |
| E18 | 牺牲者（会话 v）随后 commit() | `MySQLTransactionRollbackException` 40000 / 6002 | `SQLTransactionRollbackException` 40000 / 6002 | ✔ | ✘ |
| E19 | RR 下更新快照后已被他人修改的行 | `SQLException` 25000 / 6235 | `SQLInvalidAuthorizationSpecException` 25000 / 6235 | ✔ | ✘ |

## 5 批处理 4 档（1000 行，3 次中位数）
①autocommit 逐条；②一个事务逐条；③executeBatch 不改写；④③+rewriteBatchedStatements=true；④'④+autocommit。

| 项 | MySQL Connector/J 8.4.0 | OceanBase Connector/J 2.4.19 | 一致 |
|---|---|---|---|
| `batch.m3.returns` | len=1000 {1=1000} | len=1000 {1=1000} | ✔ |
| `batch.m4.returns` | len=1000 {-2=1000} | len=1000 {-2=1000} | ✔ |
| `batch.m5.returns` | len=1000 {-2=1000} | len=1000 {-2=1000} | ✔ |
| `batch.m1` | median=15067.2 ms; runs=[15067.2, 11891.8, 15414.6]; stmts=1000; txs=1000; commits=0; avg_us=362 | median=11740.2 ms; runs=[11686.1, 12480.2, 11740.2]; stmts=1000; txs=1000; commits=0; avg_us=401 | 计时不同（正常）；语句/事务/COMMIT 数 ✔ |
| `batch.m2` | median=1352.4 ms; runs=[1352.4, 1373.1, 1299.8]; stmts=1000; txs=1; commits=1; avg_us=199 | median=1336.8 ms; runs=[1336.8, 1351.7, 1205.3]; stmts=1000; txs=1; commits=1; avg_us=175 | 计时不同（正常）；语句/事务/COMMIT 数 ✔ |
| `batch.m3` | median=1214.7 ms; runs=[1199.1, 1326.6, 1214.7]; stmts=1000; txs=1; commits=1; avg_us=182 | median=1239.6 ms; runs=[1511.9, 1231.9, 1239.6]; stmts=1000; txs=1; commits=1; avg_us=184 | 计时不同（正常）；语句/事务/COMMIT 数 ✔ |
| `batch.m4` | median=63.2 ms; runs=[65.7, 37.6, 63.2]; stmts=1; txs=1; commits=1; avg_us=34584 | median=57.2 ms; runs=[63.6, 57.2, 46.4]; stmts=1; txs=1; commits=1; avg_us=8647 | 计时不同（正常）；语句/事务/COMMIT 数 ✔ |
| `batch.m5` | median=44.1 ms; runs=[42.0, 47.5, 44.1]; stmts=1; txs=1; commits=0; avg_us=19388 | median=42.1 ms; runs=[62.5, 42.1, 34.5]; stmts=1; txs=1; commits=0; avg_us=4931 | 计时不同（正常）；语句/事务/COMMIT 数 ✔ |

