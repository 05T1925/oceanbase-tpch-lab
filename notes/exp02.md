# 第2章 OceanBase 安装部署与建表数据导入（对应指导书 02 v1.4）

> 素材来源：P1 的全部日志 `logs/exp02/*.log`、`logs/exp02/diag_boot1/SUMMARY.md`、`ENV.md`；P1b 新增实验 A/B：`logs/exp02/07_crlf_trap.log`、`07a_crlf_guide_repro.log`、`07b_crlf_tight_err.log`、`08_decimal_vs_double.log`，组件版本 `09_component_versions.log`。下文引用日志时省略 `logs/exp02/` 前缀。

## 1 实验目的
1. 了解 OceanBase 的部署方式与组件构成，在本机部署一个可用的单机实例并用 OBClient 连接。
2. 掌握 OceanBase（MySQL 模式）的常用数据类型，能为 TPC-H 8 张表选择合适的类型。
3. 掌握建库、建表、`LOAD DATA` 批量导入与加主键/外键约束的完整流程，理解 `secure_file_priv` 等安全限制。
4. 学会**证明数据导对了**：行数、校验和、独立交叉验证，以及识别"不报错的错误"（CRLF 陷阱）。

## 2 实验环境
| 项 | 值（出处 `ENV.md` §1～§3） |
|---|---|
| 宿主 | Windows 11 家庭版，i9-13980HX 32 线程，16 GB 内存；Git Bash |
| 容器平台 | Docker Desktop 4.96.3（Engine 29.9.2，WSL2 后端，WSL 内存上限 10 GB） |
| 数据库 | OceanBase CE **4.2.1.7**（镜像 `oceanbase/oceanbase-ce:4.2.1`，digest `sha256:c174318d…`），MySQL 模式 |
| 客户端 | 容器内 obclient（MariaDB 10.4.18 内核） |
| 租户 / 库 | 业务租户 `test`（root@test），库 `tpch_2024212936`（utf8mb4） |

## 3 实验内容与要求
| 指导书 02 v1.4 | 要求 | 本次取舍 |
|---|---|---|
| §1.3 方案一 命令行 `obd demo` | 三选一部署 | 不选（需 Linux 宿主） |
| §1.4 方案二 白屏 `obd web` | 三选一部署 | 不选（面向多机分布式） |
| §1.5 方案三 Docker | 三选一部署 | **采用**（Docker 单机 mini 模式） |
| §2.2 数据类型 | 了解数值类型 | 结合 8 表类型选择 + 实验 B（DECIMAL vs DOUBLE） |
| §2.3 OBClient 建库、建表、导入、加约束、抽样 | 必做 | 全部完成，并补充 CRLF 陷阱实验（实验 A）与导入校验 |
| §2.4 ODC 图形化 | 可选 | 执行环境无法操作桌面 GUI，**未做**；作为可选截图留给本人（见 4.9） |

## 4 实验步骤与结果

### 4.1 部署方案对比与选择
| 方案 | 前提 | 适用场景 | 本机是否可行 |
|---|---|---|---|
| 一：命令行 `obd demo`（all-in-one 安装包） | Linux 宿主（指导书列出 CentOS/Anolis/Ubuntu 等），≥2 核、≥8 GB 内存、≥19 GB 磁盘 | 单机快速体验，一条命令装齐 OBD/observer/ODP/OBAgent/Grafana/Prometheus | 需要再装 Linux 虚拟机 |
| 二：白屏 `obd web` | Linux 宿主，多台机器 | 图形向导部署分布式集群 | 不适用（只有一台 Windows 机器） |
| 三：Docker 镜像 | 任何能运行 Docker 的宿主 | 单机实验 | **可行**：Windows + Docker Desktop（WSL2） |

**选择 Docker 单机 mini 模式的理由**：宿主是 Windows，Docker 是三条路里唯一不需要另装 Linux 的；镜像自带 obd、observer、obclient，一条 `docker run` 完成部署；用命名卷持久化数据，`docker stop/start` 即可停起。

**实际启动参数**（`scripts/ob_up.sh`）：`MODE=mini`、`OB_MEMORY_LIMIT=6G`、`OB_DATAFILE_SIZE=10G`、`OB_LOG_DISK_SIZE=6G`，卷 `oblab_ob → /root/ob`、`oblab_obd → /root/.obd/cluster`，端口 `127.0.0.1:2881 → 2881`。指导书写的是 `-e MINI_MODE=1`，4.2.1.7 镜像的变量已改名为 `MODE`（容器内 `/root/boot/_env`）。

**资源怎么分的**（`env_probe_sys.log`）：
| 资源 | 总量 | 分配 |
|---|---|---|
| 内存 `memory_limit=6G` | 6 GB | `system_memory` 1 GB（observer 自身预留）+ **sys 租户 2 GB** + **test 租户 3 GB**；`GV$OB_SERVERS` 显示可分给租户的 `mem_capacity` = 5 GB，已分配 5 GB |
| CPU `cpu_count=16` | 16 | sys 3 + test 13 |
| 日志盘 `log_disk_size=6G` | 6 GB | sys 2 GB + test 4 GB |
| 数据盘 `datafile_size=10G` | 10 GB | 所有租户共享 |

test 租户的 memstore 上限约 1 GB（`memstore_limit_percentage=50`），冻结阈值约 621 MiB（`freeze_trigger_percentage=20`，`env_probe_test.log`）。

### 4.2 组件
指导书 §1.2.1 列了 OBD、ODP、OCP Express、OBAgent、Grafana、Prometheus。本次容器里的实际情况（`container_checks.log`、`09_component_versions.log`）：

| 组件 | 作用 | 本次 | 版本 / 端口 |
|---|---|---|---|
| observer | 数据库服务进程（SQL 引擎 + 存储 + 事务） | ✅ 运行 | 4.2.1.7；2881（MySQL 协议）、2882（RPC） |
| OBD（OceanBase Deployer） | 部署与运维工具（deploy/start/stop/tenant create） | ✅ 容器内可用 | 2.9.1；`obd cluster list` 显示 obcluster running |
| obshell | 4.2.x 新增的集群管理代理（指导书未提及） | ✅ 运行 | 4.2.3.1；2886（仅容器内本机） |
| OBAgent | 监控采集（monagent）与管理（mgragent） | ✅ 运行 | 4.2.2；8088、8089 |
| ODP（obproxy） | SQL 代理，负责路由与连接管理，默认端口 2883 | ❌ **不存在**（无进程，镜像 `/root/pkg` 也没有安装包） | — |
| OCP Express | Web 管理界面 | ❌ 不存在 | — |
| Prometheus / Grafana | 监控存储与可视化 | ❌ 不存在 | — |
| ODC | 桌面/网页版开发工具（客户端，不在服务器侧） | 未安装 | — |

**对后续章节的影响**：第 6 章（指导书 06-1）有 ODP 审计/统计/慢日志一节，本环境没有 obproxy，届时按"不可得 + OBServer 侧替代（`GV$OB_SQL_AUDIT`、observer.log）"处理。所有连接都是直连 observer 的 2881 端口。

### 4.3 部署排障记录（首次启动失败）
时间线（`diag_boot1/SUMMARY.md`、`diag_boot1/obd.log` 第 1049～1095 行、`ob_up_first_boot.log`）：

1. 第一次启动带了 `OB_ROOT_PASSWORD=<sys 密码>`。容器启动后 obd 自动部署：observer 拉起 → 16:27:39 执行 `alter system bootstrap`，16:28:40 返回，**bootstrap 成功**；
2. 16:28:40.461 obd 执行 `alter user "root" IDENTIFIED BY <sys 密码>`；
3. 16:28:40.535 obd 以环境变量 `OB_ROOT_PASSWORD` 启动 obshell；
4. 16:28:41.53 obshell 用该密码登录 observer，被拒：`Error 1045 (42000): Access denied for user 'root' (using password: YES)`，obshell 以 code 28 退出 → obd 判定 `Cluster init failed` → `deploy failed!`，容器退出（从启动到退出 97 s，`OOMKilled=false`）。
5. observer 本身健康：`observer.log`、`rootservice.log` 中 ERROR 级别 0 行。

**根因**：obd 改完 sys 密码后约 1 秒，obshell 就用新密码登录并被拒——失败点在 obd→obshell 的密码初始化环节，与内存、磁盘无关。社区有同版本镜像 `obshell failed` 的报告。

**处理**：删除这次新建的失败容器与两个卷（经用户授权），**不设 `OB_ROOT_PASSWORD`**（sys 保持镜像默认空密码）重建，148 s 后 `boot success!`（`ob_up_boot.log`）；test 租户的 root 密码在启动后用 `ALTER USER root IDENTIFIED BY …` 设置——指导书 §1.5.3 也说"可登录集群执行 ALTER USER 修改用户密码"。

**为什么最终选择 sys 空密码**：
- 镜像的 sys 密码只能在首启时由 `OB_ROOT_PASSWORD` 设置，而它正是失败原因；
- 如果启动后手工改 sys 密码，obd 的配置文件里仍是旧密码，容器重启时 `obd cluster start` 会连不上（社区帖与指导书 §1.3.4 都指出要 `obd cluster edit-config` 同步）；保持一致最简单的方式就是不改；
- **安全补偿**：端口只绑 `127.0.0.1`（`docker ps` 显示 `127.0.0.1:2881->2881/tcp`），校园网里其他机器连不到；业务操作一律用有密码的 `root@test`。
- 验证：`docker stop -t 120` 后 `docker start`，**36 s 重新 boot success**，数据与 `secure_file_priv` 都还在（`t2_restart_test.log`）。

### 4.4 连接与环境确认
- sys 与 test 两个租户都能登录，`VERSION()` = `5.7.25-OceanBase_CE-v4.2.1.7`，`@@version_comment` = `OceanBase_CE 4.2.1.7 (r107000162024060611-…) (Built Jun 6 2024)`（`env_probe_sys.log`、`env_probe_test.log`）。
- 租户：sys（1）、META$1002（1001，test 的元数据租户，系统自动创建）、test（1002，MySQL 模式），都是 NORMAL。
- test 租户关键变量：`sql_mode = STRICT_ALL_TABLES,NO_ZERO_IN_DATE,NO_AUTO_CREATE_USER`（严格模式，**不含** ONLY_FULL_GROUP_BY）；默认隔离级别 READ-COMMITTED；`lower_case_table_names=1`；`ob_query_timeout = 10 s`（大表查询要会话级调大）。

### 4.5 建库建表与数据类型
**建库**（`00_create_database.log`）：`CREATE DATABASE tpch_2024212936 DEFAULT CHARACTER SET utf8mb4`，`SHOW CREATE DATABASE` 返回 `DEFAULT CHARACTER SET = utf8mb4 REPLICA_NUM = 1`。库名带学号，让每张截图都自带身份标识。
- **utf8mb4** 是完整的 UTF-8（每字符最多 4 字节，能存 emoji 和全部 CJK 扩展字符）；MySQL 里的 `utf8` 实际是只到 3 字节的 utf8mb3。指导书写 `CHARACTER SET UTF8`，它自己的截图显示存成了 `utf8mb4`，OB 把二者映射到同一字符集。本数据全是 ASCII，选哪个都不影响内容，但 utf8mb4 是更稳妥的默认值。

**建表**（`01_create_tables.log`）：8 张表照指导书 §2.3.3 的列与类型，先不带主键/外键；表名、列名统一小写（租户 `lower_case_table_names=1`）；共 61 列。

**类型选择与指导书 §2.2 的对应**：
| 用途 | 本表结构 | 对应 §2.2 | 理由 |
|---|---|---|---|
| 键、计数、尺寸 | `INTEGER`（o_orderkey、p_size、ps_availqty、l_linenumber…） | §2.2.1.8 INT/INTEGER，4 字节，范围 ±2147483647 | 本数据最大键 o_orderkey = 1200000，远小于上限。注：订单号上界是 SF×6,000,000，SF 超过约 357 时会超出 INT，需要 BIGINT |
| 金额、数量、折扣、税率 | `DECIMAL(15,2)` | §2.2.2 定点类型，精确 | 金额必须精确，见实验 B |
| 定长代码、标志、名称 | `CHAR(n)`（l_returnflag、o_orderpriority、c_phone…） | 字符类型 | 取值长度固定或接近固定 |
| 变长文本 | `VARCHAR(n)`（各 comment、地址） | 字符类型 | 长度变化大，按实际长度存储 |
| 日期 | `DATE` | 日期时间类型 | 只需年月日 |

**实验 B：金额为什么用 DECIMAL**（`08_decimal_vs_double.log`）
| 对照 | DECIMAL | DOUBLE |
|---|---|---|
| `0.1 + 0.2 = 0.3` | 1（真） | 0（假），`0.1+0.2` = `0.30000000000000004` |
| `SUM(l_extendedprice)`，120 万行 | **43494521137.78**（与金表基线逐位一致） | **43494521137.7786**，差 **−0.0014** |
| `SUM(l_discount)` / `SUM(l_tax)` | 60073.20 / 48074.33 | 60073.19999978684 / 48074.33000007264（误差约 1e-7） |
| `WHERE l_discount * 3 = 0.30` | **109346 行**（= 折扣 0.10 的全部明细） | **0 行** |

结论：0.1、0.01 这类十进制小数在二进制浮点里无法精确表示，单次误差很小，但累加 120 万次后金额差了 0.14 分，而且"等于某个金额"的判断会直接查不到。这正是指导书 §2.2.3.2 说的"需要精确查找时建议使用 DECIMAL"。（DOUBLE 求和结果在多次运行间是稳定的：本实例为单机串行扫描，累加顺序固定。）

**为什么先建表、导入、再加约束**：
1. 导入时不必逐行检查主键唯一、逐行查父表做外键校验，也不用担心 8 个文件的导入顺序（有外键时必须先导父表）；
2. 约束加上时，OB 会**一次性校验全部存量数据**（4.7 的探针），完整性不会因为"后加"而打折扣；
3. 代价：在已有数据的表上加主键是离线 DDL，要重组整表（lineitem 19.8 s）。本实验没有做"带约束导入"的对照测量，所以不给"快多少"的数字。

### 4.6 数据导入
**`LOAD DATA` 语句的各部分**（`02_load.sql`）：
```sql
LOAD DATA /*+ PARALLEL(4) */                -- Hint：并行导入（obclient 必须加 -c，否则 Hint 被当注释剥掉）
  INFILE '/root/tpch/lineitem.txt'          -- 服务器端文件：observer 所在机器（这里是容器内）的路径
  INTO TABLE lineitem
  FIELDS TERMINATED BY '|'                  -- 字段分隔符
  LINES TERMINATED BY '\r\n';               -- 行结束符：数据文件是 CRLF
```
数据先用 `docker cp` 拷进容器 `/root/tpch/`（从中文路径直接拷贝成功，没用中转目录）；容器内核对：8 个文件行数与期望一致，每行恰好一个 `\r`（`copy_data.log`）。

**`secure_file_priv` 的作用与设置**：它限定 `LOAD DATA INFILE` / `SELECT … INTO OUTFILE` 能访问的服务器目录，防止数据库用户借导入导出读写服务器上的任意文件（如系统配置文件）。OB 进一步规定**只能经本地 Unix socket 修改**，即必须先登录到数据库服务器本机，远程 SQL 用户无法放宽这个限制。实测（`02a/02b/02c_*.log`、`env_probe_sys.log`）：
- 初值：sys 与 test 两个租户都是**空串**，两者**互相独立**——它是租户级变量；
- 经 TCP 设置：`ERROR 1235 (0A000): modify SECURE_FILE_PRIV not by unix socket connection not supported`；
- 经 `obclient -S /root/ob/run/sql.sock -uroot@test` 连**业务租户**设置为 `/root/tpch`：成功，新会话可见，容器重启后保留。
- **勘误**：指导书 §2.3.4 用 socket 连 **sys 租户**设置——设的是 sys 自己的值，对 test 租户里的 LOAD DATA 无效；另外它写的 socket 路径 `/root/ob/run/sql.s-ock` 是排版错字，实际是 `sql.sock`（`find /root/ob -name '*.sock'`）。

**导入结果**（`02_load.log`；reset 复测见 `reset_20261117_010820/02_load.log`）：

| 表 | 行数 | 首次耗时 | 复测耗时 |
|---|---|---|---|
| region | 5 | 0.059 s | 0.018 s |
| nation | 25 | 0.022 s | 0.016 s |
| supplier | 2000 | 0.116 s | 0.050 s |
| part | 40000 | 1.422 s | 0.956 s |
| partsupp | 160000 | 4.763 s | 4.400 s |
| customer | 30000 | 0.979 s | 0.897 s |
| orders | 300000 | 9.687 s | 6.888 s |
| lineitem | 1199969 | **33.979 s** | 37.004 s |

全部 `Skipped: 0 Warnings: 0`。会话里先 `SET ob_query_timeout = 3600000000`（默认 10 s 不够 lineitem）。导入 lineitem 前后 test 租户 memstore：`freeze_cnt` 从 1 变成 3、`memstore_used` 约 464 MiB → 412 MiB——memstore 用量超过冻结阈值时 OB 自动做转储，把内存数据落盘，所以 1 GB 上限没有被打满，**没有出现 -4030**，也不需要像指导书建议的那样拆分 lineitem。

**实验 A：CRLF 陷阱——照抄指导书的 `'\n'` 会静默写入脏数据**
数据文件是 Windows 换行（每行以 `\r\n` 结尾）。指导书写的 `LINES TERMINATED BY '\n'` 只把 `\n` 当行尾，`\r` 就留在了每行最后一个字段里。

① lf / crlf 对照（`07_crlf_trap.log`，用同一个 nation.txt 导入两张副本）：

| 对照项 | `'\n'`（照抄指导书） | `'\r\n'`（正确） | 金表 nation |
|---|---|---|---|
| 导入结果 | 25 行，`Skipped 0 Warnings 0`，`SHOW WARNINGS` 为空 | 25 行，`Warnings 0` | — |
| 末列以 `\r` 结尾的行数 | **25** | 0 | 0 |
| 末列最后一个字符（HEX） | `0D` | 与金表相同（如 `6F`=o） | — |
| 末列长度 − 金表长度 | 每行 **+1** | 每行 0 | — |
| 按注释原文与金表等值连接的命中数 | **0** | 25 | — |
| 非末列 n_name、n_regionkey 与金表相等 | 25/25 | 25/25 | — |
| 整表 CRC 校验和 / 末列最大长度 | 50456322702 / 115 | **54858902867** / 114 | 54858902867 / 114 |

所以：①只有末列受影响；②导入"成功"且 0 警告；③但数据已经和原文不同——按注释查找会全部落空，任何对末列的比较、去重、连接都会出错。

② 为什么严格模式没拦住（`07b_crlf_tight_err.log`）：严格模式只在值**超出列宽**时报错。nation 最长的注释是 CANADA 的 114 个字符，加上 `\r` 也只有 115，远小于 `VARCHAR(152)`。把副本的列宽收紧到恰好 `VARCHAR(114)` 再用 `'\n'` 导入：
- 报 **`ERROR 1406 (22001): Data too long for column`**，表里 **0 行**——整条 LOAD 语句回滚；
- 同一张表改用 `'\r\n'`：25 行全部成功，最大长度 114，0 行带 `\r`。

也就是说，**列宽有余量时 `\r` 被静默吞下，列宽恰好时才会报错**。P1 的校验显示 8 张表末列的实际最大长度都至少比定义上限短 1 个字符（5 张表恰好短 1，region/nation/orders 余量更大，ENV.md §6），所以照抄指导书，8 张表会**全部静默**带上 `\r`。另外 OB 的报错不带列名和行号，比 MySQL 更难定位。

③ 指导书自己的截图就踩了这个坑（`07a_crlf_guide_repro.log`）：指导书 02 第 26 页 `select * from region` 的截图里，数据行**没有右边框 `|`，行首变成了 ` |`**，而表头正常——值末尾的 `\r` 让终端光标回到行首，随后输出的"空格 + `|`"覆盖了行首两个字符。用同一句 `load data … lines terminated by '\n'` 导入副本 `e02_region_lf` 后复现：
- 日志里每个数据行的原始内容是 `…foxes hagg\r |`，在终端里显示效果与指导书截图一致；
- r_comment 列宽 **31** 个横线（值长 29 = 28 + `\r`），金表显示为 **30**；指导书截图里该列也是 31。
它的导入语句旁边写的也是 `Warnings: 0`。另外 §2.4.7 的 ODC 导入同样把换行符设为 `\n`，图形化导入也会踩到同一个坑。

实验用的 4 张副本（e02_nation_lf / _crlf / _tight、e02_region_lf）都在各自 SQL 文件末尾删除，`clean_copies.sh --dry-run` 确认无残留（`07c_clean_copies_dryrun.log`）。

### 4.7 约束
**8 个主键 + 8 个外键**（`03_constraints.log`，外键全部 `RESTRICT`）：

| 约束 | 列 | 参照 | 耗时 |
|---|---|---|---|
| PRIMARY KEY region | r_regionkey | — | 1.095 s |
| PRIMARY KEY nation | n_nationkey | — | 0.857 s |
| fk_nation_region | n_regionkey | region(r_regionkey) | 0.304 s |
| PRIMARY KEY part | p_partkey | — | 0.994 s |
| PRIMARY KEY supplier | s_suppkey | — | 0.796 s |
| fk_supplier_nation | s_nationkey | nation(n_nationkey) | 0.409 s |
| PRIMARY KEY partsupp | ps_partkey, ps_suppkey | — | 3.440 s |
| PRIMARY KEY customer | c_custkey | — | 1.164 s |
| fk_customer_nation | c_nationkey | nation(n_nationkey) | 0.291 s |
| PRIMARY KEY lineitem | l_orderkey, l_linenumber | — | **19.781 s** |
| PRIMARY KEY orders | o_orderkey | — | 3.610 s |
| fk_partsupp_supplier | ps_suppkey | supplier(s_suppkey) | 0.380 s |
| fk_partsupp_part | ps_partkey | part(p_partkey) | 0.281 s |
| fk_orders_customer | o_custkey | customer(c_custkey) | 0.256 s |
| fk_lineitem_orders | l_orderkey | orders(o_orderkey) | 0.463 s |
| fk_lineitem_partsupp | l_partkey, l_suppkey | partsupp(ps_partkey, ps_suppkey) | 0.773 s |

- 顺序照指导书，唯一差异是外键显式命名为 `fk_<子表>_<父表>`，便于后续章节引用；
- 在已有数据的表上加主键是**离线 DDL**（重组整表），所以 lineitem 主键最慢；
- **存量数据校验探针**（`04_fk_validation_probe.log`，在 e02_ 小表上故意造脏数据）：子表有孤儿行时加外键报 `ERROR 5785 (HY000): cannot validate (…) - parent keys not found`，外键不会建立；有重复值时加主键报 `ERROR 1062 (23000): Duplicated primary key`。所以金表 8 个外键能在 0.25～0.77 s 内建成，说明存量数据确实通过了校验；
- **OB 加外键不会自动给子表的外键列建索引**：加完约束后金表上只有 8 个索引，也就是 8 个主键（`verify_tpch.log` 的 `ddl.indexes = 8`）。伏笔：第 8 章做连接优化时，`o_custkey`、`l_partkey`、`l_suppkey` 等外键列上没有索引，连接只能走全表扫描或哈希连接；删除父表行时检查子表引用也可能要扫描子表。

### 4.8 数据校验：怎么证明数据导对了
"`Query OK, 1199969 rows affected` + 0 Warnings"并不能证明数据正确（实验 A 就是反例）。P1 设计了 47 项金表基线（`sql/exp02/verify_tpch.sql` → `verify_tpch.log`，机读基线 `sql/exp02/gold_baseline.tsv`）：

| 类别 | 项数 | 内容 | 防的是什么 |
|---|---|---|---|
| 行数 | 8 | 8 表行数 = 5/25/2000/40000/160000/30000/300000/1199969 | 漏行、重复导入 |
| 末列 `\r` 计数 + 阳性对照 | 9 | 8 表末列以 `CHAR(13)` 结尾的行数全为 0；另有一项 `CONCAT('x',CHAR(13)) LIKE CONCAT('%',CHAR(13))` 必须为 1 | CRLF 陷阱；阳性对照证明这个检查确实能识别 `\r`，不是空转 |
| 末列最大长度 | 8 | 如 l_comment 43/44 | 记录"`\r` 塞得下"的余量 |
| 数值/日期校验和 | 9 | SUM(l_extendedprice) = 43494521137.78 等 | 分隔符错位、精度错误 |
| 整行 CRC | 8 | `SUM(CRC32(CONCAT_WS('|', 所有列)))` | 任何一行任何一列被改动 |
| 结构 | 5 | 列 61 / 主键 8 / 外键 8 / 索引 8 / 触发器 0 | 后续阶段误改金表结构 |

**独立交叉验证**：校验和如果只在库里算，导入错了它也会"自洽"。所以在宿主机用 awk 直接读原始 txt（不经过 OceanBase）算同样的 9 项 SUM/MIN/MAX，与库内结果**逐位一致**（`awk_checksums.log`）。金额按"分"做整数累加，避免 awk 自身的浮点误差（实验 B 的道理）。顺带发现 Git Bash 的 awk/grep 默认会吞掉 `\r`，必须 `awk -v BINMODE=1`、`grep -U` 才能正确统计——脚本开头为此做了自测。

此后每个阶段结束都用 `bash scripts/check_gold.sh` 与基线逐项比对（P1、P1b 均 PASS）。

### 4.9 ODC（指导书 §2.4，可选）
ODC 是桌面图形化工具，执行环境无法操作 GUI，本次未做。是否补做由本人决定：安装 ODC 桌面版 → 新建连接（主机 `127.0.0.1`、端口 `2881`、用户 `root@test`、密码见 ENV.md）→ 浏览 `tpch_2024212936` 的 8 张表，截 2～3 张图即可（`SCREENSHOTS_TODO` 中 S2-12，标为可选）。注意：宿主空闲内存常只有 0.5～2 GB，打开 ODC 前先关掉浏览器等大程序；如果用 ODC 导入数据，换行符要选 `\r\n` 而不是指导书写的 `\n`。

## 5 问题与处理
### 5.1 遇到的问题
| 问题 | 现象 | 处理 | 证据 |
|---|---|---|---|
| 宿主内存不足 | 开工时空闲 746 MB（任务要求 ≥4 GB） | 关闭浏览器、ChatGPT 等程序后启动；WSL 上限已由本人调到 10 GB | ENV.md §1 |
| 拉镜像失败 | Docker 代理 `host.docker.internal:7897` 指向旧 IP（校园网换了地址，hosts 未刷新），连接被拒 | 本人把 Docker 代理改为 `http://127.0.0.1:7897` | ENV.md §8 |
| 首次启动失败 | obshell 1045 → deploy failed | 见 4.3 | `diag_boot1/SUMMARY.md` |
| ERROR 行位置错乱 | obclient 输出经管道时 stdout 全缓冲，报错行跑到日志开头 | `run_sql.sh` 加 `--unbuffered` | `02a_sfp_tcp_probe.first_run_buffered.log` vs `02a_sfp_tcp_probe.log` |
| CR 检测假阴性 | Git Bash 的 grep/awk 对 CRLF 文件报 0 个 `\r` | `grep -U`、`awk -v BINMODE=1` | `awk_checksums.log` 开头的自测 |

### 5.2 与指导书的差异（四要素）
| 指导书原写法 | 问题 | 本次做法 | 实测依据 |
|---|---|---|---|
| §2.3.4 `lines terminated by '\n'`（§2.4.7 ODC 导入同样选 `\n`） | 数据是 CRLF，`\r` 静默写入每行末列，0 警告 | `LINES TERMINATED BY '\r\n'`，导入后做 `\r` 计数校验 | 实验 A：`07_crlf_trap.log`、`07b_crlf_tight_err.log`、`verify_tpch.log` |
| §2.3.4 的 region 截图 | 数据行缺右边框、行首错位 —— 指导书自己导入的数据就带 `\r` | 用同一语句复现并量化（列宽 31 vs 30） | `07a_crlf_guide_repro.log`；指导书 PDF 第 26 页 |
| §2.3.4 用 socket 连 **sys 租户**设置 `secure_file_priv` | 该变量是租户级，sys 与 test 互相独立，设在 sys 上对 test 的导入无效 | socket 连**业务租户 test** 设置 | `02b_sfp_set_socket.log`、`02c_sfp_check.log`、`env_probe_sys.log` |
| §2.3.4 socket 路径 `/root/ob/run/sql.s-ock` | 排版错字 | `/root/ob/run/sql.sock` | `container_checks.log`（find 结果） |
| §1.5.2 `docker run … -e MINI_MODE=1` | 4.2.1.7 镜像的变量已改为 `MODE` | `-e MODE=mini` | 镜像内 `/root/boot/_env` |
| （镜像变量）`OB_ROOT_PASSWORD` 设 sys 密码 | 4.2.1.7 首启时 obshell 用新密码登录被拒（1045），deploy failed | 不设，sys 空密码 + 端口只绑本机；test 用 ALTER USER 设密码 | `diag_boot1/SUMMARY.md`、`ob_up_first_boot.log` |
| §1.5.2 `-p 2881:2881` | 端口暴露到所有网卡；sys 空密码时有风险 | `-p 127.0.0.1:2881:2881` | ENV.md §2 |
| §1.5.4 重启失败时用 `docker commit` 保存容器、改入口重建 | 绕路且会丢数据卷之外的状态 | 用命名卷持久化，只用 `docker stop/start`；重启实测 36 s | `t2_restart_test.log` |
| §2.3.2 `CREATE DATABASE tpc DEFAULT CHARACTER SET UTF8` | 库名无身份标识 | 库名 `tpch_2024212936`，字符集写 utf8mb4（OB 实际存储相同） | `00_create_database.log` |
| §2.3.3 表名、列名大写 | 租户 `lower_case_table_names=1`，大写也会存成小写 | 统一小写，类型照抄 | `01_create_tables.log` |
| §2.3.4 `set ob_query_timeout=120000000`（120 s）或拆分 lineitem | 120 s 够用，但拆分不必要 | 会话级 3600 s，一次性导入 34 s；memstore 自动冻结，未触发 -4030 | `02_load.log` |
| §2.3.4 外键不命名 | 系统生成名难以引用 | 命名 `fk_<子表>_<父表>` | `03_constraints.log` |
| §2.4 ODC 图形化 | 执行环境无 GUI | 未做，留作本人可选截图 | 4.9 |

## 6 小结要点【待本人改写】
- Windows 宿主下 Docker 是最省事的部署路线；mini 模式 6 GB 内存的分配是"系统 1 GB + sys 2 GB + test 3 GB"。镜像版本迭代很快，指导书的参数名（MINI_MODE）已过时，部署前要先读镜像自带的脚本。
- 部署失败时先看日志定位环节：这次 observer 完全健康，问题在 obd→obshell 的密码初始化；选择 sys 空密码是权衡后的结果，并用"端口只绑本机"做补偿。
- "导入成功、0 警告"不等于数据正确：CRLF 陷阱在列宽有余量时完全静默，指导书自己的截图就带着 `\r`。导入后必须用行数、`\r` 计数、校验和，最好再加一份独立于数据库的交叉验证。
- `secure_file_priv` 是租户级、只能经本地 socket 修改，体现了"数据库用户不能越权读写服务器文件"的安全设计。
- 金额用 DECIMAL：DOUBLE 累加 120 万行差 0.0014，等值查询直接查不到。
- 先导入后加约束，约束加上时会一次性校验存量数据；OB 不会为外键列自动建索引，这会影响后面的连接性能。

## 附：截图清单
见 `evidence/SCREENSHOTS_TODO.md` 第 2 章：P1 登记的 S2-1～S2-10（部署、登录、建库、secure_file_priv、导入、校验、awk、约束、抽样），P1b 追加 S2-11（实验 A：lf/crlf 对照 + 指导书截图复现）、S2-12（可选：ODC）。
