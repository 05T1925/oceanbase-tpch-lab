# ENV.md · 实验环境事实

> P1 建立于 2026-11-17。环境有变化就更新本文件并在提交信息里注明。所有数字都能在 `logs/exp02/` 找到出处。

## 1 主机与 Docker

| 项 | 值 | 出处 |
|---|---|---|
| 操作系统 | Windows 11 家庭版 10.0.26200；Shell：Git Bash（bash 5.3.15） | 实测 |
| CPU | Intel i9-13980HX，32 逻辑核 | 实测 |
| 物理内存 | 16 GB（可见 16003 MB）；**OB 运行时宿主可用内存仅约 0.5～2 GB** | 实测，见 §8 已知问题 |
| Docker | Docker Desktop 4.96.3，Engine 29.9.2，WSL2 后端 | `docker version` |
| WSL 限额 | `%USERPROFILE%\.wslconfig`：`memory=10GB`、`swap=8GB`、`autoMemoryReclaim=gradual`（用户已调整） | 文件内容 |
| Docker 可用内存 | `MemTotal=10422968320`（≈9.71 GiB），容器内 `free -m` total 9940 MB；NCPU 32 | `docker info`、`logs/exp02/container_checks.log` |
| Docker 磁盘 | VHDX 在 C 盘（`AppData\Local\Docker\wsl`），C 盘剩余 ≈97 GB（P1 开始时） | 实测 |
| Docker 代理 | Settings → Resources → Proxies：`http://127.0.0.1:7897`（Clash Verge）。原值 `host.docker.internal:7897` 因校园网换 IP、hosts 未刷新而失效，用户手工改为 127.0.0.1 | 见 §8 |

## 2 镜像与容器

| 项 | 值 |
|---|---|
| 镜像 | `oceanbase/oceanbase-ce:4.2.1`（tag 列表中第一个就拉取成功，未再试 4.2.1.0/.9/.10） |
| digest | `sha256:c174318dd78f954e3b308494f9df464960ea26f1dae7b3696cb1ed9e782063ce`（镜像创建于 2024-06-17） |
| OB 实际版本 | **4.2.1.7**（`OceanBase_CE 4.2.1.7 (r107000162024060611-69b64b84b656a4cfa126dab60b4e66dc1bc156ca) (Built Jun 6 2024)`）；`VERSION()` = `5.7.25-OceanBase_CE-v4.2.1.7` |
| 客户端 | 容器内 `obclient Ver Distrib 10.4.18-MariaDB` |
| 容器名 | `oblab` |
| 启动脚本 | `bash scripts/ob_up.sh`（幂等：不存在→run，已停→start，运行中→只做连通性检查） |
| 卷 | `oblab_ob → /root/ob`（数据+clog，预分配后 ≈18.5 GB）、`oblab_obd → /root/.obd/cluster`（obd 部署信息，决定重启走 `obd cluster start`） |
| 端口 | `127.0.0.1:2881 → 2881`（**只绑本机**：sys 为空密码，不暴露到校园网） |
| 停止 | `docker stop -t 120 oblab`（给 obd 优雅停机时间；实测 8 s 停完）。**只用 stop/start，不 rm** |

实际启动命令（`scripts/ob_up.sh`）：
```bash
docker run -d --name oblab -p 127.0.0.1:2881:2881 \
  -e MODE=mini -e OB_MEMORY_LIMIT=6G -e OB_DATAFILE_SIZE=10G -e OB_LOG_DISK_SIZE=6G \
  -v oblab_ob:/root/ob -v oblab_obd:/root/.obd/cluster \
  oceanbase/oceanbase-ce:4.2.1@sha256:c174318dd78f954e3b308494f9df464960ea26f1dae7b3696cb1ed9e782063ce
```
- 镜像 4.2.1.7 支持的变量（容器内 `/root/boot/_env`）：`MODE`(MINI/NORMAL/SLIM，默认 MINI)、`OB_MEMORY_LIMIT`、`OB_DATAFILE_SIZE`、`OB_LOG_DISK_SIZE`、`OB_ROOT_PASSWORD`(=sys 密码)、`OB_SYSTEM_MEMORY`、`OB_TENANT_NAME`、`OB_TENANT_MINI_CPU/MEMORY_SIZE/LOG_DISK_SIZE`、`FASTBOOT`、`EXIT_WHILE_ERROR`。**没有** `OB_SYS_PASSWORD`、`OB_TENANT_PASSWORD`。
- **故意不设 `OB_ROOT_PASSWORD`**：设了以后首启失败（bootstrap 成功后 obshell 用该密码登录报 1045 → `deploy failed`），诊断见 `logs/exp02/diag_boot1/SUMMARY.md`。
- 时间：首次 run → `boot success!` 148 s；`docker start` 重启 → 36 s（`logs/exp02/ob_up_boot.log`、`logs/exp02/t2_restart_test.log`）。
- 容器内进程：observer、obshell（daemon+server，端口 2886）、obagent（ob_agentd/monagent/mgragent）；**无 obproxy**。

## 3 集群 / 租户 / 用户

| 项 | 值 |
|---|---|
| 集群 | `obcluster`，单 zone `zone1`，`memory_limit=6G`、`system_memory=1G`、`datafile_size=10G`、`log_disk_size=6G`、`cpu_count=16`、`syslog_level=WDIAG`（参数显示值） |
| sys 租户 | `root@sys`，**空密码**；Unit：3 CPU / 2 GB 内存 / 2 GB 日志盘 |
| 业务租户 | `test`（tenant_id 1002，MySQL 模式）；Unit：**13 CPU / 3 GB 内存 / 4 GB 日志盘**；memstore_limit ≈ 1 GB，freeze_trigger ≈ 650 MB |
| 业务用户 | `root@test`，密码 **`ObTest2936`**（镜像首启为空，`ob_up.sh` 用 `ALTER USER root IDENTIFIED BY …` 设置——指导书 02 §1.5 也是这么改密码的） |
| 其它 | `META$1002`（test 的 meta 租户，系统自动创建）；镜像还建了用户 `test@test`（库 `test.*` 权限），本实验不用 |
| 业务库 | **`tpch_2024212936`**，`DEFAULT CHARACTER SET = utf8mb4`，collation `utf8mb4_general_ci` |
| 关键变量（test 租户默认值） | `sql_mode=STRICT_ALL_TABLES,NO_ZERO_IN_DATE,NO_AUTO_CREATE_USER`；`transaction_isolation=READ-COMMITTED`；`lower_case_table_names=1`；`recyclebin=0`；`autocommit=1`；`foreign_key_checks=1`；`ob_query_timeout=10000000`(10 s)；`ob_trx_timeout=86400000000`；`ob_trx_idle_timeout=86400000000`；`ob_trx_lock_timeout=-1`；`secure_file_priv=/root/tpch`（P1 设置，重启后保留） |

## 4 连接方式

| 方式 | 命令 / 串 |
|---|---|
| 运行 SQL 文件（留日志） | `bash scripts/run_sql.sh [-t sys] [-D 库\|-] [-S] [-f] [-o 日志] <sql>` → `sql/expNN/x.sql` 写 `logs/expNN/x.log`；内部是 `docker exec -i oblab obclient -h127.0.0.1 -P2881 -uroot@test -pObTest2936 -D tpch_2024212936 -c -vvv -t --unbuffered` |
| 交互会话 | `bash scripts/ob_sql.sh`（test）/ `bash scripts/ob_sql.sh sys`；等价于 `docker exec -it oblab obclient -h127.0.0.1 -P2881 -uroot@test -pObTest2936 -D tpch_2024212936 -c -A`（mintty 下自动加 winpty） |
| 容器内本地 socket | `docker exec -it oblab obclient -S /root/ob/run/sql.sock -uroot@test -pObTest2936`（改 `secure_file_priv` 只能走这个） |
| sys 租户 | `docker exec -it oblab obclient -h127.0.0.1 -P2881 -uroot@sys -Doceanbase -A`（无 `-p`） |
| 宿主机 JDBC | URL `jdbc:mysql://127.0.0.1:2881/tpch_2024212936`，用户名 `root@test`，密码 `ObTest2936` |
| 手敲 docker exec 前 | **先 `export MSYS_NO_PATHCONV=1`**，否则 Git Bash 把 `/root/...` 改写成 Windows 路径 |

## 5 数据

| 项 | 值 |
|---|---|
| 源数据 | 课程资料 `OceanBase-实验指导书\tpc-h数据\*.txt`（只读），CRLF，`|` 分隔，行尾无多余分隔符 |
| 容器内路径 | `/root/tpch/*.txt`（`scripts/copy_tpch_data.sh`，`docker cp` 直接从中文路径成功） |
| 中转目录 | `E:\oblab\tpch\` 仅作兜底，**P1 实际未使用、未创建** |
| 导入耗时（首次 / reset 复测） | region 0.059/0.018 s，nation 0.022/0.016 s，supplier 0.116/0.050 s，part 1.422/0.956 s，partsupp 4.763/4.400 s，customer 0.979/0.897 s，orders 9.687/6.888 s，**lineitem 33.979/37.004 s**（`logs/exp02/02_load.log`、`logs/exp02/reset_20261117_010820/02_load.log`） |
| 加约束耗时（首次） | lineitem 主键 19.781 s（离线 DDL 重组）、orders 主键 3.610 s、partsupp 主键 3.440 s，其余每条 0.25～1.2 s（`logs/exp02/03_constraints.log`） |
| 约束 | 8 PK + 8 FK（外键命名 `fk_<子表>_<父表>`，全部 RESTRICT）；OB 加外键**不会**为子表列自动建索引（金表共 8 个索引 = 8 个主键） |

## 6 金表基线（P1 建立，之后每阶段 `bash scripts/check_gold.sh` 比对）

机读基线：`sql/exp02/gold_baseline.tsv`（47 项）；人读日志：`logs/exp02/verify_tpch.log`。数值项已与宿主机 awk 在原始 txt 上的独立计算**逐位一致**（`logs/exp02/awk_checksums.log`）。

| 项 | 值 | awk |
|---|---|---|
| 行数 region / nation / supplier / part | 5 / 25 / 2000 / 40000 | 一致 |
| 行数 partsupp / customer / orders / lineitem | 160000 / 30000 / 300000 / 1199969 | 一致 |
| 末列以 `\r` 结尾的行数（8 表） | 全部 0；阳性对照 `CONCAT('x',CHAR(13)) LIKE CONCAT('%',CHAR(13))` = 1 | 原始文件 8 表每一行都是 CRLF |
| 末列最大长度 / 上限 | r 28/152，n 114/152，s 100/101，p 22/23，ps 198/199，c 116/117，o 19/79，l 43/44 | 一致 |
| sum(l_extendedprice) | 43494521137.78 | 一致 |
| sum(l_quantity) | 30639852.00 | 一致 |
| min / max(l_shipdate) | 2015-01-02 / 2021-12-01 | 一致 |
| sum(o_totalprice) | 42971872507.56 | 一致 |
| sum(ps_supplycost) | 80061021.67 | 一致 |
| sum(c_acctbal) | 133753560.27 | 一致 |
| sum(s_acctbal) | 8690331.21 | 一致 |
| sum(p_retailprice) | 56779840.00 | 一致 |
| 整行 CRC 和 region / nation / supplier / part | 11945322824 / 54858902867 / 4264789146345 / 85862315996157 | （库内基线） |
| 整行 CRC 和 partsupp / customer / orders / lineitem | 342842585844348 / 64659130927079 / 643769946054224 / 2578032286299839 | （库内基线） |
| 结构：列 / 主键 / 外键 / 索引 / 触发器 | 61 / 8 / 8 / 8 / 0 | — |

## 7 本阶段实测的环境类结论（U 清单 + §8 D 条目）

| # | 问题 | 结论 | 证据 |
|---|---|---|---|
| U1 | `LINES TERMINATED BY '\r\n'` 能否干净导入 | **能**：8 表 0 Skipped / 0 Warnings，末列 `\r` 计数全 0（带阳性对照）；awk 证实原始文件每行都是 CRLF | `logs/exp02/02_load.log`、`verify_tpch.log`、`awk_checksums.log` |
| U2 | `secure_file_priv` 能否在业务租户用本地 socket 设置 | **能**：socket 连 `root@test` 设为 `/root/tpch` 成功，新会话可见；经 TCP 设置报 `ERROR 1235 (0A000): modify SECURE_FILE_PRIV not by unix socket connection not supported`；初值为**空串**（非 NULL）；sys 租户上的值独立（也是空串） | `02a_sfp_tcp_probe*.log`、`02b_sfp_set_socket.log`、`02c_sfp_check.log`、`env_probe_sys.log` |
| U12 | 镜像是否带 obproxy | **不带**：无进程，`/root/pkg` 与 obd 仓库都没有 obproxy 包。第 6 章 ODP 日志按"不可得 + OBServer 侧替代"写 | `logs/exp02/container_checks.log` |
| U13 | 镜像 tag | `4.2.1` 存在，实际是 4.2.1.7（digest 见 §2） | `docker inspect` |
| U14 | mini 模式导入 lineitem 是否触发 -4030 | **不触发**：一次性 LOAD DATA 120 万行 34 s 完成；期间 memstore 自动冻结（freeze_cnt 1→3），无需分批/手动 MINOR FREEZE | `logs/exp02/02_load.log` |
| U15 | `ONLY_FULL_GROUP_BY` 是否默认开启 | **不开启**：`sql_mode=STRICT_ALL_TABLES,NO_ZERO_IN_DATE,NO_AUTO_CREATE_USER`（与 D15 一致） | `logs/exp02/env_probe_test.log` |
| D1 | CHECK 是否强制 | **强制**：违例 `ERROR 3819 (HY000): check constraint violated`，违例行未写入 | `env_probe_test.log` |
| D4 | EXCEPT / MINUS / INTERSECT | **三者都支持** | `env_probe_test.log` |
| D15 | sql_mode 默认值 | 与文档一致（含 `NO_AUTO_CREATE_USER`） | 同 U15 |
| 新 | 加主键/外键是否校验存量数据 | **都校验**：孤儿行加外键报 `ERROR 5785 (HY000): cannot validate (…) - parent keys not found`（外键不建立）；重复值加主键报 `ERROR 1062 (23000): Duplicated primary key` | `logs/exp02/04_fk_validation_probe.log` |
| 新 | 默认隔离级别 | READ-COMMITTED（与指导书 08 §1.2.3 一致） | `env_probe_test.log` |

## 8 已知问题与注意事项

1. **宿主内存紧**：16 GB 机器，OB 运行时宿主可用常在 0.5～2 GB。计时类实验（第 8 章）前请关掉浏览器、ChatGPT 等大程序，并在 notes 记录当时的可用内存。
2. **sys 租户空密码**是有意为之（见 §2）；若将来要给 sys 设密码，必须同时 `obd cluster edit-config obcluster` 改 `root_password`，否则容器重启时 obd 连不上（社区帖 ask.oceanbase.com/t/topic/35610449）。
3. **Docker 代理**：若再出现拉镜像时 `dial tcp 10.21.x.x:7897 … refused`，是 hosts 里 `host.docker.internal` 指向旧 IP；代理地址用 `127.0.0.1:7897` 可避免。
4. **Git Bash 坑（新增两条）**：MSYS 版 `grep`、`gawk` 默认文本模式读文件会**吞掉 `\r`** → 检查 CRLF 必须 `grep -U` / `awk -v BINMODE=1`（`grep -c $'\r'` 对 CRLF 文件也返回 0）。原有两条：`MSYS_NO_PATHCONV=1`；仓库 `.gitattributes` 强制 LF。另：`MSYS_NO_PATHCONV=1` 后传给 docker.exe 的本地路径要先 `cygpath -w`。
5. **obclient 行为**：经管道输出时必须 `--unbuffered`，否则 ERROR 行跑到日志开头（`run_sql.sh` 已加；对照见 `logs/exp02/02a_sfp_tcp_probe.first_run_buffered.log`）；即使加了，ERROR 行也可能出现在出错语句回显的**紧上方**。`-f/--force` 时退出码恒为 0，以日志 ERROR 行为准。`-c` 会把纯注释行当作空语句回显（`Query OK, 0 rows affected`），无害。
6. **超时**：会话默认 `ob_query_timeout=10s`，扫 lineitem 的重查询要在 SQL 文件开头 `SET ob_query_timeout = …`（会话级，不改 GLOBAL）。
7. **库 `test`**：test 租户自带一个名为 `test` 的空库，`env_probe_test.sql` 的 CHECK 探针表建在那里并已删除。
8. **obagent 残留 pid 导致 boot failed（2026-11-30）**：Docker Desktop 非正常退出后，容器内 `/root/obagent/run/ob_agentd.pid` 残留，下次启动时 observer 已 ACTIVE，但 obagent 报 `open /root/obagent/run/ob_agentd.pid: file exists`（obd 显示 `agentd_exited_quickly`），镜像启动脚本打印 `boot failed!` 后容器退出（exit 1）。处理：`docker start oblab` 后立即 `docker exec oblab rm -f /root/obagent/run/ob_agentd.pid`（observer 约 2 分钟后才启动 obagent，时间够），等 `boot success!` 后再跑 `bash scripts/ob_up.sh` 做连通性检查。只删 pid 文件，不动卷与数据。
   **同类情形（2026-12-01 执行窗口遇到）**：obshell 的 `/root/ob/run/daemon.pid` 也可能残留，报 `obshell failed` / `open /root/ob/run/daemon.pid: file exists`，容器约 3 秒就退出、来不及 exec。统一做法：`docker start oblab` 后立即执行 `docker exec oblab rm -f /root/obagent/run/ob_agentd.pid /root/ob/run/daemon.pid`（两个一起删；文件不存在时 `-f` 不报错），等 `boot success!`（约 2 分钟）再跑 `ob_up.sh`。若容器退出太快、exec 失败，就重复一次 `docker start` + `rm`。诊断时可用 `docker cp oblab:/root/.obd/log ./obdlog` 从已停止的容器只读取日志。

## 9 P1b 追加的事实（2026-11-17）

| 项 | 结论 | 证据 |
|---|---|---|
| 组件版本 | OBD **2.9.1**、obshell **4.2.3.1**、OBAgent 4.2.2；无 obproxy / OCP Express / Prometheus / Grafana / 运行中的 ob-configserver | `logs/exp02/09_component_versions.log` |
| 容器内监听端口 | 2881（SQL，**唯一映射到宿主**）、2882（RPC）、2886（obshell，仅容器内 127.0.0.1）、8088（monagent）、8089（mgragent） | 同上 |
| LOAD DATA 遇超长值 | 严格模式下报 `ERROR 1406 (22001): Data too long for column`（**不带列名和行号**），整条 LOAD 回滚（表内 0 行） | `logs/exp02/07b_crlf_tight_err.log` |
| `'\n'` 导入 CRLF 文件 | 列宽有余量时 0 Warnings、`SHOW WARNINGS` 为空，末列静默带 `\r` | `logs/exp02/07_crlf_trap.log` |
| 优化器利用外键 | `NOT EXISTS` 反连接若能由外键推出必为空，计划退化为带 `startup_filter([0])` 的扫描、不读子查询表；连接键写成 `col + 0` 可阻止这一改写 | `logs/exp01/01_cardinality.log`（C9） |
| CASE 中的相关子查询 | 计划为 `SUBPLAN FILTER`，逐行执行（30000 行 63.5 s）；改写为 LEFT JOIN 后 0.038 s | `logs/exp01/01b_c7_correlated_variant.log` |
| DOUBLE 累加 | `SUM(CAST(l_extendedprice AS DOUBLE))` = 43494521137.7786（DECIMAL 为 …137.78），多次运行结果稳定 | `logs/exp02/08_decimal_vs_double.log` |

## 10 P2 追加的事实（2026-11-17，第 3 章）

| 项 | 结论 | 证据 |
|---|---|---|
| 主键推理短路 GROUP BY | 分组键包含主键时，`GROUP BY … HAVING COUNT(*) > 1` 被判恒假：计划只剩带 `startup_filter([0])` 的扫描，0 s 返回空集（与 §9"外键消除反连接"同类）；`col + 0` 可阻止 | `logs/exp03/q22_superkey.log` |
| 派生表别名 | MySQL 模式下 **FROM 子查询不加别名也不报错**（MySQL 报 1248），计划中自动命名 `VIEW1` | `logs/exp03/q19b_noalias_probe.log` |
| 中文弯引号 | `AS ‘Rank’` 不报错：弯引号（U+2018/2019）被当成不加引号标识符的字符，列名就是 `‘Rank’` | `logs/exp03/q29b_curly_quote_probe.log`、`q29_err.log` |
| 保留字 | `rank` 不是保留字，`AS rank` 可用（MySQL 8.0 中是保留字） | `logs/exp03/q29_rank.log` |
| ONLY_FULL_GROUP_BY | 会话级开启后，`GROUP BY 主键` 而 SELECT 依赖于主键的列（n_name）仍报 `ERROR 1055`——不识别主键函数依赖（MySQL 5.7.5+ 会放行） | `logs/exp03/q18_err.log` |
| UNIQUE 谓词 | `WHERE UNIQUE (子查询)` 报 `ERROR 1064` | `logs/exp03/q22_err.log` |
| 子查询改写 | `> SOME` 执行为 NESTED-LOOP SEMI JOIN（不改写为 `> MIN`）；`>= ALL` 改写为 NESTED-LOOP ANTI JOIN；`EXISTS`（父表主键）改写为 HASH JOIN；`IN`（子表）展开为"子查询去重 + 主键点查"；不相关子查询走 `init_plan`（只算一次） | `logs/exp03/q15_some.log`、`q16_all.log`、`q17a_exists_japan.log`、`q14_in_vs_join.log`、`q28_update_case.log` |
| CTE | 只引用一次时内联；引用两次时 `TEMP TABLE TRANSFORMATION` 物化 | `logs/exp03/q20_with.log`、`q21_with_max.log` |
| CREATE TABLE … LIKE | 复制主键，**不复制外键** | `logs/exp03/dml_00_copies.log` |
| 大事务 DML | 单事务 INSERT…SELECT 120 万行 13.0 s、UPDATE 120 万行 44.1 s、DELETE 29.6 万行 14.6 s，均未触发 -4030（memstore 最高约 392 MB，期间自动冻结） | `logs/exp03/dml_00_copies.log`、`q28_update_case.log`、`q26_delete.log` |
| 可查的系统视图 | test 租户可查 `oceanbase.GV$OB_SQL_AUDIT`（含 sid、elapsed_time、is_hit_plan）与 `oceanbase.GV$OB_MEMSTORE` | `logs/exp03/timing/*.log` |
| 容器空闲 CPU | `docker stats` 空闲时约 70～90%（不到 1 核，OB 后台线程常态） | `logs/exp03/timing_summary.md` |

## 11 P3 追加的事实（2026-11-17，第 4 章）

| 项 | 结论 | 证据 |
|---|---|---|
| CHECK 影响外键消除 | 子表上只要有一条**含函数或 CAST 的 CHECK**（如 `CAST(LEFT(ph,2) AS UNSIGNED) >= 10`，哪怕不涉及外键列），`NOT EXISTS` 反连接就**不再**被外键消除（仍是 HASH ANTI JOIN）；只含比较运算的 CHECK 不影响。外键内部标志（`oceanbase.__all_foreign_key` 的 enable/validate/rely）相同。实测规律，内部原因未查明 | `logs/exp04/t1e_fk_elimination_probe.log` |
| 可空 UNIQUE 与短路 | 可空的 UNIQUE 列做 `GROUP BY … HAVING COUNT(*) > 1` **不**被短路（多个 NULL 同组）；补上 NOT NULL 后被短路为 `startup_filter([0])` | `logs/exp04/t1c_alter_add_constraints.log` ⑤、`t2_violations_err.log` |
| 主键 → 聚集化简 | 按主键分组的 `COUNT(DISTINCT 列)` 被改写成逐行的 `CASE WHEN 列 IS NOT NULL THEN 1 ELSE 0 END`，分组被消除 | `logs/exp04/t4_fd.log` ⑥ |
| 约束报错 | NOT NULL `1048`、主键/唯一 `1062`（带键名）、无默认值 `1364`、CHECK `3819 check constraint violated`（**不带约束名**）、外键子表 `1452` / 父表 `1451`（**不带约束名与键值**）、MODIFY NOT NULL 遇存量 NULL `1138`、SET NULL 外键用于 NOT NULL 列 `1830`（建外键时即报）、ADD CHECK 遇存量违规 `3819`、ADD FK 遇孤儿 `5785` | `logs/exp04/t2_*.log`、`t3*_*.log`、`t5e_*.log` |
| 多重违规 | 一条语句同时违反主键重复与 NOT NULL，只报 `1048`（非空先检查） | `logs/exp04/t2_violations_err.log` C19 |
| DDL 语法 | `ALTER TABLE … DROP CONSTRAINT fk` 与 `DROP FOREIGN KEY fk` **都可用**；`ALTER COLUMN … SET NOT NULL`（PostgreSQL 语法）报 `1064`，`ALTER COLUMN … SET/DROP DEFAULT` 可用；主键的约束名被忽略，统一为 `PRIMARY`；`information_schema.CHECK_CONSTRAINTS` 存在 | `logs/exp04/t1_err.log`、`t1d_compare.log`、`t3e_cascade_err.log` |
| 级联回显 | `ON UPDATE/DELETE CASCADE`、`SET NULL` 连带修改的子行**不计入** `rows affected`（回显只有父表的 1 行） | `logs/exp04/t3e_cascade_err.log`、`t3f_set_null_err.log` |
| 触发器 | 经 `run_sql.sh`（管道 + `DELIMITER $$`）创建正常，`character_set_client = utf8mb4`；`SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = 变量` 可用（`1644` + 自定义消息）；触发器修改本表 → `1442`（**主键不重复的插入也失败**）；`SELECT … INTO` 查不到行时变量保持 NULL、`SHOW WARNINGS` 为空；`CREATE TABLE … LIKE` 不复制触发器 | `logs/exp04/t5*_*.log` |
| REPLACE 语义 | `REPLACE` = 删除 + 插入：触发 DELETE 触发器；被 RESTRICT 外键引用时报 `1451`；被 CASCADE 外键引用时子行被静默删除。`INSERT … ON DUPLICATE KEY UPDATE` 回显 2 / 1 / 0（更新 / 插入 / 未变） | `logs/exp04/t5c_odku_vs_replace_err.log` |
| 断言 | `CREATE ASSERTION` → `1064` | `logs/exp04/t5f_orders_balance_err.log` |
| 数据事实（新） | **supplier.s_address 全表只有 1 个取值 `0000000000`**（原始 txt 亦然），与 p_name/p_type/l_shipinstruct 同属单值列 | `logs/exp04/t1a_analysis.log` ③、`t4_fd.log` ④ |

## 12 P4 追加的事实（2026-11-17，第 9 章事务）

| 项 | 结论 | 证据 |
|---|---|---|
| 多会话客户端 | 宿主机 `lab/.venv` + **PyMySQL 1.2.4**（`requirements.txt`）可直连 `127.0.0.1:2881`（`root@test`），握手、utf8mb4 无问题；pymysql 默认 `autocommit=False`，编排器显式设 True。`pymysql.__version__` 返回兼容 mysqlclient 的假版本号 2.2.8，真实版本看 `pymysql.VERSION_STRING` | `scripts/txn_harness.py`、`logs/exp09/*.md` 表头 |
| U11 锁视图 | **test 租户可直接查 `oceanbase.GV$OB_LOCKS`**（列：SVR_IP, SVR_PORT, TENANT_ID, TRANS_ID, TYPE, ID1, ID2, LMODE, REQUEST, CTIME, BLOCK）。一次 DML 持有 TM（ID1=tablet_id，RX）、TR（ID2=`持有者事务号-{"INT":主键}`，X）、TX（ID1=事务号，X）；等待者对该行 TR 与**持有者的 TX** 都 `REQUEST=X, BLOCK=1` | `logs/exp09/t9_lock_view.md` |
| 事务视图 | test 租户可查 `GV$OB_TRANSACTION_SCHEDULERS`：SESSION_ID（= CONNECTION_ID）、TX_ID、STATE（EXPLICIT_ACTIVE / IMPLICIT_ACTIVE / ABORTED）、**ISOLATION_LEVEL**（事务真实级别）、**SNAPSHOT_VERSION**（RC 为 NULL；RR/SER 在第一条语句时赋值，为纳秒时间戳）、ACTIVE_TIME（= START TRANSACTION 时刻）、CAN_EARLY_LOCK_RELEASE；另有 `GV$OB_TRANSACTION_PARTICIPANTS` | `t7_*`、`t9_lock_view.md` |
| 隔离级别设置 | RC / RR / SERIALIZABLE 可设，变量与服务端分别显示；**READ UNCOMMITTED 被拒**：`SET SESSION TRANSACTION … READ UNCOMMITTED` → `1235 isolation level is not supported`，变量写法 → `1235 Isolation level READ-UNCOMMITTED not supported`，级别保持原值（基线 E18 ① 的"映射为 RC"系从 RC 出发时的误判）；`SET TRANSACTION` 只作用于下一个事务且变量看不出；事务中 `SET TRANSACTION` → `1568`；`START TRANSACTION ISOLATION LEVEL …` → 1064；`SET GLOBAL transaction_isolation` 可改租户默认值（已恢复为 READ-COMMITTED）；`START TRANSACTION WITH CONSISTENT SNAPSHOT` 可执行但不提前建快照；`START TRANSACTION READ ONLY` 中写入 → `1792` | `logs/exp09/t7_isolation_syntax_err.log`、`t7_set_txn_vs_session.md`、`t7_global_isolation.md`、`t7_rr_snapshot_point.md` |
| RR / SERIALIZABLE 语义 | 快照隔离（SI）+ 先更新者胜：RR 事务 UPDATE / `FOR UPDATE` / INSERT 一行，若该行在本事务快照后被他人提交修改 → **`6235 can't serialize access for this transaction`**（语句级，事务存活）；SERIALIZABLE 行为与 RR 相同，**允许写偏斜** | `t7_rr_for_update.md`、`t7_*_write_skew.md`、`t8_*_rr.md`、`t11_case1_*.md` |
| 错误影响范围 | 语句级：3819、1062、1064、1205、6235、语句超时 4012（事务存活、锁仍持有）；事务级：死锁 1213（之后语句 1213、COMMIT 6002）、事务超时（之后语句 4012 "Transaction timeout occurred"、COMMIT 6002）、空闲超时（6002 "Transaction idle timeout occurred"，状态 ABORTED）；DDL 隐式提交当前事务 | `notes/exp09.md` 总表①、`t6_*.md` |
| 锁等待超时 | 报 `1205`（SQL 审计 ret_code −6003），只回滚该语句；被语句超时截断时也报 1205 而非 4012，且总比语句超时早约 0.09 s（9.907 / 4.913 / 7.904 s）；**`ob_trx_lock_timeout` 只对显式事务中的语句生效**，自动提交单条语句只受 `ob_query_timeout` 约束 | `t11_lockwait_*.md` |
| 死锁检测 | LCL 在闭环后约 0.09～0.52 s 检出；**牺牲 START TRANSACTION 最晚的事务**（与谁闭合环、谁先执行 DML 无关）；死锁历史 test 租户 `DBA_OB_DEADLOCK_EVENT_HISTORY`、sys 租户 `CDB_OB_DEADLOCK_EVENT_HISTORY`（REPORT_TIME/CREATE_TIME 以 UTC 显示），`PRIORITY = 2^64 − 1 − 事务开始时刻(µs)`，牺牲者 priority 最小 | `t11_deadlock_*.md`、`logs/exp09/t11_deadlock_history.log` |
| 锁语法 | `LOCK TABLES … WRITE/READ`、`UNLOCK TABLES` 可执行但**不加任何锁**（他会话照常更新）；`LOCK TABLE … IN EXCLUSIVE MODE`、`FOR SHARE`、`SKIP LOCKED` → 1064；`LOCK IN SHARE MODE` 可执行但持有 **X** 行锁；`FOR UPDATE NOWAIT` 与 `FOR UPDATE WAIT 1` 遇锁都立即 1205；FOR UPDATE 只锁满足条件的行（非索引条件 72 行 → 72 个 TR），不存在的行不加锁（无间隙锁） | `t10_lock_syntax_err.log`、`t10_lock_tables.md`、`t10_row_lock.md`、`t11_case*.md` |
| DDL 与事务 | DDL 先隐式提交当前事务；`ADD COLUMN`（在线，0.06～0.16 s）不等待持锁 DML 事务；`DROP COLUMN`（离线，约 1.2 s）要等已有事务结束（实测阻塞 7.1 s，于持锁事务提交后约 1.1 s 完成），这种等待不出现在 GV$OB_LOCKS 中；DROP 再 ADD 同名列数据丢失 | `t3_*.md`、`t10_ddl_vs_dml.md`、`t10_offline_ddl_vs_dml.md` |
| autocommit | `SET autocommit = 0` 可用，DML 隐式开启事务（IMPLICIT_ACTIVE），断开连接即回滚；服务端清理断开会话是异步的（断开后十几毫秒内事务条目可能仍在） | `t2_commit_rollback.md` |
| 锁管理参数 | `ob_trx_lock_timeout=-1`、`ob_query_timeout=10 s`、`ob_trx_timeout=ob_trx_idle_timeout=86400 s`（会话 = 全局）；`enable_early_lock_release=True`（租户级、动态）；`trx_try_wait_lock_timeout` **不存在**；隐藏参数 `_lcl_op_interval=30ms`（0 关闭死锁检测）；`lock_wait_timeout=31536000`（MySQL 兼容变量，不控制 OB 行锁） | `logs/exp09/t12_lock_params.log` |
| 物理备份（T13） | sys 租户为 test 设 `LOG_ARCHIVE_DEST='LOCATION=file:///root/ob/backup/archive'` → `ARCHIVELOG TENANT = test` 约 22 s 进入 DOING → `DATA_BACKUP_DEST='file:///root/ob/backup/data'` → `BACKUP TENANT = test` 140 s 完成：备份集 1 FULL / SUCCESS / AVAILABLE，input 340671708 B → output 79943889 B（76.24 MiB），608 tablet / 162 宏块，min_restore_scn 2026-11-17 13:25:06.836（视图与文件名中的时间为 UTC）；卷内 archive 63 M + data 80 M。sys 发起时多一条 tenant 1 的 CLUSTER 级发起任务 | `logs/exp09/t13*_*.log` |
| 备份后的系统配置 | **归档已关闭**（STOP，三租户 NOARCHIVELOG）；**保留** test 的 `LOG_ARCHIVE_DEST`、`DATA_BACKUP_DEST` 两项配置与卷内 `/root/ob/backup`（约 143 MB）；再次开启归档或备份前注意目的地已非空 | `logs/exp09/t13j_final_state_sys.log` |
| 恢复租户资源 | 节点 CPU 16/16、内存 5.00/5.00 GB、日志盘 6.00/6.00 GB 均已分配完；`__min_full_resource_pool_memory = 2 GiB`：1 G 资源池 → 1235（低于下限），2 G → `4733 zone 'zone1' resource not enough to hold 1 unit`。mini 模式下无法再建恢复租户 | `logs/exp09/t13i_restore_feasibility_sys_err.log` |

## 13 P5 追加的事实（2026-11-17，第 5 章 JDBC）

| 项 | 结论 | 证据 |
|---|---|---|
| Java 工具链 | JDK **21.0.10**（Microsoft Build of OpenJDK，`C:/Users/28641/.jdk/jdk-21.0.10`），javac 同版本；Maven 3.9.16 已装未用。`native.encoding = GBK`：只设 `-Dfile.encoding=UTF-8` 时 stdout 仍输出 GBK 字节，必须再加 `-Dstdout.encoding=UTF-8`（`java/run.sh` 已固定） | `logs/exp05/t1_env.log`、`encoding_probe.log` |
| JDBC 驱动 | `bash java/fetch_driver.sh` 从 Maven Central 下载到 `java/lib/`（不入库）并三方比对 SHA-1：MySQL Connector/J **8.4.0**（`b1bc0f47…`）、OceanBase Connector/J **2.4.19**（`ff471325…`）；两者都是 Type 4 纯 Java 驱动，经 ServiceLoader 自动注册，无需 `Class.forName`；8.4.0 中旧类 `com.mysql.jdbc.Driver` 仍在，加载时打印弃用警告 | `logs/exp05/fetch_driver.log`、`guide_example.log` |
| 驱动看到的身份 | Connector/J：`getDatabaseProductName/Version` = **MySQL 5.7.25**、`getUserName` = `root@172.17.0.1`（即 `SELECT USER()`，宿主经 Docker 网桥网关连入）、`@@character_set_results` = NULL；OB 驱动：**OceanBase 4.2.1.7**（但 major.minor 报 5.7）、`root@test`。两驱动的 `getDefaultTransactionIsolation()` 都返回 REPEATABLE_READ（硬编码），实际默认 READ_COMMITTED；`SHOW TENANT` 返回列 `Current_tenant_name` | `logs/exp05/run_*_20261117_*.log` [5.1] |
| 用户名 | 直连时只写 `root` 进入 **sys 租户**（空密码可连上，`SHOW TENANT` = sys）；带 test 密码 → 1045 | 同上 [5.1] |
| 错误码与 SQLState | OB 的 1045 返回 SQLState **42000**（MySQL 为 28000），两驱动都映射为 `SQLSyntaxErrorException`；6235 → 25000、6002 → 40000；1205 / 1213 的 SQLState：Connector/J 改写为 40001，OB 驱动保留 HY000。OB 驱动把 3819 / 4012 / 1205 / 1213 包成 `SQLTransientConnectionException`、6235 包成 `SQLInvalidAuthorizationSpecException`；`setTransactionIsolation(READ_UNCOMMITTED)`：Connector/J → 服务端 1235/0A000，OB 驱动 → 本地 −1/42000；`executeQuery("SELEC 1")`：Connector/J 客户端拒绝（S1009/0），OB 驱动服务端 1064；`setQueryTimeout(1)`：Connector/J `MySQLTimeoutException`（SQLState null、ErrorCode 0），OB 驱动 `SQLTimeoutException` 70100/1317，都约 1.1 s 返回、连接可用 | `logs/exp05/driver_compare.md` §4 |
| 锁等待超时（补充 §12） | `ob_trx_lock_timeout` 对 **autocommit=0 的隐式事务**同样生效（2 s 设置 → 2.02 s 报 1205，事务 `IMPLICIT_ACTIVE` 存活）。§12 的"只对显式事务生效"应读作"只对事务中的语句生效，自动提交的单条语句不受约束" | 两份运行日志 [5.6] E16 |
| executeUpdate 返回值 | 两驱动默认 `useAffectedRows=false`（握手带 CLIENT_FOUND_ROWS），值不变的 UPDATE 返回**匹配行数**（10），obclient 显示 `Rows matched: 10 Changed: 0` | [5.3]、`logs/exp05/verify_after_run.log` |
| 提交与往返开销 | 自动提交逐条 INSERT 每行 12～15 ms；同一事务内每行约 1.35 ms（其中服务端约 0.2 ms，其余约 1.1 ms 为宿主 → Docker Desktop → 容器的往返）；客户端 `commit()` 9.6～42.9 ms，而审计中 COMMIT 的 elapsed 只有 0.27～2.8 ms（推断：提交应答在日志持久化后异步返回，不计入 elapsed）。`rewriteBatchedStatements=true` 把 1000 行改写成 1 条多值 INSERT（最长 50725 字节），约 40～65 ms；不改写时两驱动都逐条发送 | [5.5]、`driver_compare.md` §5 |
| 字符串转义 | 客户端预处理时 Connector/J 把 `'` 双写（`''`），OB 驱动用反斜杠（`\'`）；Connector/J 的 `ClientPreparedStatement.toString()` 显示未转义的值，不能当作实际发送文本；`useServerPrepStmts=true` 时审计 `query_sql` 为带 `?` 的语句、参数在 `PARAMS_VALUE` | [5.7] |
| RR 事务的建立时刻 | autocommit=0 下 RR 的第一条 SELECT 即在 `GV$OB_TRANSACTION_SCHEDULERS` 留下 `tx_id`、状态 `IDLE`（快照已固定）；RC 的纯读不留事务 | [5.8] |
| SQL 审计容量 | `GV$OB_SQL_AUDIT` 为内存环形队列（`ob_sql_audit_percentage = 3`），满后从最旧记录成批淘汰，本阶段观察到约 1.2 万条时发生淘汰；长语句（50 KB 的多值 INSERT）会加快淘汰。用审计计数做证据时应在操作后尽快查询，并核对最早记录的时间 | `logs/exp05/audit_retention.log` |

## 14 P6 追加的事实（2026-11-17，第 7 章物理设计）

| 项 | 结论 | 证据 |
|---|---|---|
| 表空间 | test、sys 租户 `CREATE TABLESPACE` → 1235；`ADD DATAFILE … FILE_BLOCK_SIZE`、openGauss 的 `RELATIVE LOCATION … MAXSIZE` → 1064；`CREATE/ALTER TABLE … TABLESPACE x` → 4354；`DROP TABLESPACE` 1235、`IF EXISTS` 1064；`DBA_OB_TABLESPACES` 不存在（1146）。内部表 `__all_tenant_tablespace`（sys 0 行）、`V$ENCRYPTED_TABLESPACES` 存在；三个租户 `tde_method = none`；`information_schema.FILES` 0 行。数据目录 `data_dir = /root/ob/store`、`datafile_size = 10G` | `logs/exp07/t1_tablespace_err.log`、`t1_tablespace_sys_err.log` |
| tablet / 日志流 | test 租户 LS 1（系统）、LS 1001（用户数据）；非分区表 1 个 tablet，每个分区 1 个，LOCAL 索引每分区 1 个，GLOBAL 索引 1 个（全局分区索引按自己的分区数）；索引 tablet_id 从 2^60 号段起，内部表名 `__idx_<数据表ID>_<索引名>`；`DBA_OB_TABLE_LOCATIONS` 可把锁视图 TM 的 tablet_id 反查回表 + 分区；**离线 DDL 会换 tablet**（删 / 加主键后 200254 → 200298） | `logs/exp07/t4d_tablet_map.log`、`t3a_index_create.log` |
| 分区报错 | 主键 / 唯一键不含分区键 1503；`RANGE(date)`、`HASH(date)`、`LIST(char)` 1659；`RANGE(YEAR())` 用日期边界 1697；边界不递增 / 有 MAXVALUE 时 ADD 1493；越界插入 1526；DROP 不存在的分区 1507；REORGANIZE 4179；RENAME / EXCHANGE（含 WITHOUT VALIDATION）/ REMOVE PARTITIONING / REBUILD / ANALYZE PARTITION 1064 | `t2b_partition_err.log`、`t2e_partition_mgmt_err.log` |
| 分区行为 | 整数 HASH 分区 = 取模（分区号 = 值 mod 分区数，与 `o_custkey % 8` 计数逐个相同）；`KEY()` 不写列时按主键；CHAR 列可做 LIST COLUMNS；RANGE 分区键为 NULL 时落在**第一个**分区；`information_schema.TABLES.ENGINE` 显示 InnoDB、分区表 CREATE_OPTIONS 为 NULL；收集统计信息后 `PARTITIONS.TABLE_ROWS` 有值；`ALTER TABLE … PARTITION BY` 可把非分区表改为分区表、也可改分区方式（30 万行 9.1 s / 7.1 s，离线） | `t2c_range_year.log`、`t2d_hash_list.log`、`t2g_convert_partition.log`、`t4a_part_index.log` |
| 分区裁剪 | RANGE(YEAR(d))：`YEAR(d)=…` 与闭区间精确裁剪，**半开区间 `d < 'Y+1-01-01'` 多读下一个分区**；RANGE COLUMNS(d)：日期区间精确，`YEAR(d)=…` 不裁剪；字符串字面量与 DATE 列比较时过滤条件显示为 `cast(d, DATETIME)`，但不妨碍普通索引范围扫描 | `t2h_pruning.log`、`t3d_func_index.log` ⑥ |
| 分区 DDL 并发 | DML 的 TM 锁（RX）挂在分区 tablet 上：同一分区有未提交事务时 `TRUNCATE PARTITION` 等待（5.2 s，提交后 0.16 s 完成）；TRUNCATE / DROP 其他分区、ADD PARTITION 不等（约 0.1 s）；等待中的 DDL 不在 GV$OB_LOCKS 中、也不阻塞写其他分区的 DML；有 GLOBAL 索引时 DROP PARTITION 0.1 s → 7.9 s，全局索引保持正确 | `logs/exp07/t2_lock_*.md`、`t4e_part_index_drop_err.log` |
| 统计信息 | MySQL 模式可用 `CALL DBMS_STATS.GATHER_TABLE_STATS('库','表')`（30 万行 1.0～1.8 s，`cascade => TRUE` 可带索引）与 `GATHER_INDEX_STATS`；视图 `DBA_TAB_STATISTICS`、`DBA_TAB_COL_STATISTICS`、`DBA_IND_STATISTICS`、`DBA_PART_INDEXES`、`DBA_IND_PARTITIONS`（`DBA_INDEXES` 不存在）；`SHOW INDEX` 的 Cardinality 始终 NULL；`_optimizer_gather_stats_on_load = ON` 但普通 INSERT … SELECT 后统计为空 | `t3a_index_create.log`、`t3d2_func_index_cost_err.log`、`t4a_part_index.log` |
| 计划缓存 | 按参数化文本共享计划（常量 → `?`，注释去掉），第一次执行的常量决定缓存的计划；`is_bind_sensitive = 0` 时不区分常量（同一语句 > 400000 沿用全表计划慢 100 多倍、> 10000 沿用索引计划慢 3～5 倍）；EXPLAIN 现场重新优化，不等于实际执行的计划。`ALTER SYSTEM FLUSH PLAN CACHE` 可在 test 租户执行（只清本租户）；`/*+ USE_PLAN_CACHE(NONE) */` 每次重新优化；`GV$OB_PLAN_CACHE_PLAN_EXPLAIN` 须在 WHERE 中直接给出 tenant_id / svr_ip / svr_port / plan_id（JOIN 查不到） | `t3g_plan_cache.log`、`t3h_plan_cache_explain.log` |
| 函数索引 | 支持（隐藏列 `SYS_NCxx$`，`SHOW INDEX` 的 Expression 列）；强制使用时 `YEAR(d)=2019` 计数 2.10 ms vs 全表 25.84 ms，但代价估计 114 ms（全表 12 ms），**15% 选择度时不被自动选用**；生成列 + 普通索引会被选用，但 OB 不把 `YEAR(d)` 自动匹配到生成列；删除虚拟列 15.6 s（离线）。部分索引 `CREATE INDEX … WHERE` → 1064 | `t3d_func_index.log`、`t3d2_func_index_cost_err.log`、`timing_summary.md` T734 |
| 索引 DDL | 30 万行建单列 / 多列 / 唯一 / 函数索引 1.8～3.9 s；分区表 LOCAL 索引（7 分区）5～6.5 s、GLOBAL 2.6～2.8 s；RENAME INDEX 0.14 s；删索引 0.4～0.7 s；`DROP INDEX x;` 1064、删不存在的索引 1091；分区表默认 LOCAL；不含分区键的 UNIQUE 须 GLOBAL（LOCAL / 不写 1503）；全局分区索引的分区键须为索引列；`DROP / ADD PRIMARY KEY` 3.5 s / 6.6 s（离线），有重复值时 ADD 报 1062 | `t3*_*.log`、`t4*_*.log` |
| 数据事实（新） | **`orders.o_comment` 全表只有 1 个取值 `furiously special f`**（300000 行，原始 txt 亦然），与 p_name / p_type / l_shipinstruct / s_address 同属单值列；`(o_custkey, o_orderdate)` 有 992 组重复，`(o_custkey, o_orderdate, o_clerk)` 唯一 | `logs/exp07/a12_o_comment_awk.log`、`t3c_unique_err.log` |
| harness 1.2 | `scripts/txn_harness.py` 新增 `--scenarios <模块>`、`--chapter <expNN>`（默认 `txn_scenarios` / `exp09`，第 9 章不受影响）；s3 会话的人工复现窗口名改为"窗口4"（第 9 章场景未用 s3） | `scripts/txn_harness.py`、`scripts/exp07_scenarios.py` |

## 15 P7 追加的事实（2026-11-17，第 8 章查询优化）

| 项 | 结论 | 证据 |
|---|---|---|
| **金表统计信息** | **自 P7（16:48:54～16:48:59）起 8 张金表有统计信息**（`CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936','<表>')`，默认参数，lineitem 3.17 s）；num_rows 与真实行数一致，`stale_stats = NO`；**第 3、4、7 章的计划是在无统计信息时取得的**。收集不改数据与结构（之后 check_gold PASS）。保留，不删除 | `logs/exp08/t0_stats_before.log`、`t0_gather_gold_stats.log`、`t0_check_gold_after_stats.log` |
| 自动收集 | test 租户维护窗口 MONDAY～FRIDAY_WINDOW 每天 22:00（4 h）、SATURDAY / SUNDAY_WINDOW 06:00（20 h），作业 `DBMS_STATS.GATHER_DATABASE_STATS_JOB_PROC`；历史见 `DBA_OB_TASK_OPT_STAT_GATHER_HISTORY` / `DBA_OB_TABLE_OPT_STAT_GATHER_HISTORY`。P7 结束时（18:00）当晚的任务尚未运行 | `t0_stats_before.log`、`t9_cleanup_check.log` |
| 统计信息的内容 | NDV 为近似值（l_tax 8 / 真 9，l_discount 10 / 11，l_orderkey 306814 / 300000）；`SIZE AUTO` 是否建直方图取决于列的谓词使用记录（`oceanbase.__all_column_usage`），同样的收集在金表 `nation.n_nationkey` 上建了 FREQUENCY 直方图、在副本上没有 | `t0_gather_gold_stats.log`、`t21b_fk_cardinality.log` |
| 估行规律 | 主键 / 索引列的范围估行来自存储层，与统计信息无关；无统计信息时非索引列范围约 10%、等值约 1%；函数条件用默认选择率（`YEAR()=…` 估 1%，`YEAR() AND MONTH()` 估 8 行 / 30 万）；**字符串字面量与 DATE 列比较**时条件被包上 `cast(…, DATETIME)`，列统计失效（2019-03 估 71276 / 真实 3824），写 `DATE '…'` 后估 3867；直方图 + 独立性假设可使连接估行偏差 25 倍（219 vs 5496） | `t0_stats_compare.log`、`t233g_func_extra_err.log`、`t21b_fk_cardinality.log` |
| EXPLAIN | `BASIC / 默认 / EXTENDED / EXTENDED_NOADDR / OUTLINE / PARTITIONS / FORMAT=JSON` 均可用；EXTENDED 含 `Used Hint`、`Outline Data`、`Optimization Info`（`stats version`、`physical_range_rows`、`index_back_rows` 等）；列名是 `EST.TIME(us)`（指导书写 COST）；JSON 用 `obclient -N -s -r` 可原样保存 | `t21_plan_reading.log`、`sql/exp08/t21_save_json.sh` |
| Hint | 识别并生效：`FULL`、`INDEX`、`INDEX_SS`、`USE_NL`、`USE_HASH`、`LEADING`、`USE_CONCAT`、`NO_EXPAND`、`NO_MERGE(@"SEL$n")`、`USE_HASH_AGGREGATION`、`NO_USE_HASH_AGGREGATION`、子查询内的 `NO_MERGE / MATERIALIZE / INLINE / NO_UNNEST`；**`NO_MERGE(视图别名)` 不识别**；`Used Hint` 段只列顶层且被采用的 Hint（子查询内的 Hint 看计划与 Outline） | `t22_view_with.log`、`t231_prefix.log`、`t232_join_index.log`、`t235*.log`、`t236_groupby_index.log`、`t234_nested_join.log` |
| obclient `-c` | 本环境 obclient（10.4.18-MariaDB）经管道输入时，带不带 `-c` 都把语句内的 `/* */` 与 `/*+ */` 原样发给服务端（审计 query_sql 相同、命中同一缓存计划）；`--help` 标称默认 skip-comments，无 my.cnf | `t231b_hint_c.log`、`t231b_hint_c.noc.log`、`t231b_obclient_comments.log` |
| 优化器改写（实测） | 视图合并 `MERGE`；公共子查询物化（WITH 引用两次、**手写两遍的派生表也会**）；不相关 IN / EXISTS → `UNNEST` + `SEMI_TO_INNER`；常量列上的 DISTINCT → `LIMIT 1`（`REPLACE_CONST`）；主键列 DISTINCT → `SIMPLIFY_DISTINCT`（无主键的副本不消除）；按完整外键连接的冗余表 → `ELIMINATE_JOIN`（lineitem→partsupp 两列外键可以，lineitem→part 无直接外键不行，`+0` 阻止）；每支都高选择度且有索引的 OR → 自动展开为 UNION ALL 的多次索引范围扫描 | `t22`、`t232b`、`t234`、`t235b`、`t236d`、`t238` 各日志 |
| 跳跃扫描 | 租户参数 `_optimizer_skip_scan_enabled = False`：只能用 `INDEX_SS` Hint 得到 `TABLE SKIP SCAN`（`prefix_columns_cnt`、`skip_scan_range`） | `t231_prefix.log`、`t9_cleanup_check.log` |
| 函数索引（补充 §14） | 多表达式函数索引 `((YEAR(d)), (MONTH(d)))` 可建（复用已有隐藏列 SYS_NC25$，新增 SYS_NC28$），但 `YEAR()=… AND MONTH()=…` 只把第一个表达式用作范围键，MONTH 成为回表后的过滤；需要回表时函数索引可能比全表扫描还慢（208.84 / 401.27 ms vs 166.37 ms） | `t233g_func_extra_err.log`、`timing_summary.md` T839 |
| 无主键表 | 120 万行 `DROP PRIMARY KEY` 21.5 s（离线 DDL）；堆表按 `__pk_increment` 组织，优化器不再知道它按 orderkey 有序，lineitem ⋈ orders 从 MERGE JOIN 变成 HASH JOIN（0.31 s → 1.91 s） | `t0_copies.log`、`t238_redundant_table.log`、T8381 |
| 计时环境 | 宿主空闲内存 0.45～1.74 GB 时，同一写法 5 次间可差 3～4 倍（T839）；一组跑 10 分钟以上时 `GV$OB_SQL_AUDIT` 会在组末尾查询前淘汰前几轮记录（T8362，只剩 2/5）；工具单条命令 600 s 上限，长组需后台运行 | `logs/exp08/timing_summary.md`、`logs/exp08/timing/*.superseded.*` |
| 计时工具 | `sql/exp08/timing/`（复制自 exp07：组定义 `gen_timing.py`、运行 `run_timing.sh`——已有日志改名为 `*.superseded.log` 不覆盖、汇总 `parse_timing.py`——列出 plan_id / 命中缓存次数 / r1 结果，支持 "1 min x sec"） | `sql/exp08/timing/*` |

## 16 P8 追加的事实（2026-11-17，第 6 章物理文件与日志）

| 项 | 结论 | 证据 |
|---|---|---|
| 时间 | 容器 `date`、所有日志时间戳、`ls -l` 都是 **UTC**；会话 `time_zone = +08:00`、`@@system_time_zone = +00:00`；审计 `USEC_TO_TIME(request_time)` 按会话时区显示 | `logs/exp06/t0_state.log`、`t4b_audit.log` |
| 系统日志文件 | `/root/ob/log`：observer / rootservice / election / **trace**.log + 三个 `.wf`；256 MB 轮转，历史文件后缀 **17 位 `yyyyMMddHHmmssSSS`**；WDIAG 下 observer.log 约 11 MB/min（约 23 分钟轮转一次）；`enable_syslog_wf = False` 时 `.wf` 不轮转，只在 `.log` 轮转时写一行横幅；trace.log 只记录开了追踪（SHOW TRACE）的语句的 span（JSON），平时几乎不增长 | `logs/exp06/sh_t1_log_dir.log`、`sh_t5_grep.log` |
| syslog 回收名额 | **`max_syslog_file_count = 4` 是各类日志共用的历史文件名额**：rootservice.log 11:38 UTC 轮转后，observer 历史文件 4 → 3、总数仍为 4；最大占用 ≈ (4 + 4 个当前文件) × 256 MB ≈ 2 GB（实测 du 1.4～1.6 G） | `sh_t1_log_dir.log` ④⑤ |
| 日志级别 | 7 级 ERROR > WARN > INFO > EDIAG > WDIAG > TRACE > DEBUG，默认 **WDIAG**；`ALTER SYSTEM SET syslog_level` 立即生效但紧随其后的 SHOW PARAMETERS 仍显示旧值；`sql.*:debug` 实际只多出 **TRACE** 级行（发行版无 DEBUG 输出），系统级约 2700 行/秒、10 秒多写约 20 MB；会话级 `@@ob_log_level`（DEFAULT 后为 `disabled`）、语句级 `/*+ log_level('…') */` 可用，语句级在 Hint 被解析（`init_stmt_hint`）后才生效 | `t3a_*.log`、`t3b_session_stmt_level.log`、`sh_t3a_*.log`、`sh_t3b_grep.log` |
| trace_id 与强制打印 | trace_id 形如 `YB427F000001-<16 位十六进制>-0-0`（`B42` = 端口 2882、`7F000001` = 127.0.0.1）；`SELECT LAST_TRACE_ID()` 返回**上一条**语句的 trace_id；`[TRACE]` 模块的 `[slow query]`（> `trace_log_slow_query_watermark` 1 s）/ `[err query]` / `[packet retry query]` 不受 syslog_level 限制；`ob_enable_show_trace` 只有会话级（GLOBAL 报 1238） | `t3b_session_stmt_level.log`、`sh_t4t5_trace_labels.log`、`sh_t5_grep.log`、`t0_state_test.log` |
| 审计可见范围 | 业务租户的 `GV$OB_SQL_AUDIT` 按 **effective_tenant_id** 过滤：除本租户用户 SQL 外，还含大量 `tenant_id = 1`、`is_inner_sql = 1` 的系统代执行内部 SQL（test 中 17580 行 vs 用户 SQL 86 行），用户 SQL 很快被成批淘汰；sys 租户看全部租户 | `t4d_audit_visibility.log`、`t5_slow_sql_err.log` |
| clog 布局 | `store/clog/tenant_<租户>/<日志流>/log/<块号>` + `meta/0`，块号连续、不复用；每块 67108864 字节，可写日志 **67104768**（4 KiB 块头），`LSN / 67104768` = 块号；整个日志盘预分配：log_pool 41 + 各日志流 log 51 + meta 4 = **96 × 64 MiB = 6 GiB = `log_disk_size`**，clog `du` 恒为 6.1 G；`sstable/block_file` 10 GiB | `sh_t6a_clog_dir.log`、`t6a_log_disk_params_sys.log` |
| 日志盘用量与水位 | `GV$OB_UNITS.log_disk_in_use` **按字节**随 LSN 增长 ≈ Σ(end_lsn − begin_lsn + 每块 4 KiB) + meta；`log_disk_utilization_threshold = 80`、`log_disk_utilization_limit_threshold = 95`、`log_disk_throttling_percentage = 60` 均为**租户级、可动态修改**，相对本租户日志盘；限流按"不可回收量"判断（test 约 177 MB，未限流）；`GV$OB_LOG_STAT.BASE_LSN` = 最大可回收位点 | `t6a_log_disk_params_sys.log`、`sh_t6a_clog_dir.log` |
| 日志回收 | 跨过 80% 时 PALF GC **只复用最老的块、够用即停**（本次 1 块：begin_lsn 0 → 67104768，78.39%），块文件改名回 log_pool；正常运行时占用会停在 80% 附近 | `t6e_recycle.log`、`sh_t6e_clog_files.log` |
| redo 与提交 | 1 万行 × 约 111 B 的行产生约 **195 B/行** redo；**COMMIT 前已持久化 99% 以上**；每次提交多写约 **306 B**；PALF 慢写 WDIAG 的打印阈值是 **10 ms**（空闲时 test LS 1001 约 6.6 条/秒，p50 约 14 ms，最大约 4 s）；容器内逐条自动提交每行 27.28 ms，同一批语句放在一个事务里 1.53 ms/行 → **每次提交约 25.8 ms** | `t6b_redo_single_txn.log`、`t6c_row_inserts_*.log`、`sh_t6_palf_*.log` |
| 转储与合并 | test 租户可直接 `ALTER SYSTEM MINOR FREEZE`：约 10 s 内 MEMTABLE → MINI SSTable（3 万行 559914 B）；`minor_compact_trigger = 2`；首次全量合并（sys `MAJOR FREEZE TENANT = test`）约 4 分钟、599 个 tablet；此前 `frozen_scn = 1`（自部署从未合并，原因未查明），离线 DDL 生成的基线即为金表的 MAJOR | `t6d_minor_freeze.log`、`t6f_major_*.log` |
| P8 后的环境状态 | `syslog_level = WDIAG`、三租户 NOARCHIVELOG（均未变）；test LS 1001 `begin_lsn = 67104768`（回收了 1 块）、`base_lsn` 在第 41 块；test `frozen_scn = 1794915706762461646`（已做过一次全量合并）；日志盘 78.45% | `t7_final_state_sys.log` |
