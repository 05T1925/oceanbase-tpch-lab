# P5 · 第 5 章 数据库接口（指导书 05 v1.0，选 JDBC）

> **执行顺序：第 5 个阶段**（报告章序第 5 章，本章编号 exp05，副本前缀 `e05_`）。
> 执行前必读：`_通用约定.md`（C、D、H 节）、`lab/ENV.md`（§2～§3 连接信息、§7、§12）、基线 `01` §9 的 E1、E14、E18（已更正）、**E19、E20**、`notes/exp09.md` 的"失败类型 × 影响范围"总表、指导书 `实验指导书-05 OceanBase数据库接口-23-v1.0.pdf` 全文。
> 预计 2～3 小时。负载轻，但**宿主空闲内存常只有 0.5～2 GB**：JVM 一律 `-Xmx256m`，不要同时跑别的重任务。

## 取舍（已定）
- 指导书要求 JDBC / ODBC **二选一** → 选 **JDBC**（宿主机 JDK 21.0.10、Maven 3.9.16 均已就绪）。
- 指导书 1.3/1.4 的"TD-LTE / LTE 网络数据库"是旧版遗留，数据源为 TPC-H 库 `tpch_2024212936`。
- 指导书 2.2 的"ODBC 示例"实为 MySQL C API（libmysqlclient），不是 ODBC；在原理部分点明二者区别即可，**不实现**。
- 构建方式：**`javac` + `java/lib/*.jar`**（透明、一条命令、无需 `~/.m2` 下载插件）。若你认为 Maven 更好，可以改用，但要在报告里说明理由，且 `pom.xml` 钉死版本。

## 审查窗口预探结论（2026-11-17，空库 `test` 临时表，已删除；详见基线 E20）

| # | 结论 | 对本章的影响 |
|---|---|---|
| 1 | Maven Central 可直接下载；**MySQL Connector/J 8.4.0**（`com.mysql:mysql-connector-j:8.4.0`，SHA-1 `b1bc0f47bcad26ad5f9bceefb63fcb920d868fca`）与 **OceanBase Connector/J 2.4.19**（`com.oceanbase:oceanbase-client:2.4.19`，SHA-1 `ff471325103e1413c4296f46ce6da9973d15fe68`）都能连上 4.2.1.7，中文读写正常 | **主驱动用 Connector/J 8.4.0**（指导书同系列；8.4 是 LTS；指导书的 5.1.47 早已停止维护）。OceanBase 驱动作为**对照**（见 T5） |
| 2 | URL：`jdbc:mysql://127.0.0.1:2881/tpch_2024212936?characterEncoding=utf8`；用户 `root@test`，密码见 ENV.md。Connector/J 的 `DatabaseMetaData` 报 **"MySQL 5.7.25"**、用户 `root@172.17.0.1`（经 Docker 网桥）；OB 驱动报 "OceanBase 4.2.1.7"、`root@test` | 元数据演示要同时打 `SELECT VERSION()`，并解释为什么驱动看到的是 5.7.25 |
| 3 | `setTransactionIsolation(READ_UNCOMMITTED)`：Connector/J → 服务端 **1235 / SQLState 0A000**；OB 驱动 → **驱动本地拒绝**（ErrorCode −1，42000，未发到服务器）。两者失败后级别都保持原值；SERIALIZABLE / RR / RC 正常 | 与 P4 的"RU 是拒绝不是映射"一致；做成驱动对照的一行 |
| 4 | **autocommit 下逐条 INSERT 1000 行约 12.6～15.2 s（每行约 13～15 ms）；`addBatch` + `rewriteBatchedStatements=true` 只要 56～88 ms**，返回数组全为 −2（`SUCCESS_NO_INFO`） | 批处理是本章最有说服力的数据。按 T4 做 **4 档对照**，把"提交开销"和"网络往返开销"拆开 |
| 5 | Connector/J 对 `executeQuery("SELEC 1")` **在客户端就拒绝**（S1009，ErrorCode 0，没发到服务器）；OB 驱动发到服务器得 1064 | 演示服务端语法错误要用 `execute()`；"驱动端错误 vs 服务端错误"本身是一个分析点（ErrorCode=0 一般是驱动端） |
| 6 | 错误映射：1062 → `SQLIntegrityConstraintViolationException`/23000（两驱动一致）；3819、4012 在 Connector/J 是普通 `SQLException`/HY000，在 OB 驱动被归为 **`SQLTransientConnectionException`**（易被误当成"连接问题、可重连重试"）；`setQueryTimeout(1)` → Connector/J `MySQLTimeoutException`（客户端取消），OB 驱动 `SQLTimeoutException` 1317/70100 | 异常处理按 **ErrorCode + SQLState** 判断，不要只靠异常类名——用这组数据说明 |
| 7 | `SELECT SLEEP(11)` 在 10.01 s 报 **4012**（会话 `ob_query_timeout` 默认 10 s，JDBC 连接同样受限） | 程序里若有扫大表的查询，连接建立后先 `SET ob_query_timeout = 600000000`（会话级） |
| 8 | `setAutoCommit(false)` 事务中一条语句 1062 失败后，**其余语句照常生效并可提交**（与 P4 T1 一致：语句级回滚） | 转账演示必须在 `catch` 里**显式 `rollback()`**；再演示"忘了 rollback 直接 commit → 半笔转账"的反例（T3） |

## 任务卡

### T1 环境与驱动
1. 留证 `java -version`、`javac -version`（`logs/exp05/t1_env.log`）。
2. `java/fetch_driver.sh`：从 Maven Central 下载上表两个 jar 到 `java/lib/`（已被 `.gitignore` 忽略），同时下载 `.sha1` 并**比对**，不一致即失败退出；打印文件大小与 SHA-1。版本号写死在脚本里。
3. `java/build.sh`：`javac -encoding UTF-8 -d java/out …`；`java/run.sh <mysql|oceanbase> [参数]`：
   - classpath 分隔符在 Windows 的 java 下是 `;`（Git Bash 中整个 `-cp` 加引号，预探已验证 `-cp "out;lib/x.jar"` 可用）；
   - JVM 参数固定 `-Xmx256m -Dfile.encoding=UTF-8 -Dstdout.encoding=UTF-8`（否则中文日志可能乱码）；
   - 输出 `tee` 到 `logs/exp05/run_<driver>_<yyyymmdd_HHMMSS>.log`，日志首行写时间、驱动、URL（**密码打码**）。
4. 连接参数集中放一处（如 `java/src/.../Db.java` 或 `java/db.properties`）；密码从 ENV.md 的现有值读取即可，不新增凭据。

### T2 应用程序 `TpchJdbcDemo`（Java，约 400～700 行，清晰注释，try-with-resources）
控制台程序，按编号依次演示；每步打印**标题、SQL（带参数值）、结果、影响行数、耗时**。覆盖指导书要求的"查询、插入、删除、更新"：
1. **连接与元数据**：`DriverManager.getConnection`（不写 `Class.forName`，说明 JDBC 4 的 ServiceLoader 自动注册）；打印 `DatabaseMetaData`（产品名/版本、驱动名/版本、URL、用户）+ `SELECT VERSION(), CURRENT_USER(), DATABASE(), CONNECTION_ID()`；默认 autoCommit、默认隔离级别（`getTransactionIsolation()` 与 `@@transaction_isolation` 并列）。
2. **参数化查询**：`PreparedStatement` 做 2～3 个有业务意义的查询，例如"某国家、余额区间内的供应商"、"某客户最近 N 笔订单及其明细数"、"某零件的 4 家供应商与成本"；用 `ResultSetMetaData` 动态打印列名与 JDBC 类型。**结果先对照 obclient 或基线**（预期值见基线 §3 / notes/exp01、exp03，选能对上的参数）。
   - 读一列 DATE（如订单 1 的 `o_orderdate`）并与 obclient 输出对照，证明没有时区偏移。
3. **增删改**（只在副本 `e05_customer` 上；程序启动时幂等准备：`DROP TABLE IF EXISTS` → `CREATE TABLE e05_customer LIKE customer` → `INSERT … SELECT`，注意 E14：LIKE 不复制外键）：INSERT、UPDATE、DELETE 各至少一次，打印影响行数并回查验证。
4. **事务**：两客户之间的余额转账（同一事务内一扣一加）。三个版本：
   - (a) 正常 `commit`，回查两边余额与总和不变；
   - (b) 中途出错（如第二条 UPDATE 违反你在副本上加的 CHECK，或转给不存在的客户、检查影响行数=0 时主动抛错）→ `catch` 中 `rollback()`，回查两边都没变；
   - (c) **反例**：同样出错，但 `catch` 里吞掉异常然后 `commit()` → 回查出现"半笔转账"，总和改变。用预探结论 8 解释为什么 OB 不会替你回滚整个事务。
5. **批处理（4 档对照，同一张空表 `e05_batch`，每档 1000 行，各跑 3 次取中位数）**：
   - ① autocommit=true 逐条 `executeUpdate`；
   - ② autocommit=false 逐条 `executeUpdate`，最后一次 `commit`；
   - ③ `addBatch/executeBatch`，不加 `rewriteBatchedStatements`；
   - ④ ③ + `rewriteBatchedStatements=true`。
   - 解释：①→② 的差 ≈ 1000 次提交（每次提交要等 clog 落盘，单机单副本）；②→③ 看驱动是否真的批量发送；③→④ 是改写成多值 INSERT。可用 `GV$OB_SQL_AUDIT` 按 `query_sql LIKE 'INSERT INTO e05_batch%'` 统计各档实际收到的语句条数作佐证（选做，但很有说服力）。
6. **异常处理**：主键冲突、CHECK 违例（在副本上加一个 CHECK）、外键违反（选做，副本若无外键可另建一对小表）、服务端语法错误（用 `execute()`）、会话超时 4012（`SELECT SLEEP(11)`，可只在 T5 对照里跑一次）；统一打印 **异常类名、SQLState、ErrorCode、Message**，并写一个按 ErrorCode 分类的小工具方法。
7. **SQL 注入对照**：按客户名查询，拼接字符串的 `Statement` vs `PreparedStatement`，输入 `' OR '1'='1`：前者返回全部行（只打印 COUNT 和前 3 行），后者 0 行。附打印实际发送的 SQL 文本。
8. （选做）**RR 下并发更新的 6235 重试**：两个线程/两个连接在 RR 下更新同一行，后提交者遇 6235 → 按"重试整个事务"的方式处理。P4 已证明 6235 是语句级，重试策略要写清楚。
- 程序结束时**删除全部 `e05_` 表**（或保留并在 notes 写明原因，收尾必须清掉）。**不得**修改金表。

### T3 运行与证据
- 主驱动完整运行一次（日志 `run_mysql_*.log`）。
- 每个演示步骤在日志里有清晰分隔（`==== [5.x] 标题 ====`），notes 引用日志行号或分隔标题。
- 关键结论要有服务端旁证：转账回查、批处理行数、注入对照的 COUNT，必要时 `bash scripts/run_sql.sh` 写一个 `sql/exp05/verify_*.sql` 在 obclient 侧复核。

### T4 驱动对照（推荐，成本很低）
- 同一程序用 `run.sh oceanbase` 再跑一次（`jdbc:oceanbase://…`），生成"Connector/J vs OceanBase Connector/J"对照表：元数据、RU 设置、异常类与 SQLState/ErrorCode、`executeQuery` 拼错 SQL、`setQueryTimeout` 机制、批处理 4 档耗时。只需一份代码，用 URL 前缀区分；不要为第二个驱动改业务逻辑。

### T5 notes/exp05.md（按 F 模板；**每个 4.x 小节写齐五个标签：需求理解 / SQL / 结果 / 分析 / 与指导书差异**）
- 原理：嵌入式 SQL（静态/动态）与 API 方式；JDBC 体系结构（应用 → DriverManager → Driver → MySQL 协议 → OBServer:2881，本环境无 ODP，可画 Mermaid 图）；JDBC 四类驱动；ODBC 体系结构（驱动管理器 + 驱动）及与 JDBC 的异同；**C API ≠ ODBC**。
- 配置过程与问题：用户名 `root@test`（直连不带集群名；只写 `root` 会登录到 sys 租户）、驱动版本选择、编码参数、classpath 分隔符。
- 每个演示步骤的结果与分析；附 A 指导书 05 勘误表（四要素：原写法 / 问题 / 我的做法 / 实测依据），至少包含：
  - `package OceanBase;` 却用 `java OceanBase` 运行（应在上级目录 `java OceanBase.OceanBase`，否则 NoClassDefFoundError——可实测）；
  - 用户名 `root` 不带租户 → 直连时进 sys 租户；库名 `tpc`；
  - 示例不幂等：`CREATE TABLE` 无 `IF NOT EXISTS`、表无主键，第二次运行报错且查询结果出现重复行；
  - 异常全部 `printStackTrace` 后继续执行，`GetConnection` 失败返回 null 会导致后续 NPE；Statement/ResultSet 不关闭；
  - `Class.forName` 在 JDBC 4 后不再必要；URL 示例末尾多一个反引号；`insert … values (1,1)` 把整数插入 VARCHAR 依赖隐式转换；
  - 5.1.47 驱动早已停止维护；"TD-LTE"遗留；"ODBC 示例"实为 C API。
- §6 小结要点【待本人改写】按指导书 §1.6 的四问组织（重要问题 / 如何处理 / 收获 / 建议）。

### T6 收尾
- 证据矩阵：替换第 5 章的示例/占位行（若有），按 notes 小节逐行追加；路径全部真实存在。
- 截图清单 S5-1～S5-8（终端里跑 `run.sh` 即可截，命令写成可直接复制）：编译成功、元数据、参数化查询、转账回滚、反例半笔转账、批处理 4 档、注入对照、驱动对照表。
- `bash scripts/clean_copies.sh --dry-run` 无 `e05_` 残留；`bash scripts/check_gold.sh` PASS。
- `git status` 中无 jar / class；提交 `P5: exp05 JDBC demo`（可有阶段中间提交）。
- `evidence/screenshots/` 下出现的用户新截图、`SCREENSHOTS_TODO.md` 的勾选：**不要修改**，单独提交为 `evidence: screenshots (user)`。

## 验收标准
- [ ] `java/fetch_driver.sh`（含 SHA-1 比对）、`build.sh`、`run.sh` 一键可用，README 写清命令。
- [ ] 演示 1～7 均有真实输出日志；转账三版本、批处理 4 档、注入对照有数据支撑。
- [ ] 驱动对照表（T4）有两份运行日志支撑（若不做须写明理由）。
- [ ] notes/exp05.md 每个 4.x 小节五标签齐全；勘误表覆盖上面列出的条目。
- [ ] `e05_` 清理干净，`check_gold.sh` PASS；`git status` 干净、无 jar/class；未修改金表、未改全局参数。

## 交付
按 `_通用约定.md` I 节输出 P5 工作报告。
