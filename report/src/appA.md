# 附录A 实验环境与复现说明

本附录汇总全部实验共用的环境，各章"实验环境"一节只写本章额外用到的工具。所有 SQL、脚本、原始日志与截图都保存在实验仓库中，目录结构见 A.7。

## A.1 硬件与系统软件

宿主机的硬件、操作系统与容器平台见[[表:t-host]]。

表题：宿主机硬件与系统软件 {#t-host w=24,76}
| 项 | 值 |
|---|---|
| 操作系统 | Windows 11 家庭版 10.0.26200；命令行使用 Git Bash（bash 5.3.15） |
| CPU | Intel i9-13980HX，32 逻辑核 |
| 内存 | 16 GB（可见 16003 MB）；OceanBase 运行时宿主空闲内存常只有约 0.5～2 GB，计时类实验前都记录了当时的空闲内存 |
| 容器平台 | Docker Desktop 4.96.3（Engine 29.9.2），WSL2 后端 |
| WSL 资源上限 | `memory=10GB`、`swap=8GB`、`autoMemoryReclaim=gradual`；Docker 可用内存约 9.71 GiB，32 个 CPU |
| 网络 | 拉取镜像经本机代理 `127.0.0.1:7897` |

## A.2 Docker 与镜像

所用镜像、容器、数据卷与端口见[[表:t-image]]。

表题：镜像与容器 {#t-image w=24,76}
| 项 | 值 |
|---|---|
| 镜像 | `oceanbase/oceanbase-ce:4.2.1` |
| digest | `sha256:c174318dd78f954e3b308494f9df464960ea26f1dae7b3696cb1ed9e782063ce`（镜像创建于 2024-06-17），启动脚本用 digest 固定版本 |
| OceanBase 版本 | 4.2.1.7（`OceanBase_CE 4.2.1.7 (r107000162024060611-…) (Built Jun 6 2024)`）；`VERSION()` 返回 `5.7.25-OceanBase_CE-v4.2.1.7` |
| 容器 | `oblab`，单机 mini 模式 |
| 数据卷 | `oblab_ob` → `/root/ob`（数据与日志，预分配后约 18.5 GB）；`oblab_obd` → `/root/.obd/cluster`（obd 部署信息，重启时据此执行 `obd cluster start`） |
| 端口 | `127.0.0.1:2881` → 2881，只绑定本机（sys 租户为空密码，不暴露到校园网） |
| 启停 | 启动 `bash scripts/ob_up.sh`（幂等：容器不存在则创建，已停止则启动，运行中只做连通性检查）；停止 `docker stop -t 120 oblab`。首次部署 148 s 到 `boot success!`，重启 36 s。只用 stop / start，不删除容器与数据卷 |
| 容器内进程 | observer、obshell（端口 2886）、obagent（端口 8088、8089）；没有 obproxy |

启动脚本实际执行的命令：

```bash
docker run -d --name oblab -p 127.0.0.1:2881:2881 \
  -e MODE=mini -e OB_MEMORY_LIMIT=6G -e OB_DATAFILE_SIZE=10G -e OB_LOG_DISK_SIZE=6G \
  -v oblab_ob:/root/ob -v oblab_obd:/root/.obd/cluster \
  oceanbase/oceanbase-ce:4.2.1@sha256:<digest>
```

镜像 4.2.1.7 支持的环境变量以容器内 `/root/boot/_env` 为准（`MODE`、`OB_MEMORY_LIMIT`、`OB_DATAFILE_SIZE`、`OB_LOG_DISK_SIZE`、`OB_ROOT_PASSWORD` 等）。本实验故意不设 `OB_ROOT_PASSWORD`，原因见 2.4.3。

## A.3 OceanBase 集群与租户

集群、租户、业务库与租户关键变量的默认值见[[表:t-tenant]]。

表题：集群、租户与关键变量 {#t-tenant w=24,76}
| 项 | 值 |
|---|---|
| 集群 | `obcluster`，单 zone `zone1`；`memory_limit=6G`、`system_memory=1G`、`datafile_size=10G`、`log_disk_size=6G`、`cpu_count=16` |
| sys 租户 | `root@sys`，空密码（以端口只绑本机作补偿）；资源单元 3 CPU、2 GB 内存、2 GB 日志盘 |
| 业务租户 | `test`（tenant_id 1002，MySQL 模式）；资源单元 13 CPU、3 GB 内存、4 GB 日志盘；memstore 上限约 1 GB |
| 其他租户 | `META$1002`（test 的元数据租户，系统自动创建） |
| 业务用户 | `root@test`，密码 `******`（启动后用 `ALTER USER` 设置） |
| 业务库 | `tpch_2024212936`，字符集 utf8mb4，排序规则 `utf8mb4_general_ci` |
| test 租户关键变量（默认值） | `sql_mode=STRICT_ALL_TABLES,NO_ZERO_IN_DATE,NO_AUTO_CREATE_USER`；`transaction_isolation=READ-COMMITTED`；`lower_case_table_names=1`；`autocommit=1`；`ob_query_timeout` 10 s；`ob_trx_timeout`、`ob_trx_idle_timeout` 均为 86400 s；`ob_trx_lock_timeout=-1` |

实验过程中留下的、有意保留的环境状态：

- test 租户的 `secure_file_priv=/root/tpch`（第 2 章为导入设置，重启后保留）。
- 自第 8 章起，8 张原始表有统计信息（`DBMS_STATS.GATHER_TABLE_STATS` 收集，不改数据与结构）；第 3、4、7 章的执行计划是在没有统计信息时取得的。
- test 租户保留了第 9 章物理备份实验的备份目的地配置（`LOG_ARCHIVE_DEST`、`DATA_BACKUP_DEST`）与卷内 `/root/ob/backup`（约 143 MB）；日志归档已关闭。
- 第 6 章对 test 租户做过一次全量合并，结束时日志盘用量 78.45%；`syslog_level` 保持 WDIAG。
- 8 张原始表（正文称原表）的数据与结构始终未改：所有修改类实验都在以 `eNN_` 命名的副本上进行（NN 为章号），每章结束删除副本，并用 `bash scripts/check_gold.sh` 与第 2 章建立的 47 项校验值逐项比对。

## A.4 客户端、驱动与工具

各章用到的客户端、驱动与辅助工具见[[表:t-tools]]。

表题：客户端、驱动与工具 {#t-tools w=30,30,40}
| 工具 | 版本 | 用途 |
|---|---|---|
| obclient（容器内） | 10.4.18-MariaDB 内核 | 运行 SQL 文件（`-c -vvv -t --unbuffered`）与交互会话，全部章节 |
| OBD、obshell、OBAgent（容器内） | 2.9.1、4.2.3.1、4.2.2 | 部署与运维、集群管理代理、监控采集（第 2 章） |
| JDK | 21.0.10（Microsoft Build of OpenJDK） | 第 5 章 JDBC 程序；JVM 固定 `-Xmx256m` 与 UTF-8 输出参数 |
| MySQL Connector/J | 8.4.0 | 第 5 章主驱动（从 Maven Central 下载并比对 SHA-1，不入库） |
| OceanBase Connector/J | 2.4.19 | 第 5 章对照驱动 |
| Python + PyMySQL | 3.13 + 1.2.4 | 第 7、9 章的多会话并发实验编排（`scripts/txn_harness.py`），以及计时汇总、报告构建等辅助脚本 |
| Git Bash | bash 5.3.15 | 运行全部 shell 脚本 |

## A.5 连接方式

运行 SQL 文件、交互会话与宿主机程序的连接方式见[[表:t-conn]]。

表题：连接方式（密码以 ****** 代替） {#t-conn w=24,76}
| 方式 | 命令或连接串 |
|---|---|
| 运行 SQL 文件并留日志 | `bash scripts/run_sql.sh [-t sys] [-f] <sql 文件>`：`sql/expNN/x.sql` 的输出写入 `logs/expNN/x.log`，日志首尾记录起止时间与退出码；内部为 `docker exec -i oblab obclient -h127.0.0.1 -P2881 -uroot@test -p****** -D tpch_2024212936 -c -vvv -t --unbuffered`。`-f` 表示出错继续，只用于预期会报错的 `*_err.sql` |
| 交互会话 | `bash scripts/ob_sql.sh`（test 租户）、`bash scripts/ob_sql.sh sys`（sys 租户） |
| 容器内本地 socket | `docker exec -it oblab obclient -S /root/ob/run/sql.sock -uroot@test -p******`（修改 `secure_file_priv` 只能用这种方式） |
| sys 租户 | `docker exec -it oblab obclient -h127.0.0.1 -P2881 -uroot@sys -Doceanbase -A`（无密码） |
| 宿主机 JDBC（第 5 章） | URL `jdbc:mysql://127.0.0.1:2881/tpch_2024212936`，用户 `root@test` |
| 宿主机 PyMySQL（第 7、9 章） | `127.0.0.1:2881`，用户 `root@test`，连接设为 `autocommit=True`，事务显式 `START TRANSACTION` |

在 Git Bash 中手工执行 `docker exec … /root/…` 之前，要先 `export MSYS_NO_PATHCONV=1`，否则 Git Bash 会把 `/root/...` 改写成 Windows 路径。

## A.6 从零复现步骤

前提：Windows + Docker Desktop（WSL2，内存上限 10 GB）+ Git Bash，能拉取 Docker Hub 镜像，宿主空闲内存尽量不少于 4 GB。以下命令都在实验仓库根目录下执行。

```bash
export MSYS_NO_PATHCONV=1                  # Git Bash：防止 /root/... 被改写
docker pull oceanbase/oceanbase-ce:4.2.1   # 拉取镜像（脚本中用 digest 固定）
bash scripts/ob_up.sh                      # 启动 oblab，设置 root@test 密码
bash scripts/load_tpch.sh                  # 建库、建表、导入、加约束、校验
bash scripts/check_gold.sh                 # 47 项逐项比对，输出 PASS / FAIL
```

`load_tpch.sh` 依次完成建库、建表、把数据文件拷进容器、设置 `secure_file_priv`、导入、校验、加 8 个主键与 8 个外键、再次校验，从空库开始约 2.5 分钟。

各章实验的入口见[[表:t-repro]]。所有章节共同的约定：SQL 文件第一句为 `SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();`；扫描大表或大批量修改的文件开头先在会话级调大 `ob_query_timeout`；预期会报错的演示放在 `*_err.sql` 中，用 `run_sql.sh -f` 运行；每章结束执行 `bash scripts/clean_copies.sh && bash scripts/check_gold.sh`。

表题：各章实验的复现入口 {#t-repro w=10,46,44}
| 章 | 入口 | 说明 |
|---|---|---|
| 1 | `sql/exp01/01_cardinality.sql`、`01b_c7_correlated_variant.sql`、`02_deviation.sql` | 只读原始表 |
| 2 | `scripts/load_tpch.sh`；对照实验 `sql/exp02/07*_crlf_*.sql`、`08_decimal_vs_double.sql` | 原始表一旦建好不再修改；`scripts/reset_tpch.sh --yes` 可按外键逆序删除 8 张表后重新导入 |
| 3 | `sql/exp03/q01_*.sql`～`q29_*.sql`；计时 `bash sql/exp03/timing/run_timing.sh sql/exp03/timing/<组>.sql` | 增删改题先运行 `dml_00_copies.sql` 建副本 |
| 4 | `sql/exp04/t1*`～`t5*`，最后 `t9_cleanup_triggers.sql` | 触发器在本章结束前删除 |
| 5 | `bash java/fetch_driver.sh` → `bash java/build.sh` → `bash java/run.sh mysql --keep` → `verify_after_run.sql` → `bash java/run.sh oceanbase` → `python scripts/exp05_compare.py` | 前提：JDK 21，能访问 Maven Central |
| 6 | `sql/exp06/` 下各 SQL 与 `*.sh`（容器内命令一律经 `sh_run.sh` 留证） | 临时调高的日志级别在脚本内立即恢复；日志盘超过 90% 时停写 |
| 7 | `sql/exp07/t1*`～`t4*`；分区 DDL 并发：`txn_harness.py --scenarios exp07_scenarios --chapter exp07 --all`；计时 `sql/exp07/timing/` | 各文件之间有先后依赖，按 README 中的顺序执行 |
| 8 | `sql/exp08/t0_*` → `t21` … `t238`；计时 `sql/exp08/timing/` | 先收集 8 张原始表的统计信息（之后保留） |
| 9 | `sql/exp09/t0_setup.sql`；多会话 `./.venv/Scripts/python.exe scripts/txn_harness.py --all` | 先 `python -m venv .venv` 并安装 `requirements.txt`（PyMySQL 1.2.4） |

## A.7 仓库目录结构

实验仓库的主要文件与目录见[[表:t-repo]]。

表题：实验仓库的目录结构 {#t-repo w=24,76}
| 路径 | 内容 |
|---|---|
| `README.md` | 仓库说明与各章复现命令 |
| `ENV.md` | 环境事实：版本、容器、连接方式、校验值、各章实测的 OceanBase 行为 |
| `scripts/` | 部署、导入、重建、运行 SQL、校验、清理副本、多会话编排等脚本 |
| `sql/expNN/` | 各章 SQL，NN 与报告章号一致（exp06～exp09 分别对应指导书 06-1、06-2、07、08） |
| `logs/expNN/` | 与 SQL 同名的原始输出日志，不手工修改 |
| `java/` | 第 5 章 JDBC 工程（驱动 jar 与编译产物不入库） |
| `notes/expNN.md` | 各章实验记录 |
| `evidence/` | 截图与截图清单 |
| `report/` | 本报告的源文件（`src/`）、版式配置（`meta.json`）与构建脚本 |
| `docs/` | 实验规划与事实核验文档 |
