# 第5章 数据库接口（对应指导书 05《OceanBase 数据库接口》v1.0，选做 JDBC）

> 素材来源：
> - 程序：`java/src/exp05/TpchJdbcDemo.java`（演示主程序）、`Db.java`（连接参数与建连）、`SqlErrors.java`（按 ErrorCode 分类异常）、`Out.java`（输出与机读汇总）；连接参数只在 `java/db.properties` 一处。
> - 脚本：`java/fetch_driver.sh`（下载驱动并比对 SHA-1）、`java/build.sh`、`java/run.sh <mysql|oceanbase>`、`java/guide/run_guide.sh`（指导书示例实测）、`scripts/exp05_compare.py`（两驱动对照表）。
> - 日志：主驱动完整运行 `logs/exp05/run_mysql_20261117_142056.log`（下称"主日志"，带 `--keep`），对照驱动 `logs/exp05/run_oceanbase_20261117_142304.log`（下称"OB 日志"），对照表 `logs/exp05/driver_compare.md`；obclient 侧复核 `logs/exp05/verify_after_run.log`、`verify_queries.log`。日志按 `==== [5.x] 标题 ====` 分节，下文用"主日志 [5.4] L267"这样的写法引用节与行号。

## 1 实验目的
1. 了解数据库应用编程的两类方式（嵌入式 SQL 与调用级 API），理解 JDBC / ODBC 的体系结构与工作过程。
2. 掌握 JDBC 驱动的获取、校验与配置（驱动版本、URL、用户名格式、classpath、编码），能连上 OceanBase 的 MySQL 租户。
3. 用 Java 编写访问 TPC-H 库的程序，完成查询、插入、删除、更新，并正确使用参数化语句、事务、批处理与资源释放。
4. 学会按 ErrorCode + SQLState 处理 SQLException，区分"语句级失败"与"事务级失败"，理解为什么必须在 catch 里显式回滚。
5. 认识驱动差异：同一程序换用 MySQL Connector/J 与 OceanBase Connector/J，比较元数据、异常映射与批处理行为。

## 2 实验环境
- 数据库：OceanBase CE 4.2.1.7（Docker 单机 mini 模式，容器 `oblab`），业务租户 `test`，用户 `root@test`，库 `tpch_2024212936`，端口只绑 `127.0.0.1:2881`，**无 ODP（obproxy）**，程序直连 OBServer（ENV.md §2～§4）。
- 客户端：Windows 11 + Git Bash；**JDK 21.0.10（Microsoft Build of OpenJDK）**，`javac` 同版本；Maven 3.9.16 已安装但未使用（`logs/exp05/t1_env.log`）。
- 驱动（Maven Central 下载，SHA-1 三方比对通过，`logs/exp05/fetch_driver.log`）：
  - 主驱动 **MySQL Connector/J 8.4.0**（`com.mysql:mysql-connector-j:8.4.0`，SHA-1 `b1bc0f47bcad26ad5f9bceefb63fcb920d868fca`，2 533 399 B）；
  - 对照驱动 **OceanBase Connector/J 2.4.19**（`com.oceanbase:oceanbase-client:2.4.19`，SHA-1 `ff471325103e1413c4296f46ce6da9973d15fe68`，1 179 679 B）。
- JVM 参数固定 `-Xmx256m -Dfile.encoding=UTF-8 -Dstdout.encoding=UTF-8 -Dstderr.encoding=UTF-8`。宿主空闲物理内存：主日志开头 1.01 GiB、批处理前 0.52 GiB；OB 日志开头 0.49 GiB、批处理前 0.58 GiB（程序用 `OperatingSystemMXBean` 读取）。
- 数据保护：写操作只在 `e05_customer`、`e05_batch`、`e05_fk_parent`、`e05_fk_child`、`e05_customer_t1`（指导书示例用）上进行，阶段末全部删除；金表只读。

## 3 实验内容与要求
指导书 §1.3～§1.5 要求：配置 JDBC 或 ODBC（二选一）；用高级语言编程，经接口访问数据库，执行查找、增加、删除、更新；§1.6 写实验总结。本章的取舍：

| 项 | 做法 | 理由 |
|---|---|---|
| 接口 | **JDBC**（Java） | 二选一；本机已有 JDK 21。指导书 §2.2 的"ODBC 示例"实为 MySQL C API，只在原理部分说明，不实现 |
| 数据源 | TPC-H 库 `tpch_2024212936` | 指导书 §1.3/§1.4 的"TD-LTE / LTE 网络数据库"是旧版遗留 |
| 驱动 | Connector/J 8.4.0 为主、OceanBase Connector/J 2.4.19 对照 | 指导书推荐的 5.1.47 早已停止维护；8.4 是 LTS；对照驱动成本低、结论有价值 |
| 构建 | `javac` + `java/lib/*.jar`（不用 Maven） | 透明、一条命令、不需要下载 Maven 插件；编译期只依赖 JDK 的 `java.sql`，驱动只在运行期进 classpath |
| 程序 | 一个控制台程序按 5.0～5.10 顺序演示：元数据、参数化查询、增删改、转账三版本、批处理 4 档、异常分类、SQL 注入、并发重试 | 覆盖指导书要求的四类操作，并把事务、异常、性能、安全这些"接口编程真正要注意的问题"做成有数据的对照 |
| 超出要求的部分 | 驱动对照（T4）、6235 重试（选做）、指导书示例程序实测（勘误取证） | 前两项任务卡推荐/选做；第三项为勘误表提供实测依据 |

`TpchJdbcDemo.java` 为 1003 行，超过任务卡"约 400～700 行"的估计：每个演示都附带了独立会话回查、服务端事务视图与 SQL 审计取证，异常演示做了 19 个用例。工具代码已拆到 `Db`/`Out`/`SqlErrors` 三个类。

## 4 实验步骤与结果

### 4.1 原理：嵌入式 SQL、调用级接口与 JDBC / ODBC 体系结构
- 需求理解：指导书 §1.2 与 §1.5 步骤 1 要求自学 ODBC、JDBC 的体系结构、工作原理、数据访问过程和主要 API，并理解静态 / 动态嵌入式 SQL 的区别。
- SQL：不涉及（原理）。与本章程序的对应：`Db.open()` → `DriverManager.getConnection`；各演示中的 `PreparedStatement`、`ResultSet`、`commit/rollback`。
- 结果：
  - **两类编程方式**：
    - 嵌入式 SQL（ESQL）：SQL 写在宿主语言源程序里，由**预编译器**改写成函数调用。静态 ESQL 的语句结构在编译期确定（只有宿主变量的值在运行期传入），可以在编译 / 绑定阶段做语法检查和优化（DB2 的 BIND、Oracle Pro*C）；动态 ESQL 在运行期拼出语句文本再 `PREPARE`/`EXECUTE`。
    - 调用级接口（CLI）：不需要预编译器，程序直接调用库函数，把 SQL 文本作为字符串参数交给驱动，本质上都是"动态 SQL"——ODBC、JDBC 都属于这一类。JDBC 的 `PreparedStatement` 先给出带 `?` 的语句结构、运行时再绑定参数，效果接近静态 SQL 的"结构固定、值可变"，也是防注入的关键（4.9）。
  - **JDBC 体系结构**（本环境无 ODP，驱动直连 OBServer）：
    ```mermaid
    flowchart LR
      A[应用 TpchJdbcDemo<br/>只依赖 java.sql 接口] --> B[DriverManager<br/>ServiceLoader 自动注册驱动]
      B -->|jdbc:mysql://| C[MySQL Connector/J 8.4.0<br/>com.mysql.cj.jdbc.Driver]
      B -->|jdbc:oceanbase://| D[OceanBase Connector/J 2.4.19<br/>com.oceanbase.jdbc.Driver]
      C -->|MySQL 客户端/服务器协议<br/>TCP 127.0.0.1:2881| E[Docker 端口映射]
      D --> E
      E --> F[OBServer 4.2.1.7<br/>test 租户 MySQL 模式]
    ```
    应用只面向 `java.sql` 的接口（`Connection`、`Statement`、`PreparedStatement`、`ResultSet`、`DatabaseMetaData`）编程；`DriverManager` 根据 URL 前缀挑选驱动；驱动把调用翻译成 MySQL 线路协议发给 OBServer。`java/build.sh` 编译时 classpath 里**没有任何驱动 jar** 也能编译通过，说明应用代码与具体驱动解耦（`logs/exp05/build.log`）。
  - **JDBC 四类驱动**：Type 1 JDBC-ODBC 桥（JDK 8 起已移除）；Type 2 本地 API（Java 调用数据库厂商的 C 客户端库）；Type 3 网络协议（经中间件服务器转发）；Type 4 纯 Java、直接实现数据库线路协议。本章两个驱动都是 **Type 4**：jar 中本地库文件 0 个、class 分别 1078 / 423 个，`META-INF/services/java.sql.Driver` 分别登记 `com.mysql.cj.jdbc.Driver` 与 `com.oceanbase.jdbc.Driver`（`logs/exp05/t1_env.log`）；运行时 `DriverManager.drivers()` 列出的正是这个类（主日志 [5.0] L13～L14）。
  - **ODBC 体系结构**：应用 → **驱动管理器**（Windows 的 ODBC Driver Manager、Linux 的 unixODBC）→ 各数据库的 ODBC 驱动 → 数据源；连接通过 DSN（`odbc.ini`）或连接串描述。与 JDBC 的异同：两者都是"统一 API + 可插拔驱动"，`SQLConnect`/`SQLExecDirect`/`SQLFetch` 对应 `getConnection`/`execute`/`next`；ODBC 是 C 语言接口、跨语言，JDBC 是 Java 接口；ODBC 需要单独安装驱动管理器并配置 DSN，JDBC 的"驱动管理器"就是 JDK 里的 `DriverManager`，驱动随 jar 进 classpath 即可。
  - **C API ≠ ODBC**：指导书 §2.2 的示例调用的是 `mysql_library_init`、`mysql_real_connect`、`mysql_query`、`mysql_store_result`——这是 MySQL / MariaDB 客户端库（libmysqlclient / `mariadb-devel`）的**原生 C API**，直接绑定一种数据库，没有驱动管理器、没有 DSN，也不使用任何 `SQL*` ODBC 函数。它在分类上相当于 JDBC 的"Type 4 驱动本身"，而不是 ODBC 接口。
- 分析：接口层的核心价值是"应用与数据库解耦"：本章同一份程序只换 URL 前缀就能跑在两个驱动上（4.11），正是这种解耦的体现。但解耦只到 API 层——异常类、元数据、批处理优化等行为仍取决于驱动（4.11 的对照表），写可移植程序要以 ErrorCode / SQLState 和规范行为为准。
- 与指导书差异：①§2.2 标题"ODBC 接口访问"实为 MySQL C API，正文介绍了 unixODBC 却没有用到；②§1.2 说静态 ESQL 的语句"绑定在数据库上形成包（packet）"，应为"包（package）/ 访问计划"，packet 是网络报文的意思。

### 4.2 环境配置：驱动获取与校验、编译与运行脚本（任务卡 T1）
- 需求理解：指导书 §2.1.1～§2.1.2 要求安装 JDK、下载 Connector/J 并配置 CLASSPATH。本章改为脚本化：一条命令下载并校验驱动、一条命令编译、一条命令运行，且 jar 不入库。
- SQL：不涉及。命令：`bash java/fetch_driver.sh` → `bash java/build.sh` → `bash java/run.sh <mysql|oceanbase> [--keep] [--steps=…]`。
- 结果：
  - `fetch_driver.sh`：版本与 SHA-1 写死在脚本里；从 `repo1.maven.org` 下载 jar 及其 `.sha1`，要求"钉死值 = 远端 .sha1 = 本地 sha1sum"三者一致，否则删除下载文件并退出 1。两个 jar 均 OK（`logs/exp05/fetch_driver.log`）。`java/lib/` 与 `*.jar` 已在 `.gitignore` 中。
  - `build.sh`：`javac -encoding UTF-8 --release 21 -Xlint:all -d out/main …`，4 个源文件、11 个 class，**0 警告**；同时把 `java -version`、`javac -version`、宿主内存、jar 的 SHA-1 写入 `logs/exp05/t1_env.log`。
  - `run.sh`：classpath 写成 `-cp "out/main;lib/<驱动>.jar"`（Windows 版 java 的分隔符是 `;`，整串加引号避免被 Git Bash 当作命令分隔符）；日志首行记录时间、驱动、URL、用户，**密码打码**（主日志 L1）。
  - **编码参数的必要性**（`logs/exp05/encoding_probe.log`）：同一程序、同一行输出，只加 `-Dfile.encoding=UTF-8` 时 stdout 的字节是 `ca b1 bc e4`（GBK 的"时间"），按 UTF-8 解码失败；再加 `-Dstdout.encoding=UTF-8` 后是 `e6 97 b6 e9 97 b4`（UTF-8）。原因：JDK 18 起 `file.encoding` 默认 UTF-8（JEP 400），但控制台输出用 `stdout.encoding`，其默认值取自本机 `native.encoding = GBK`（主日志 [5.0] L8）。
- 分析：
  - 驱动来自公共仓库，校验 SHA-1 是供应链安全的最低要求；把版本钉死在脚本里，任何人复现都拿到同一个二进制。
  - 不用 Maven 的理由：本章只有 2 个运行期依赖、0 个编译期依赖，`javac` 一条命令最透明；Maven 首次运行还要下载编译插件，在受限网络下反而更脆弱。
  - `-Xmx256m`：OB 运行时宿主空闲内存常只有 0.5～1 GB，限制堆上限可避免 JVM 按物理内存的 1/4 预留过多；本程序完整运行（含 3 万行结果集遍历）在此限制下无 OOM。
- 与指导书差异：①推荐的 Connector/J 5.1.47 已停止维护，且指导书给的安装文档链接是 8.1 版手册，前后不一致；②`export CLASSPATH=…:$CLASSPATH` 是 Linux 写法，Windows 上分隔符为 `;`；`mysql-connector-java 5.1.47.jar` 路径中间缺一个连字符；③把驱动写进 `~/.bashrc` 的全局 CLASSPATH 会影响所有 Java 程序，本章改为每次运行用 `-cp` 显式指定。

### 4.3 连接与元数据（程序 5.1）
- 需求理解：建立连接并打印驱动视角（`DatabaseMetaData`）与服务端视角（`SELECT VERSION()…`）的身份信息、默认的自动提交与隔离级别；说明用户名格式；逐级设置隔离级别，看 READ UNCOMMITTED 的处理。
- SQL：`DriverManager.getConnection(url, "root@test", 密码)`（不调用 `Class.forName`）；`SELECT VERSION(), CURRENT_USER(), USER(), DATABASE(), CONNECTION_ID()`；`SHOW TENANT`；`SELECT @@autocommit, @@transaction_isolation, @@ob_query_timeout, @@character_set_*, @@time_zone…`；`setTransactionIsolation` 依次设 SERIALIZABLE → READ_UNCOMMITTED → REPEATABLE_READ → READ_COMMITTED。
- 结果（主日志 [5.1] L18～L98；OB 日志同节）：

  | 项 | Connector/J 8.4.0 | OceanBase Connector/J 2.4.19 |
  |---|---|---|
  | 驱动注册 | 未调用 `Class.forName`，`DriverManager.drivers()` 已有 `com.mysql.cj.jdbc.Driver` | 同理有 `com.oceanbase.jdbc.Driver` |
  | `getDatabaseProductName / Version` | **MySQL / 5.7.25** | **OceanBase / 4.2.1.7**（但 major.minor 仍报 5.7） |
  | `getUserName` | **root@172.17.0.1** | **root@test** |
  | 服务端 `VERSION()` / `CURRENT_USER()` / `USER()` | `5.7.25-OceanBase_CE-v4.2.1.7` / `root@%` / `root@172.17.0.1` | 相同 |
  | `SHOW TENANT` | `test` | `test` |
  | `@@character_set_results` | **NULL** | utf8mb4 |
  | 默认 autoCommit / 实际隔离级别 | true / READ_COMMITTED | 相同 |
  | `getDefaultTransactionIsolation()` | **REPEATABLE_READ**（与实际不符） | **REPEATABLE_READ**（与实际不符） |
  | `supportsTransactionIsolationLevel(RU)` | true | false |
  | `setTransactionIsolation(READ_UNCOMMITTED)` | 服务端拒绝：`SQLException 0A000 / 1235 isolation level is not supported` | **驱动本地拒绝**：`SQLSyntaxErrorException 42000 / -1`（未发到服务器） |
  | RU 失败后的级别 | 仍为 SERIALIZABLE（`@@transaction_isolation` 同） | 仍为 SERIALIZABLE |

  - 用户名对照（L67～L83）：`root` + 空密码 + 库 `oceanbase` → 连接成功，`SHOW TENANT` = **sys**，`CURRENT_USER()` = `root@%`；`root` + test 租户的密码 → `1045 Access denied`（SQLState 42000）。两驱动相同。
  - 建立连接耗时：Connector/J 541.7 ms，OB 驱动 325.6 ms（单次测量；日志标签写"建立主会话耗时"，实际计时包含主会话与回查会话两次建连，以及驱动类加载和握手）。
- 分析：
  - **为什么 Connector/J 看到的是 "MySQL 5.7.25"**：OB 的 MySQL 模式在握手包里报的服务器版本串是 `5.7.25-OceanBase_CE-v4.2.1.7`，Connector/J 只认 MySQL 协议，产品名固定写 MySQL、版本号取版本串开头的数字；OB 驱动认识这个后缀，于是报 OceanBase 4.2.1.7，但 `getDatabaseMajorVersion/MinorVersion` 仍按 MySQL 兼容版本给 5.7。**要知道真实版本，应查 `SELECT VERSION()`。**
  - **`root@172.17.0.1`**：Connector/J 的 `getUserName()` 实际执行 `SELECT USER()`，返回服务端看到的"用户@客户端地址"。宿主机经 Docker 端口映射连进容器，源地址是 Docker 网桥网关 172.17.0.1；OB 驱动直接返回连接时给的用户名字符串。
  - **用户名必须带租户**：OB 一个集群多租户，直连 OBServer 时用 `用户@租户` 指明租户（经 ODP 时再加 `#集群名`）；只写 `root` 默认进 sys 租户。本环境 sys 的 root 是空密码，所以"能连上但进错租户"——这比报错更危险，程序看到的是另一套库。
  - **元数据不可全信**：两个驱动的 `getDefaultTransactionIsolation()` 都返回 REPEATABLE_READ（MySQL 的默认值，驱动硬编码），而 OB test 租户实际默认 READ_COMMITTED；`supportsTransactionIsolationLevel(RU)` 在 Connector/J 返回 true，实际设置却被拒。判断真实状态要用 `getTransactionIsolation()`（会向服务端查询）或直接查 `@@transaction_isolation`。
  - RU 的结论与第 9 章一致：是**拒绝**而非"映射为 RC"——从 SERIALIZABLE 出发设 RU 失败后仍是 SERIALIZABLE（基线 E18 更正、E20③）。两驱动的区别在于拒绝发生在哪里：Connector/J 把语句发给服务端由 OB 报 1235；OB 驱动事先知道 OB 不支持，在本地抛出 ErrorCode = −1 的异常。
  - `@@character_set_results = NULL` 是 Connector/J 的有意设置（让服务端不做结果转换，由驱动按连接字符集解码），中文读写不受影响（4.5）。
- 与指导书差异：①示例 `GetConnection("root", "12345678")` 只写 `root`，而它自己在 §2.1.3.1 写明用户名格式为"用户@租户#集群名"，前后矛盾；②示例先 `Class.forName("com.mysql.jdbc.Driver")`，JDBC 4.0（Java 6）起不再需要；在 8.4.0 下这个旧类名仍存在，但会打印弃用警告（4.12）。

### 4.4 参数化查询与 ResultSetMetaData（程序 5.2）
- 需求理解：用 `PreparedStatement` 做 2～3 个有业务意义的查询，用 `ResultSetMetaData` 动态打印列名与类型；结果先与 obclient / 基线对照；读一列 DATE 检查有无时区偏移。
- SQL：（`?` 处为参数）
  - Q1 某国家余额高于给定值的供应商：`SELECT s.s_suppkey, s.s_name, n.n_name, s.s_acctbal FROM supplier s JOIN nation n ON s.s_nationkey = n.n_nationkey WHERE n.n_name = ? AND s.s_acctbal > ? ORDER BY s.s_acctbal DESC, s.s_suppkey`，同一个 PreparedStatement 先后绑定 (JAPAN, 5000.00)、(GERMANY, 5000.00)；
  - Q2 客户 10 的订单数，以及最近 5 笔订单各有几条明细：`… WHERE o.o_custkey = ? GROUP BY … ORDER BY o.o_orderdate DESC, o.o_orderkey DESC LIMIT ?`；
  - Q3 零件 32 的全部供应商与成本：`… FROM partsupp ps JOIN supplier s … WHERE ps.ps_partkey = ? ORDER BY ps.ps_supplycost`；
  - DATE：`SELECT o_orderdate, CAST(o_orderdate AS CHAR) FROM orders WHERE o_orderkey = ?`；
  - obclient 复核：`sql/exp05/verify_queries.sql`。
- 结果（主日志 [5.2] L99～L174；`logs/exp05/verify_queries.log`）：

  | 查询 | JDBC（两驱动相同） | obclient | 基线 |
  |---|---|---|---|
  | Q1 JAPAN | 42 行，Σs_suppkey = 44039，Σs_acctbal = 317128.81；最高 1614 号 9896.02 | 42 / 44039 / 317128.81，前 5 行相同 | 03-Q17-1：42 家 ✔ |
  | Q1 GERMANY | 34 行，Σs_suppkey = 24290，Σs_acctbal = 246941.34 | 34 / 24290 / 246941.34 | — |
  | Q2 客户 10 订单数 | 22 | 22 | 07-2.3.4：22 单 ✔ |
  | Q2 最近 5 单 | 66695（2021-06-26，2 条明细）、324740（3）、1127620（6）、68579（6）、440964（4） | 完全相同 | — |
  | Q3 零件 32 | 4 行：533 109.34、33 406.03、1033 747.14、1533 856.09；ps_availqty 全为 1 | 相同 | 每件 4 家（§1）；availqty 全 1（A5）✔ |
  | 订单 1 的 o_orderdate | getString / getDate / getObject / getObject(LocalDate) 都是 2019-01-02，getTimestamp = 2019-01-02 00:00:00.0 | 2019-01-02 | §1 ✔ |

  ResultSetMetaData（Q1、Q2 首次执行时打印）：INT → `INTEGER` / `java.lang.Integer`；CHAR(25) → `CHAR` / `String`；DECIMAL(15,2) → `DECIMAL` 15,2 / `BigDecimal`；DATE → `DATE` / `java.sql.Date`；`COUNT(*)` → `BIGINT` / `Long`。JVM 时区 Asia/Shanghai，服务端 `@@time_zone = +08:00`（容器系统时区 +00:00）。
- 分析：
  - 金额一律用 `BigDecimal` 读写（`setBigDecimal`/`getBigDecimal`），避免第 2 章实验 B 看到的 DOUBLE 累加误差（E7）。
  - Q1 的同一个 PreparedStatement 换参数执行两次，第二次只花 5.4 ms（第一次 18.3 ms，含首次解析和计划生成；OB 驱动 15.7 / 3.8 ms），体现了"语句结构固定、参数可变"。注意两个驱动默认都是**客户端预处理**（参数在驱动里转义后拼成文本发出，见 4.9 的审计），服务端仍逐次解析，但 OB 有计划缓存（参数化后命中同一计划）。
  - **DATE 没有时区偏移**：DATE 是"日历日"，不带时区；`getDate()` 返回 JVM 时区当天零点的 `java.sql.Date`（epoch ms 1546358400000 = 2019-01-02 00:00 +08:00），打印出来仍是同一天。真正会受时区影响的是 TIMESTAMP 与"服务端时区 ≠ JVM 时区"的组合；本环境服务端 +08:00、JVM Asia/Shanghai 一致。推荐用 `getObject(i, LocalDate.class)` 读 DATE，语义最清楚。
- 与指导书差异：指导书示例只用 `Statement` 拼常量 SQL、`rs.getString` 按列名取值，没有参数化查询与元数据的内容（属于本章扩展）。

### 4.5 增删改（程序 5.3，副本 e05_customer）
- 需求理解：在副本上执行 INSERT、UPDATE、DELETE 各至少一次，打印影响行数，并用**另一个会话**回查验证；副本准备要幂等，并注意 E14（`LIKE` 不复制外键）。
- SQL：（主日志 [5.3] L175～L263）
  - 幂等准备：`DROP TABLE IF EXISTS e05_customer` → `CREATE TABLE e05_customer LIKE customer` → `INSERT INTO e05_customer SELECT * FROM customer` → `ALTER TABLE e05_customer ADD CONSTRAINT ck_e05_customer_acctbal CHECK (c_acctbal BETWEEN -1000 AND 10000)`；
  - INSERT：同一个 PreparedStatement 插入 30001～30003（含中文地址与备注）；
  - UPDATE ①单行 `SET c_acctbal = c_acctbal + ?, c_comment = ? WHERE c_custkey = ?`；②多行"BUILDING 细分市场中余额为负的客户每人补贴 50"：`SET c_acctbal = c_acctbal + ? WHERE c_mktsegment = ? AND c_acctbal < 0`；③值不变的更新 `SET c_mktsegment = c_mktsegment WHERE c_custkey BETWEEN 1 AND 10`；
  - DELETE ①删 30002、30003；②"删除从未下过单且余额低于 −900 的客户"：`DELETE FROM e05_customer WHERE c_acctbal < ? AND NOT EXISTS (SELECT 1 FROM orders o WHERE o.o_custkey = e05_customer.c_custkey)`（子查询只读金表 orders）。
- 结果：
  - 准备：30000 行（665 ms）、加 CHECK 503 ms；副本约束只有 `PRIMARY` 与新加的 CHECK，**没有外键**（E14）；行数与余额合计 30000 / 133753560.27，与金表基线一致。
  - INSERT 3 次各影响 1 行；回查中文完整，`CHAR_LENGTH(c_comment) = 20`、`LENGTH = 40`（备注中 10 个汉字 / 全角标点 × 3 字节 + 10 个 ASCII）。
  - UPDATE ①影响 1 行（30001 余额 100.00 → 350.50）；②执行前同条件 617 行 / −297248.65（与金表一致），影响 **617** 行，全表合计增加 **30850.00 = 50.00 × 617**；③`executeUpdate` 返回 **10**。
  - DELETE ①影响 2 行；②执行前同条件计数 84，实际删除 **84** 行；最终 29917 行 = 30000 + 3 − 2 − 84。
  - obclient 复核（`logs/exp05/verify_after_run.log`）：29917 行、合计 133863773.42（= 程序 5.3 结束时的 133864213.42 再经 5.4～5.8 的 −500 +20 +40）；30001 的备注为 `已更新：JDBC 单行 UPDATE`（18 字符 / 30 字节，前 3 字的 HEX `E5B7B2 E69BB4 E696B0` 是 UTF-8 编码）；同一条"值不变"的 UPDATE 在 obclient 中回显 `Query OK, 0 rows affected` + `Rows matched: 10  Changed: 0`。
- 分析：
  - **JDBC 的 `executeUpdate` 返回值默认是"匹配行数"**：两驱动都默认 `useAffectedRows=false`，握手时设置 `CLIENT_FOUND_ROWS` 标志，服务端于是返回找到的行数（10）而不是实际改变的行数（0）。业务上用返回值判断"记录是否存在"（如 4.6 的转账）正需要这种语义；若要区分"改了没有"，可加 URL 参数 `useAffectedRows=true`。
  - 多行 UPDATE 的增量与 `影响行数 × 50` 精确相等，DELETE 前先用同一条件计数再删，都是"先写出预期、再执行、再核对"的做法。
  - 回查都由独立会话 `v` 完成：能被另一个会话读到，说明自动提交模式下每条语句执行完即已提交。
- 与指导书差异：指导书示例在一个**无主键**的新表上 `insert … values (1,1)`（把整数插进 VARCHAR 列，依赖隐式转换），且不回查、不打印影响行数；本章用金表副本做有业务含义的增删改，并逐项核对。

### 4.6 事务：转账的三个版本（程序 5.4）
- 需求理解：两个客户之间转账（同一事务内一扣一加）：(a) 正常提交，总和不变；(b) 中途出错，`catch` 中 `rollback()`，两边都不变；(c) 反例——同样出错，但 `catch` 里吞掉异常后 `commit()`，出现"半笔转账"。用 OB 的语句级回滚解释原因。
- SQL：`setAutoCommit(false)` → `UPDATE e05_customer SET c_acctbal = c_acctbal - ? WHERE c_custkey = ?`（扣款，检查影响行数 = 1）→ `UPDATE … + ? …`（加款，检查影响行数 = 1）→ `commit()`；出错时按版本 `rollback()` 或 `commit()`；`finally` 恢复 `setAutoCommit(true)`。副本上的 CHECK 规定余额在 [−1000, 10000]，客户 45 余额 9983.38，再转入 500 必然越界。每步之前、之后都由独立会话 v 回查，并查 `GV$OB_TRANSACTION_SCHEDULERS` 看主会话的事务。
- 结果（主日志 [5.4] L264～L337；OB 日志相同）：

  | 版本 | 操作 | 关键现象 | 转账前 → 后 | 合计变化 |
  |---|---|---|---|---|
  | (a) | 3 → 2 转 500 | 扣款后事务 `tx_id=1066…` `IMPLICIT_ACTIVE`；此时 v 读 3 号仍是 7498.12（未提交不可见）；commit 成功 | 3：7498.12 → 6998.12；2：121.65 → 621.65 | **0.00** |
  | (b) | 3 → 45 转 500 | 加款报 `3819 check constraint violated`；**出错后事务仍是同一个 tx_id、IMPLICIT_ACTIVE**；catch 中 rollback | 3、45 都不变 | **0.00** |
  | (b') | 3 → 99999 转 500 | 加款影响 0 行 → 程序抛 `SQLException(SQLState 02000)`；catch 中 rollback | 3 不变 | **0.00** |
  | (c) | 同 (b)，吞掉异常后 commit | 3819 后 commit **成功、无任何报错** | 3：6998.12 → **6498.12**；45：9983.38 不变 | **−500.00** |

  最终（v 回查与 obclient 复核一致）：2 = 621.65，3 = 6498.12，45 = 9983.38。
- 分析：
  - **为什么 OB 不替你回滚整个事务**：第 9 章总表①已实测，CHECK 违例 3819 是**语句级**错误——只撤销失败的那条 UPDATE，事务还在，之前成功的扣款仍在事务里（(b)(c) 中出错前后 tx_id 不变即为证据，预探结论 8 与 P4 T1 一致）。此时提交还是回滚**由应用决定**，数据库无法替应用判断"扣款和加款必须同时成功"。
  - 所以正确的模板是：`try { …; commit(); } catch (SQLException e) { rollback(); throw/处理; } finally { setAutoCommit(true); }`。(c) 的写法在 catch 里"吃掉"异常再提交，等于把半个事务提交了——总账少了 500 元，而且**没有任何报错**，只能靠对账发现。
  - (b') 说明"转给不存在的账户"不是数据库错误（UPDATE 0 行是合法结果），必须由应用检查影响行数并主动失败；这里依赖的正是 4.5 所说的"匹配行数"语义。
  - (a) 中 v 在提交前读不到扣款，是 READ COMMITTED 下"不读未提交数据"的体现；提交后两边同时可见，体现原子性。
- 与指导书差异：指导书示例用默认的自动提交，没有事务演示；`GetConnection` 里打印 `getAutoCommit()`（输出 true）却没有说明其含义（属于本章扩展）。

### 4.7 批处理 4 档对照（程序 5.5）
- 需求理解：同一张空表 `e05_batch`，每档插入 1000 行、各跑 3 次取中位数：①autocommit=true 逐条 `executeUpdate`；②autocommit=false 逐条、最后一次 `commit`；③`addBatch/executeBatch`、不加 `rewriteBatchedStatements`；④③ + `rewriteBatchedStatements=true`。拆开"提交开销"与"网络往返开销"，并用 `GV$OB_SQL_AUDIT` 统计服务端实际收到的语句数作佐证。
- SQL：`CREATE TABLE e05_batch (id INT PRIMARY KEY, k INT NOT NULL, v VARCHAR(64) NOT NULL, amt DECIMAL(12,2) NOT NULL, d DATE NOT NULL)`；插入语句 `INSERT INTO e05_batch (id, k, v, amt, d) VALUES (?, ?, ?, ?, ?)`。口径：客户端 `System.nanoTime()`，从第一条语句发出到 `commit()`/`executeBatch()` 返回；每次运行前由会话 v 清空表；5 档轮流执行（每轮 ①②③④④'）以减少漂移；正式运行前每档预热 100 行（不计时）。③④ 为了只比较"发送方式"，与 ② 一样在一个事务里执行；另补一档 ④'（④ + autocommit=true）。审计按会话 sid + 服务端时间窗统计 `query_sql LIKE 'INSERT INTO e05_batch%'`。
- 结果（主日志 [5.5] L338～L401；OB 日志同节；`logs/exp05/driver_compare.md` §5）：

  | 档 | Connector/J 3 次 (ms) | 中位数 | 每行 | OB 驱动中位数 | 服务端 INSERT 语句 / 事务 / COMMIT 语句 | 服务端单条平均 |
  |---|---|---|---|---|---|---|
  | ① autocommit 逐条 | 15067.2 / 11891.8 / 15414.6 | **15067.2** | 15.07 ms | **11740.2** | 1000 / 1000 / 0 | 360～600 µs |
  | ② 一个事务逐条 | 1352.4 / 1373.1 / 1299.8 | **1352.4** | 1.35 ms | **1336.8** | 1000 / 1 / 1 | 175～216 µs |
  | ③ executeBatch 不改写 | 1199.1 / 1326.6 / 1214.7 | **1214.7** | 1.21 ms | **1239.6** | 1000 / 1 / 1 | 162～223 µs |
  | ④ ③ + rewrite | 65.7 / 37.6 / 63.2 | **63.2** | 0.06 ms | **57.2** | **1** / 1 / 1（affected 1000） | 7.5～34.6 ms（整条） |
  | ④' ④ + autocommit | 42.0 / 47.5 / 44.1 | **44.1** | 0.04 ms | **42.1** | 1 / 1 / 0 | 4.9～24.6 ms（整条） |

  - `executeBatch` 返回数组：③ 为 1000 个 `1`；④、④' 为 1000 个 `-2`（`Statement.SUCCESS_NO_INFO`）。两驱动相同。
  - 提交耗时：②～④ 中客户端 `commit()` 本身 9.6～42.9 ms（两驱动 18 次测量）；而审计里 COMMIT 语句的服务端 elapsed 只有 0.27～2.8 ms。服务端单条平均取自 3 轮审计的范围（两驱动合并）。
  - obclient 复核（`verify_after_run.log`）：Connector/J 那次运行的主会话共收到 **9300** 条单行 INSERT（①②③ 每档预热 100 + 3 × 1000），事务数 3108（① 3100 个 + ②③ 各 4 个）；rewrite 会话共 **8** 条 INSERT、6200 行，语句长度 4918～50725 字节——一条语句装下 1000 行。
- 分析：
  - **①→②（15.07 → 1.35 ms/行）≈ 1000 次提交的代价**：两档发出的语句数相同，差别只在 ① 每条语句都是一个独立事务（审计：1000 个事务、0 条 COMMIT 语句——自动提交在服务端隐式完成）。每次提交要等事务日志（clog）持久化后才返回，单机单副本、数据卷在 WSL2 的虚拟磁盘上，每次约 12～14 ms；单独测的 `commit()` 9.6～42.9 ms 与之同量级。审计里的 elapsed 只有几百微秒，是因为 OB 的提交是异步应答：执行线程把提交交给日志模块后就结束了这条请求的计时，客户端却要等日志落盘的回调。**这是推断**（依据：客户端 commit 9.6～42.9 ms vs 服务端 COMMIT 0.27～2.8 ms），未查到对应的官方说明。
  - **②→③ 几乎没有差别**：两个驱动在不改写时都把 batch 拆成 1000 条语句逐条发送（审计 1000 条），`executeBatch` 只是省了 Java 侧的循环代码，并不减少网络往返。每行约 1.2～1.35 ms 中服务端只占约 0.2 ms，其余约 1.1 ms 是往返开销（宿主机 → Docker Desktop 端口转发 → WSL2 → 容器）。
  - **③→④（1.2 s → 0.06 s，约 20 倍）是改写的效果**：驱动把 1000 组参数拼成一条多值 `INSERT … VALUES (…),(…),…`，服务端只收到 1 条语句，往返从 1000 次降到 1 次。代价是返回值只能给 `SUCCESS_NO_INFO`（不知道每一行的影响行数）。④' 说明改写后只剩一条语句，自动提交与否已无关紧要。
  - 从 ① 到 ④ 约 **240 倍**（Connector/J 15067 / 63）。实际写入场景应当：关闭自动提交、按合理大小分批提交、打开 `rewriteBatchedStatements`。
  - 计时受宿主状态影响（① 的 3 次在 11.9～15.4 s 之间波动，批处理前宿主空闲内存约 0.5 GB），结论依赖的是数量级与审计计数，而不是个别毫秒数。
  - OB 驱动那次运行第 1 轮 ② 的审计只统计到 111 条 INSERT（表内行数仍是 1000）：`GV$OB_SQL_AUDIT` 是内存环形队列（`ob_sql_audit_percentage = 3`），满后从最旧的记录成批淘汰；事后查得审计中最早的记录正是 14:23:23.504，即那一轮 ② 的末尾，该会话现存 7111 条 = 111 + 1000 + 2 × 3000（`logs/exp05/audit_retention.log`）。汇总表的服务端列取第 3 轮，不受影响。改写后的单条 INSERT 长达 50 KB，会加快淘汰。
- 与指导书差异：指导书没有批处理内容（属于本章扩展）。

### 4.8 异常处理：按 ErrorCode + SQLState 分类（程序 5.6）
- 需求理解：构造主键冲突、CHECK 违例、外键违反、服务端语法错误、语句超时等异常，统一打印异常类名、SQLState、ErrorCode、Message，并写一个按 ErrorCode 分类的工具方法；判断每种异常的影响范围和应对方式。
- SQL：19 个用例（主日志 [5.6] L402～L575，汇总表 [5.6b] L665～L687）。外键用两张小表 `e05_fk_parent`/`e05_fk_child`（副本没有外键）；1205、1213 用两个会话构造：v 持有 5 号行锁，c 在 autocommit=false 下先成功改 6 号、再改 5 号（`ob_trx_lock_timeout = 2 s`、`ob_query_timeout = 5 s`）；死锁为 c 改 6 → v 改 7 → c 请求 7（阻塞）→ 0.3 s 后 v 请求 6。分类方法 `SqlErrors.classify()`：先按 ErrorCode 精确匹配，再按 SQLState 类别兜底（08 连接、23 约束、42 语法），ErrorCode 为 0 / −1 视为驱动端错误。
- 结果（两驱动对照见 `logs/exp05/driver_compare.md` §4）：

  | 编号 | 场景 | ErrorCode | Connector/J 异常类 / SQLState | OB 驱动异常类 / SQLState | 影响范围 | 之后连接 |
  |---|---|---|---|---|---|---|
  | E01 | 主键重复 | 1062 | SQLIntegrityConstraintViolation / 23000 | 同 | 语句 | 可用 |
  | E02 | NOT NULL | 1048 | SQLIntegrityConstraintViolation / 23000 | 同 | 语句 | 可用 |
  | E03 | 数据过长 | 1406 | MysqlDataTruncation / 22001 | OceanBaseDataTruncation / 22001 | 语句 | 可用 |
  | E04 | CHECK 违例 | 3819 | SQLException / HY000 | **SQLTransientConnectionException** / HY000 | 语句 | 可用 |
  | E05 | 外键：子表无父行 | 1452 | SQLIntegrityConstraintViolation / 23000 | 同 | 语句 | 可用 |
  | E06 | 外键：父行被引用 | 1451 | SQLIntegrityConstraintViolation / 23000 | 同 | 语句 | 可用 |
  | E07 | `execute("SELEC 1")` | 1064 | SQLSyntaxErrorException / 42000 | 同 | 语句 | 可用 |
  | E08 | `executeQuery("SELEC 1")` | **0** / 1064 | SQLException / **S1009**（驱动端拒绝：不是查询语句） | SQLSyntaxErrorException / 42000（发到服务端） | 客户端 / 语句 | 可用 |
  | E09 | 表不存在 | 1146 | SQLSyntaxErrorException / 42S02 | 同 | 语句 | 可用 |
  | E10 | 列不存在 | 1054 | SQLSyntaxErrorException / 42S22 | 同 | 语句 | 可用 |
  | E11 | 设 READ_UNCOMMITTED | 1235 / **−1** | SQLException / 0A000 | SQLSyntaxErrorException / 42000（驱动本地） | 语句 | 可用 |
  | E12 | 密码错误 | 1045 | SQLSyntaxErrorException / **42000** | 同 | 连接 | — |
  | E13 | 库名 `tpc` | 1049 | SQLSyntaxErrorException / 42000 | 同 | 连接 | — |
  | E14 | `SELECT SLEEP(11)`（默认 10 s） | 4012 | SQLException / HY000，10.01 s | **SQLTransientConnectionException** / HY000 | 语句 | 可用 |
  | E15 | `setQueryTimeout(1)` + `SLEEP(3)` | 0 / 1317 | MySQLTimeoutException / **null**，1.11 s | SQLTimeoutException / 70100，1.12 s | 语句 | 可用 |
  | E16 | 锁等待超时 | 1205 | MySQLTransactionRollbackException / **40001**，2.02 s | **SQLTransientConnectionException** / HY000，2.01 s | **语句**（事务仍在） | 可用 |
  | E17 | 死锁，v 被选为牺牲者 | 1213 | MySQLTransactionRollbackException / 40001 | **SQLTransientConnectionException** / HY000 | **事务** | 可用 |
  | E18 | 牺牲者随后 `commit()` | 6002 | MySQLTransactionRollbackException / 40000 | SQLTransactionRollbackException / 40000 | 事务 | 可用 |
  | E19 | RR 写冲突（4.10） | 6235 | SQLException / 25000 | **SQLInvalidAuthorizationSpecException** / 25000 | 语句（但须重试整个事务） | 可用 |

  - E16：1205 之后主会话的事务仍是同一个 `tx_id`（1070796）、`IMPLICIT_ACTIVE`，它先前对 6 号的 +2 仍在（读到 7640.57，主日志 L523～L545）；耗时 2.02 s，说明生效的是 `ob_trx_lock_timeout`（2 s）而不是语句超时（5 s）。
  - E17/E18：v 后开始事务，被选为牺牲者，c 被阻塞的 UPDATE 随即成功；从 v 发出请求（闭环）到报 1213 约 0.5 s（OB 日志约 0.9 s）；v 随后 `commit()` 得 6002；最终 6、7 号各 +10（胜者 c 的修改），v 的修改全部回滚（obclient 复核 delta 10.00 / 10.00）。
- 分析：
  - **为什么不能按异常类名判断**：同一个服务端错误，两驱动给的异常类常常不同，而且有的类名本身会误导——OB 驱动把 3819、4012、1205、1213 都包成 `SQLTransientConnectionException`（字面意思"暂时性连接问题，可重连重试"），把 6235 包成 `SQLInvalidAuthorizationSpecException`（"授权规格无效"）；Connector/J 把 1205 包成 `MySQLTransactionRollbackException`，但 OB 的锁等待超时只回滚该语句，事务并没有回滚。若按类名写"连接问题就重连""事务回滚就重试"，就会做出错误处理。
  - **SQLState 也不完全可靠**：1205 / 1213 在 Connector/J 是 40001（驱动按自己的映射表改写），在 OB 驱动是服务端原样的 HY000；1045 在 MySQL 是 28000，OB 返回 42000，于是两驱动都把"密码错误"归为 `SQLSyntaxErrorException`。**ErrorCode 来自服务端、两驱动一致**，所以分类以 ErrorCode 为主，SQLState 只做兜底。
  - **ErrorCode = 0（或 −1）通常是驱动端错误**：E08 Connector/J 在客户端就拒绝（`executeQuery` 只能执行返回结果集的语句，它判断 `SELEC 1` 不是查询），E11 OB 驱动本地拒绝 RU，E15 Connector/J 的超时由客户端发起取消。演示服务端语法错误要用 `execute()`。
  - **影响范围决定处理方式**（与第 9 章总表①一致）：约束 / 语法类是语句级，事务仍在，修数据或修 SQL，然后由应用决定提交还是回滚；1205 是语句级，可以稍后重试该语句或回滚整个事务；1213、6002 是事务级，事务已被系统回滚，只能重新执行整个事务；6235 虽然只撤销了这条语句，但快照已过时，也要重试整个事务（4.10）。
  - **新实测**：`ob_trx_lock_timeout` 对 autocommit=false 的隐式事务同样生效（2.02 s 报 1205）。第 9 章的结论"只对显式事务生效"应表述为"只对事务中的语句生效，自动提交的单条语句不受它约束"。
  - 4012 有两种含义（语句超时 / 事务超时），`classify` 用错误信息区分；`setQueryTimeout` 的两种实现：Connector/J 由客户端计时器触发取消（驱动的实现是另开一个连接发送 `KILL QUERY`，本章未在审计中单独取证），异常不带 ErrorCode 与 SQLState；OB 驱动得到服务端的 1317（查询被中断）。两者都在约 1.1 s 返回，连接仍可用。
- 与指导书差异：指导书示例的每个方法都 `catch (Exception e) { e.printStackTrace(); }` 后继续执行，`GetConnection` 失败时返回 null，导致后续一连串 NullPointerException（4.12 实测），程序退出码仍为 0。

### 4.9 SQL 注入对照（程序 5.7）
- 需求理解：按客户名查询，比较字符串拼接的 `Statement` 与 `PreparedStatement`，输入 `' OR '1'='1`：前者返回全部行（只打印 COUNT 和前 3 行），后者 0 行；打印实际发送的 SQL 文本。
- SQL：拼接 `"SELECT c_custkey, c_name, c_acctbal FROM customer WHERE c_name = '" + input + "'"`；参数化 `… WHERE c_name = ?`；另以 `useServerPrepStmts=true` 打开一个连接做服务端预处理对照；服务端证据取 `GV$OB_SQL_AUDIT` 中该会话最近的 3 条客户名查询。obclient 复核在 `verify_queries.sql` 末尾。读金表 customer，只读。
- 结果（主日志 [5.7] L576～L625；OB 日志同节）：

  | 方式 | 服务端实际收到的文本（审计 query_sql） | 返回行数 |
  |---|---|---|
  | 拼接，正常输入 `Customer#000000001` | `… WHERE c_name = 'Customer#000000001'` | 1 |
  | 拼接，恶意输入 | `… WHERE c_name = '' OR '1'='1'` | **30000**（全表） |
  | PreparedStatement（Connector/J，客户端预处理） | `… WHERE c_name = ''' OR ''1''=''1'`（单引号被**双写**转义） | **0** |
  | PreparedStatement（OB 驱动，客户端预处理） | `… WHERE c_name = '\' OR \'1\'=\'1'`（单引号被**反斜杠**转义） | **0** |
  | 服务端预处理（两驱动） | `… WHERE c_name = ?`，`params_value = '\' OR \'1\'=\'1'`（prepare 与 execute 各一条审计） | **0** |

  obclient 复核：拼接后的语句返回 30000 行，Connector/J 转义后的语句返回 0 行，正常输入 1 行。
- 分析：
  - 拼接时，输入中的单引号提前结束了字符串字面量，`OR '1'='1'` 变成了 SQL 语法的一部分，WHERE 恒真，泄露全表 3 万个客户。
  - PreparedStatement 的两种实现都能防注入：客户端预处理由驱动把参数**转义**成合法的字符串字面量（两驱动转义风格不同，效果相同）；服务端预处理把语句结构和参数**分开传输**，参数永远只是值。
  - **驱动的 `toString()` 不等于实际发送的文本**：Connector/J 的 `ClientPreparedStatement.toString()` 显示为 `… c_name = '' OR '1'='1'`（把参数原样嵌入显示、未做转义），看起来像被注入了，实际发送的是双写转义后的文本——要以服务端审计为准。OB 驱动的 `toString()` 则分开显示 SQL 与参数。
  - 防注入的原则：**值用参数绑定**；表名、列名、排序方向等无法参数化的部分用白名单校验，不能拼接用户输入。
- 与指导书差异：指导书示例全部用 `Statement` 执行常量 SQL，没有涉及参数化与注入（属于本章扩展）。

### 4.10 （选做）并发"读-改-写"：RC 丢失修改与 RR 下 6235 重试（程序 5.8）
- 需求理解：两个会话并发更新同一行。读出余额、在 Java 中算出新值（−30）再写回；读与写之间，会话 v 给同一客户 +100 并提交。比较 RC 不重试与 RR + "遇 6235 回滚并重试整个事务"的结果。
- SQL：`SELECT c_acctbal FROM e05_customer WHERE c_custkey = ?` → v：`UPDATE … SET c_acctbal = c_acctbal + 100 …`（自动提交）→ c：`UPDATE e05_customer SET c_acctbal = ? WHERE c_custkey = ?` → `commit()`。重试封装在 `inTransaction(isolation, maxAttempts, body)`：`SqlErrors.classify(e).retryWholeTransaction()` 为真（6235 / 1213 / 6002 / 事务超时）时 `rollback()` 后从头再来。
- 结果（主日志 [5.8] L626～L664；OB 日志相同）：
  - RC、9 号（金表 8324.07）：c 读到 8324.07（读之后服务端**没有**活动事务）→ v +100 → c 写回 8294.07 成功、提交 → 最终 **8294.07**，正确应为 8394.07，v 的 +100 被覆盖（**丢失修改**）。
  - RR、8 号（金表 6819.74）：第 1 次 c 读到 6819.74（服务端已有 `tx_id`、状态 `IDLE`、`REPEATABLE READ`，快照已建立）→ v +100 → c 写回时报 **`6235 can't serialize access for this transaction`** → `rollback()` → 第 2 次读到 6919.74、写回 6889.74、提交 → 最终 **6889.74**（正确）。
- 分析：
  - RC 每条语句读最新已提交数据，"读-改-写"之间没有任何保护，后写者覆盖先写者，且没有报错——第 9 章 T8 的丢失修改在应用程序里同样会发生。修复办法：①写成原子 UPDATE（`SET c_acctbal = c_acctbal - 30`）；②读时 `SELECT … FOR UPDATE` 加锁；③用 RR 让冲突显式化并重试。
  - OB 的 RR 是快照隔离 + "先更新者胜"（第 9 章 E19①）：快照之后被他人提交修改的行，再更新就报 6235。6235 只撤销这一条语句，但同一事务内再试仍用旧快照、仍会冲突，所以**重试的单位必须是整个事务**：回滚 → 新事务（新快照）→ 重新读 → 重新计算 → 写回 → 提交。重试要有次数上限，避免活锁。
  - 观察到的细节：autocommit=false 下，RC 的纯读不会在服务端留下事务；RR 的第一条 SELECT 就会建立带 `tx_id` 的事务（状态 IDLE），这正是快照被"固定"的时刻。
- 与指导书差异：指导书 05 不涉及并发（第 9 章 / 指导书 08 的内容在应用程序层面的落地，属选做）。

### 4.11 驱动对照：MySQL Connector/J vs OceanBase Connector/J（任务卡 T4）
- 需求理解：同一程序不改业务逻辑，只把 URL 前缀从 `jdbc:mysql://` 换成 `jdbc:oceanbase://`，比较元数据、RU 设置、异常类与 SQLState / ErrorCode、`executeQuery` 拼错 SQL、`setQueryTimeout` 机制、批处理耗时。
- SQL：同 4.3～4.10；`bash java/run.sh oceanbase`；对照表由 `python scripts/exp05_compare.py` 从两份日志的 `SUMMARY|key|value` 行生成。
- 结果（`logs/exp05/driver_compare.md`）：
  - **完全一致的**：全部业务结果（Q1～Q3、DATE、增删改 617 行 / 84 行 / 29917 行、转账四个版本的余额与合计、注入 1 / 30000 / 0 / 0、RC 丢失修改 8294.07、RR 重试 2 次 6889.74）；默认 autoCommit 与实际隔离级别；`executeBatch` 返回值（③全 1、④全 −2）；批处理各档服务端的语句数、事务数、COMMIT 数；14 个用例的 SQLState + ErrorCode。
  - **不同的**：产品名 / 版本 / 用户名（MySQL 5.7.25 + root@172.17.0.1 vs OceanBase 4.2.1.7 + root@test）；`supportsTransactionIsolationLevel(RU)`；RU 在服务端还是驱动端被拒；`executeQuery("SELEC 1")` 在客户端还是服务端报错；`setQueryTimeout` 的取消机制；异常类（19 个用例中 10 个不同）以及 1205、1213 的 SQLState（40001 vs HY000）；Connector/J 的 `character_set_results` 为 NULL。
  - 批处理耗时同量级（①15.1 s vs 11.7 s，②1.35 vs 1.34 s，③1.21 vs 1.24 s，④63 vs 57 ms）；① 的差异在单次波动范围内（Connector/J 3 次为 11.9～15.4 s）。
- 分析：
  - 两个驱动都实现了同一套 JDBC 接口，业务结果没有任何差别；差别集中在"驱动自己决定"的地方：元数据的填法、是否在本地预检查、异常类与 SQLState 的映射、超时取消的实现。这再次说明应用代码应只依赖 JDBC 规范行为与 ErrorCode。
  - OB 驱动的优势：识别 OB 版本与租户、在本地拦截 OB 不支持的隔离级别、`executeQuery` 不做多余的客户端判断；劣势：异常类映射对 OB 错误码不准确（3819 / 4012 / 1205 / 1213 都成了"暂时性连接异常"）。Connector/J 更通用、文档与生态更成熟，但把 OB 当作 MySQL 5.7。
  - 本环境下两者的批处理特性相同：不改写时都逐条发送；`rewriteBatchedStatements=true` 都改写为多值 INSERT。
- 与指导书差异：指导书只提 MySQL Connector/J，没有提到 OceanBase 官方驱动（属于本章扩展）。

### 4.12 指导书示例程序实测（勘误取证）
- 需求理解：按指导书 §2.1.3.2～§2.1.4 的原样代码与步骤编译、运行，验证其中的问题：包名与运行命令、用户名不带租户、示例不幂等、异常处理方式。
- SQL：`java/guide/OceanBase/OceanBase.java` 为指导书代码的原样复制，只把 URL、用户名、密码、表名改为"系统属性优先、缺省值 = 指导书原值"（文件内标 `[改]`），这样不改业务逻辑即可指向本实验环境；`bash java/guide/run_guide.sh` 执行 G1～G6，表名用 `e05_customer_t1`，最后删除。
- 结果（`logs/exp05/guide_example.log`）：
  - G1 在源文件所在目录 `javac -encoding UTF-8 OceanBase.java` 成功，再按指导书 `java OceanBase` → **`错误: 找不到或无法加载主类 OceanBase；原因: java.lang.NoClassDefFoundError: OceanBase (wrong name: OceanBase/OceanBase)`**，退出码 1。
  - G2 回到包的上级目录 `java OceanBase.OceanBase`（连接参数为指导书原值 root / 12345678 / 库 tpc）：先打印 `Loading class 'com.mysql.jdbc.Driver'. This is deprecated…`；连接报 `SQLSyntaxErrorException: Access denied for user 'root'@…`（root 进的是 sys 租户，密码不对）；`GetConnection` 返回 null 后接连 **6 个 NullPointerException**（createStatement、CreateTable、InsertData、UpdateData、PrintData、close），**退出码 0**。
  - G3 指向本实验环境第 1 次运行：打印 `true`（autoCommit）和 `name: new data id: 1`，与指导书的预期输出一致。
  - G4 原样第 2 次运行：CREATE TABLE 报 `Table 'e05_customer_t1' already exists`（堆栈），之后照常插入，输出变成两行 `name: new data id: 1`。
  - G5 obclient：表无主键（两列都是 `DEFAULT NULL`），2 行、`COUNT(DISTINCT c_customer_sk) = 1`。G6 已删除该表。
- 分析：
  - 带 `package OceanBase;` 的类，全限定名是 `OceanBase.OceanBase`，必须在包目录的**上级目录**（classpath 根）以全限定名运行；在包目录里 `java OceanBase` 时，JVM 找到 `OceanBase.class` 却发现类名不符（wrong name）。
  - 指导书程序的异常处理把所有错误"打印后继续"，连接失败也不终止，于是一个根因引出一串 NPE，真正的错误淹没在堆栈里，退出码还是 0（脚本无法据此判断失败）。正确做法：连接失败直接抛出 / 退出；用 try-with-resources 关闭 Statement、ResultSet、Connection（指导书的 Statement、ResultSet 从不关闭）。
  - 示例不幂等：CREATE TABLE 不带 `IF NOT EXISTS`、表没有主键，所以第二次运行既报错又产生重复行；本章程序用"DROP IF EXISTS → CREATE … LIKE → INSERT … SELECT"的幂等准备，并在副本上保留主键。
  - `insert into customer_t1 values (1,1)` 把整数 1 插入 VARCHAR 列，靠隐式类型转换成功；不写列清单、依赖隐式转换都是不好的习惯。
- 与指导书差异：见附 A 第 1～9 条。

### 4.13 收尾：清理副本与金表校验
- 需求理解：删除本章全部 `e05_` 表，确认金表完好，`git` 中不含 jar / class。
- SQL：程序结束时 `DROP TABLE IF EXISTS e05_fk_child / e05_fk_parent / e05_batch / e05_customer`（OB 日志 [5.10]；主日志那次带 `--keep` 供 obclient 复核，随后由 OB 驱动那次运行的幂等准备与收尾删除）；`run_guide.sh` G6 删除 `e05_customer_t1`；最后 `bash scripts/clean_copies.sh --dry-run`、`bash scripts/check_gold.sh`。
- 结果（`logs/exp05/t6_cleanup_check.log`）：`clean_copies.sh --dry-run` → 待删表、待删视图均为"（无）"；库内只剩 8 张金表，触发器 0、视图 0；test 租户 GLOBAL 变量 `transaction_isolation=READ-COMMITTED`、`autocommit=1`、`ob_query_timeout=10000000`、`ob_trx_lock_timeout=-1`、两个事务超时 86400000000（均为默认值）；三个租户都是 `NOARCHIVELOG`；**`check_gold.sh` → PASS（47 项，14:38:57）**。本章未建触发器、视图、索引，未修改任何 GLOBAL 变量（各会话的 `ob_query_timeout`、`ob_trx_lock_timeout` 均为会话级，并在用例结束时改回）。
- 分析：本章所有写操作都在程序内幂等准备的副本上进行，程序自己负责收尾；金表只被 SELECT（包括 DELETE 的 NOT EXISTS 子查询与注入对照）。
- 与指导书差异：指导书示例在业务库里建表后不删除。

## 5 问题与处理
1. **控制台中文编码**：任务卡给出了 `-Dstdout.encoding=UTF-8`，本章用 `encoding_probe.log` 实测证明它不可省：只设 `file.encoding` 时输出仍是 GBK（`native.encoding`），写进 UTF-8 日志就是乱码。
2. **pymysql 式的"假版本号"问题不存在**：两个 jar 的版本由 SHA-1 与 MANIFEST 双重确认；`DatabaseMetaData.getDriverVersion()` 也分别报 8.4.0 与 2.4.19。
3. **1205 用例的超时设置**：第 9 章结论是"`ob_trx_lock_timeout` 只对显式事务生效"，而 JDBC 的 `setAutoCommit(false)` 开启的是隐式事务，事先不确定是否生效。为避免等满 60 s，用例同时把语句超时设为 5 s，结果 2.02 s 报 1205，说明它对隐式事务同样生效（4.8）。
4. **SQL 审计淘汰**：OB 驱动那次运行第 1 轮 ② 只统计到 111 条 INSERT，排查后确认是审计环形队列淘汰，不是驱动行为（4.7、`audit_retention.log`）。
5. **调试运行的日志**：正式运行前做过 5 次分步调试运行（`--steps=…`，其间补充了 commit 计时、"只写 root"对照与默认隔离级别的汇总），调试日志已删除；正式日志为同一份最终代码的两次完整运行。
6. 未修改任何 GLOBAL 变量；`ob_query_timeout` 等只在会话里设置。

## 6 小结要点【待本人改写】（按指导书 §1.6：重要问题 / 如何处理 / 收获 / 建议）
- **重要问题**：
  - 用户名不带租户会"连上但进错租户"（sys 空密码时甚至不报错）；
  - 语句级失败后事务仍在，catch 里不回滚而直接提交会造成"半笔转账"，而且没有任何报错；
  - 自动提交下逐条插入 1000 行要 12～15 s，瓶颈是 1000 次提交和 1000 次网络往返；
  - 同一个错误在两个驱动里异常类不同，有的类名还会误导处理逻辑。
- **如何处理**：
  - 每个结论都配"独立会话回查 + 服务端视图（事务视图、SQL 审计）+ obclient 复核"三重证据；
  - 驱动下载做 SHA-1 校验，版本钉死；程序幂等、可重复运行；
  - 遇到不确定的行为（隐式事务的锁超时、审计计数不对）先设对照再下结论。
- **收获**：
  - JDBC 的分层：应用只依赖接口，驱动可替换；但驱动的行为差异需要用规范与 ErrorCode 兜住；
  - PreparedStatement 同时解决"复用"和"防注入"，服务端看到的文本可以证明这一点；
  - 事务边界要由应用显式控制：`setAutoCommit(false)` → commit / rollback → `finally` 恢复；重试的单位是整个事务；
  - 性能：减少提交次数 + 减少往返次数（批量改写），两者叠加约 240 倍。
- **建议**：
  - 指导书改用"用户@租户"并说明直连与经 ODP 的区别；示例改为 try-with-resources、带主键、幂等；修正包名与运行命令；
  - 驱动换成仍在维护的版本，并介绍 OceanBase 官方驱动；
  - §2.2 改名为"MySQL C API 访问"或补一个真正的 ODBC（unixODBC + DSN）示例。

## 附 A 指导书 05 勘误表

| # | 位置 | 指导书原写法 | 问题 | 本章做法 | 实测依据 |
|---|---|---|---|---|---|
| 1 | §2.1.3.2 / §2.1.4 | 源文件首行 `package OceanBase;`，编译后 `java OceanBase` | 带包名的类在包目录里按简单类名运行：`NoClassDefFoundError: OceanBase (wrong name: OceanBase/OceanBase)` | 在上级目录 `java OceanBase.OceanBase`；本章程序用 `-cp` + 全限定名 `exp05.TpchJdbcDemo` | `guide_example.log` G1、G2 |
| 2 | §2.1.3.2 | `GetConnection("root", "12345678")` | 不带租户，直连 OBServer 时进入 sys 租户（与 §2.1.3.1"用户@租户#集群名"矛盾）；本环境 root@sys 空密码 → 1045 | `root@test`；程序 5.1 对照：root + 空密码 → `SHOW TENANT` = sys | `guide_example.log` G2；主日志 [5.1] L67～L83 |
| 3 | §2.1.3.2 | `jdbc:mysql://127.0.0.1:2881/tpc` | 库 tpc 不存在（1049） | `tpch_2024212936` | 主日志 E13 |
| 4 | §2.1.3.2 | `create table customer_t1 (…)` 无 `IF NOT EXISTS`、无主键 | 第 2 次运行报 1050 且插入重复行，结果出现两行 `name: new data id: 1` | 幂等准备（DROP IF EXISTS → CREATE … LIKE），副本保留主键 | `guide_example.log` G4、G5 |
| 5 | §2.1.3.2 | 每个方法 `catch (Exception e) { e.printStackTrace(); }`；`GetConnection` 失败 `return null` | 连接失败后继续执行，引发 6 个 NPE，退出码 0 | 不吞异常；按 ErrorCode 分类处理（`SqlErrors`） | `guide_example.log` G2 |
| 6 | §2.1.3.2 | `Statement`、`ResultSet` 从不关闭；只在最后 `connection.close()` | 资源泄漏；出错时连接也不关闭 | try-with-resources | `TpchJdbcDemo.java` |
| 7 | §2.1.3.2 注意 | `Class.forName("com.mysql.jdbc.Driver")`（8.x 改 `com.mysql.cj.jdbc.Driver`） | JDBC 4.0 起驱动经 ServiceLoader 自动注册，无需此句；8.4.0 中旧类名仍在但打印弃用警告 | 不调用 `Class.forName` | 主日志 [5.0] L13～L14；`guide_example.log` G2 |
| 8 | §2.1.3.2 | `jdbc:mysql://127.0.0.1:2881/test?user=root&password=12345678`（末尾多一个反引号） | 按字面会把反引号当作密码的一部分（推理，与错误密码同属 1045） | 用户名、密码不写进 URL，单独传入；日志中打码 | 主日志 E12（同类） |
| 9 | §2.1.3.2 | `insert into customer_t1 values (1,1)` | 不写列清单；整数插入 VARCHAR 依赖隐式转换 | 显式列清单 + `PreparedStatement` 按类型绑定 | `guide_example.log` G3 |
| 10 | §2.1.2.1 | 推荐 Connector/J 5.1.47，安装文档链接却指向 8.1 版手册 | 5.1 系列早已停止维护；前后不一致 | Connector/J 8.4.0（LTS）+ OceanBase Connector/J 2.4.19 对照 | `fetch_driver.log` |
| 11 | §2.1.2.2 / §2.1.4 | `export CLASSPATH=$MYSQL_CONNECTOR_PATH:$CLASSPATH`；路径 `mysql-connector-java 5.1.47.jar` | `:` 是 Linux 分隔符，Windows 版 java 用 `;`；路径中缺连字符；写进 `~/.bashrc` 影响全局 | `run.sh` 中 `-cp "out/main;lib/…jar"` | `run.sh`、主日志 L2 |
| 12 | §1.3 / §1.4 | "LTE 网络数据库""TD-LTE 数据库""TLE 网络数据库" | 旧版遗留；"TLE"为笔误 | TPC-H 库 | — |
| 13 | §2.2 | 标题"ODBC 接口访问"，正文介绍 unixODBC | 实际示例是 MySQL C API（libmysqlclient / mariadb-devel），没有驱动管理器、DSN 与 `SQL*` 函数 | 原理部分说明二者区别（4.1），不实现 | 静态检查 |
| 14 | §2.2.2.2 | C 示例 `port_num = 2883`、`user_name = "root"` | 2883 是 ODP 端口，直连 OBServer 用 2881；用户名不带租户（同 #2） | — | ENV.md §2、§4（本环境无 ODP） |
| 15 | §2.2.2.2 | `UPDATE customer_t1 SET c_customer_name='new data' WHERE id=1;`，且所有 `mysql_query` 的返回值都不检查 | 表中没有 `id` 列（应为 `c_customer_sk`），该语句会报 1054，但错误被忽略 | — | 静态检查（本章不实现 C API；1054 的报错形式见主日志 E10） |
| 16 | §1.2 | 静态 ESQL"绑定在数据库上形成包（packet）" | 应为包（package）/ 访问计划；packet 是网络报文 | — | — |

（总体规划 §5 中 05 的 6 条：§1.3/1.4 TD-LTE → #12；§2.2 ODBC → #13；包名运行 → #1；用户名与库名 → #2、#3；不幂等 / 吞异常 / 不关资源 → #4、#5、#6；5.1.47 → #10。）

## 附 B 截图清单
见 `evidence/SCREENSHOTS_TODO.md` 第 5 章：
- S5-1：驱动下载校验与编译成功；
- S5-2：连接与元数据（MySQL 5.7.25 / root@172.17.0.1 vs 服务端 VERSION()、RU 被拒）；
- S5-3：参数化查询与 ResultSetMetaData；
- S5-4：转账 (b) 出错后 rollback，两边不变；
- S5-5：转账 (c) 反例，合计变化 −500.00；
- S5-6：批处理 4 档汇总表；
- S5-7：SQL 注入对照与服务端审计；
- S5-8：驱动对照表。
