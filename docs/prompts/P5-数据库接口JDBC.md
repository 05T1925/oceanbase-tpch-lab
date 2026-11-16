# P5 · 第 5 章 数据库接口（指导书 05 v1.0，选 JDBC）

> **执行顺序：第 5 个阶段**（报告章序第 5 章）。本阶段负载轻（Java 客户端，不压数据库），可以和其他阶段并行或用来填空档。
> 执行前必读：`_通用约定.md`、`lab/ENV.md`、指导书 `实验指导书-05 OceanBase数据库接口-23-v1.0.pdf` 全文。

## 取舍
- 指导书要求 JDBC/ODBC 二选一 → 选 **JDBC**（宿主机已装 JDK 21）。
- 指导书 1.3/1.4 中"TD-LTE / LTE 网络数据库"是旧版遗留，本实验数据源为 **TPC-H 库 `tpch_2024212936`**，在 notes 中说明。
- 指导书 2.2 的"ODBC 示例"实为 MySQL C API（libmysqlclient），不是 ODBC；在原理部分点明二者区别即可，不必实现。

## 任务卡

### T1 环境与驱动
- 确认 `java -version`/`javac -version`；检查是否有 Maven（`mvn -v`），**没有就不用 Maven**，用 `javac` + `lib/*.jar`。
- 驱动二选一并写明理由：MySQL Connector/J 8.x（`com.mysql.cj.jdbc.Driver`，URL `jdbc:mysql://127.0.0.1:2881/tpch_2024212936`）或 OceanBase Connector/J（`com.oceanbase.jdbc.Driver`，URL `jdbc:oceanbase://…`）。指导书推荐的 5.1.47 与 JDK 21 搭配较旧，若选用需说明。
- 写 `java/fetch_driver.sh`：从 Maven Central 下载指定版本 jar 到 `java/lib/`（`.gitignore` 已忽略），并打印 SHA-1/SHA-256 供核对。
- 用户名格式 `root@test`（直连 2881，不带集群名）；密码取 ENV.md。
- 写 `java/build.sh`、`java/run.sh`（Windows 下 classpath 分隔符为 `;`，在 Git Bash 中注意转义/引号）。

### T2 应用程序（Java，300～500 行，代码风格清晰、有注释）
以 TPC-H 为业务背景的控制台程序，例如 `TpchJdbcDemo`，按编号依次演示（每步打印标题、SQL、结果、耗时、影响行数）：
1. **连接与元数据**：`DriverManager.getConnection`；打印 `DatabaseMetaData`（产品名/版本、驱动名/版本、URL、用户）、默认 autoCommit、默认隔离级别。
2. **参数化查询**：`PreparedStatement` 查询"某国家、余额区间内的客户"及"某客户最近 N 笔订单"，用 `ResultSetMetaData` 动态打印列名与类型。
3. **增删改**（在副本 `e05_customer` 上，程序启动时若不存在则 `CREATE TABLE … LIKE` + `INSERT … SELECT`，或只建空表再插几行）：INSERT、UPDATE、DELETE 各一次，打印影响行数并回查验证。
4. **事务**：`setAutoCommit(false)`，做一个"两个客户之间余额转账"的多语句事务；一次正常 `commit`，一次中途出错触发 `rollback`，回查证明原子性。
5. **批处理**：`addBatch/executeBatch` 插入 1000 行 vs 逐条插入 1000 行，比较耗时（可加 `rewriteBatchedStatements=true` 再比一次），说明原因。
6. **异常处理**：故意触发主键冲突、外键违反（若副本带 FK）或语法错误，打印 `SQLException` 的 SQLState、ErrorCode、Message。
7. **（推荐）SQL 注入对照**：拼接字符串的 `Statement` vs `PreparedStatement`，输入 `' OR '1'='1` 观察差异。
8. 资源释放统一用 try-with-resources。
- 程序结束时清理或保留 `e05_` 表需写明；**不得**修改金表。

### T3 运行与证据
- 运行输出保存到 `logs/exp05/run_<时间>.log`（`run.sh` 里 tee）。
- 截图清单 5～8 条：编译命令与成功、程序完整运行输出（分段）、事务回滚证明、批处理对比、异常输出、obclient 中回查数据。

### T4 notes/exp05.md
- 原理：嵌入式 SQL（静态/动态）与 API 方式；JDBC 体系结构（应用 → DriverManager → Driver → MySQL 协议 → OBServer:2881，可画 Mermaid 图）；ODBC 体系结构（驱动管理器 unixODBC 等）及与 JDBC 的异同；C API 不等于 ODBC。
- 配置过程、遇到的问题（如用户名格式、时区/SSL 参数、驱动版本）及处理。
- 每个演示步骤的结果与分析；小结要点。

## 验收标准
- [ ] 驱动可一键下载、程序可一键编译运行（README 写清命令）。
- [ ] 8 个演示点（第 7 点推荐）均有真实输出日志。
- [ ] 事务回滚、批处理对比有数据支撑。
- [ ] 未修改金表；`git status` 中无 jar/class 文件；提交 `P4: exp05 JDBC demo`。

## 交付
按 `_通用约定.md` I 节输出 P5 工作报告。
