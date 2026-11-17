# 第6章 数据库物理文件与日志（对应指导书 06-1《OceanBase 数据库物理文件》v1.0）

> 素材来源：`sql/exp06/*.sql` → `logs/exp06/*.log`（同名）；容器内 shell 命令一律经 `sql/exp06/sh_run.sh` 执行，命令原文与输出写在 `logs/exp06/sh_*.log`（每段头部记录宿主北京时间与容器 UTC 时间）。`*_err.sql` 含预期报错，用 `run_sql.sh -f` 运行。
> 编排脚本：`t3a_run.sh`（系统级日志级别的开 / 测 / 恢复）、`t3_grep.sh`、`t5_grep.sh`（按 trace_id 统计）、`t6_palf_stats.sh`（PALF 慢写分窗口统计）、`t6c_row_inserts.sh`（1 万条单行 INSERT）、`t6e_recycle.sh`（受控写入观察日志回收）、`t6f_major_run.sh`（全量合并）。
> 执行时间：2026-11-17 18:45～19:49（北京时间）。本章是最后一个实验阶段（P8），放最后是因为要临时改全局日志级别。

## 1 实验目的
1. 了解 OceanBase 的两类"日志"——系统日志（syslog，observer / rootservice / election / trace）与事务日志（clog，WAL）——各自的作用、位置、格式与回收机制。
2. 掌握系统日志的级别体系与三层设置方法（系统级 / 会话级 / 语句级），会按 trace_id 在 SQL 审计与日志文件之间来回定位一条 SQL。
3. 能用 OBServer 侧的手段（GV$OB_SQL_AUDIT、`[slow query]` 强制打印、SHOW TRACE）完成慢 SQL 发现，理解它们与 ODP 日志的对应关系。
4. 用数据验证 WAL："提交前先写日志"、"提交要等日志落盘"、"memtable 转储为 sstable"、"日志在数据持久化之后才能回收"。

## 2 实验环境
OceanBase CE 4.2.1.7（Docker 单机 mini 模式，容器 `oblab`），租户 sys（1）/ META$1002（1001）/ test（1002），库 `tpch_2024212936`，客户端 obclient（`run_sql.sh`：`-c -vvv -t --unbuffered --default-character-set=utf8mb4`）。详见 `ENV.md` §1～§4、§12、§13、§15、§16。
- 容器内 `date` 与日志时间戳都是 **UTC**；会话 `time_zone = +08:00`，`NOW()` 是北京时间；`ls -l` 的时间也是 UTC。本章所有"UTC"字样的时间 = 北京时间 − 8 h。
- 日志目录 `/root/ob/log`；数据目录 `/root/ob/store`（`clog/`、`sstable/`、`slog/`）；无 obproxy（ENV.md U12）。
- 宿主空闲内存：开工 0.87 GB（18:43）、全量合并前 1.07 GB（19:40）、收尾 0.70 GB（19:48）。
- 改动只落在 `e06_` 副本（`e06_redo_test`、`e06_fill`）上，阶段末全部删除；金表只读（全量合并重写了金表的基线 SSTable，数据不变，check_gold PASS）。

## 3 实验内容与要求

| 指导书 | 内容 | 本章做法 | 文件 |
|---|---|---|---|
| §1.1～1.2 | 实验目的；系统日志与事务日志的区别 | 4.13 汇总成对照表 | — |
| §1.3～1.4 | 日志模块、日志文件、轮转、回收、最大占用公式 | 目录清单、轮转时间线、参数；**实测回收名额是各类日志共用的** | T1：`sh_t1_log_dir`、`t1_log_params` |
| §1.5 | 日志格式拆解 | 取 PALF 慢写 WDIAG、INFO、`[slow query]` TRACE 各一条逐字段拆 | T2：`sh_t2_log_format` |
| §1.6 | 日志级别、三层设置、kill -41/-42、-c | 系统级（DEBUG 只开 9.8 s）、会话级、语句级 + 优先级对照；kill 只讲原理 | T3：`t3a_*`、`t3b_*` |
| §2.4（编号如此） | 按 trace_id 查找 SQL 的日志 | 指导书的错误 SQL → 审计 → grep；时间换算；可见范围；SHOW TRACE（加做） | T4：`t4a`～`t4e` |
| §2.5、§1.6.2、§1.6.3、§1.7、§1.7.1、§1.7.2 | ODP 审计 / 统计 / 慢 / 错误 / 限流日志、Prometheus | 本环境无 ODP：说明 + 用审计拼出 digest / stat / error 三种视图；慢 SQL 用 `[slow query]` | T5：`t5_slow_sql_err`、`t5_grep.sh` |
| §1.8 | Redo（clog）：文件、产生、回放、容灾、控制与回收 | 目录与硬数字核对；LSN 增量；提交等 clog；MINOR FREEZE；**受控写入跨过 80% 观察回收**；全量合并（可选，已做） | T6：`t6a`～`t6f` |

- **选做取舍**：全量合并（任务卡 T6-⑥ 可选）做了——宿主空闲内存 1.07 GB > 1 GB，且 test 租户自部署以来从未做过全量合并（`frozen_scn = 1`），能补齐 LSM 的最后一步。
- **加做**：syslog 回收名额的验证（4.2）、审计可见范围（4.5）、ODP 三类日志的审计等价查询（4.6）、单行 INSERT 在一个事务内 / 逐条提交的对照（4.8～4.9 的 B 组）、日志盘预分配的总量核对（4.7）。

## 4 实验步骤与结果

### 4.0 公共说明
- **按 trace_id 定位**：`SELECT LAST_TRACE_ID()` 返回**上一条**语句的 trace_id（开工前用审计交叉核对过；t3b 末尾的审计查询再次逐条核对一致）。grep 一律对 `observer.log*`（含已轮转文件），并尽快执行——observer.log 约 15～23 分钟轮转一次。
- **审计时间与日志时间**：审计 `REQUEST_TIME` 是微秒时间戳，`USEC_TO_TIME()` 按会话时区（+08:00）显示；日志里是 UTC。
- **实验窗口**：T6 的快照都在**同一会话**里读 `GV$OB_LOG_STAT`（test 租户只看本租户的两个日志流 LS 1、LS 1001）、`GV$OB_UNITS`、`GV$OB_MEMSTORE`（test 租户可读本租户的行），NOW(6) 精确到微秒；PALF 慢写统计按这些时刻 − 8 h 取 UTC 窗口。

### 4.1 T0 开工检查
- 需求理解：动手前记录本章要改或要引用的参数原值、日志盘占用与 LSN、三租户归档模式、GLOBAL 变量，并确认今晚 22:00 的自动统计信息任务有没有动过金表。
- SQL：`sql/exp06/t0_state.sql`（sys）、`sql/exp06/t0_state_test.sql`（test）。
- 结果（`logs/exp06/t0_state.log`、`t0_state_test.log`，18:46）：
  - 三个租户 `log_mode = NOARCHIVELOG`；test 的归档轮次 1 为 STOP（P4 T13 留下的）。
  - 参数原值：`syslog_level = WDIAG`、`enable_syslog_wf = False`、`enable_syslog_recycle = True`、`max_syslog_file_count = 4`、`syslog_io_bandwidth_limit = 30MB`、`enable_async_syslog = True`、`trace_log_slow_query_watermark = 1s`、`enable_sql_audit / enable_record_trace_log = True`；test 租户级 `log_disk_utilization_threshold = 80`、`log_disk_utilization_limit_threshold = 95`、`freeze_trigger_percentage = 20`、`minor_compact_trigger = 2`、`major_freeze_duty_time = 02:00`。
  - 日志盘：test **3584 MB 已用 2797 MB（78.05%）**；sys 2048 / 211 MB，META 512 / 327 MB；节点 6144 MB 全部分配。
  - `GV$OB_LOG_STAT`：test LS 1001 `begin_lsn = 0`、`base_lsn = 2684190720`、`end_lsn = 2714611405`；全量合并状态三租户 `frozen_scn = 1`（从未做过全量合并）。
  - test GLOBAL：`READ-COMMITTED`、autocommit 1、`ob_query_timeout = 10000000`、`ob_trx_lock_timeout = -1`、`ob_log_level = disabled`、`ob_sql_audit_percentage = 3`、`time_zone = +08:00`；`@@system_time_zone = +00:00`。
  - 统计信息：8 张金表 `last_analyzed` 仍为 P7 的 16:48:54～16:48:59、`stale_stats = NO`；`TUESDAY_WINDOW` 下次 2026-11-17 22:00、`last_start_date = NULL`——**本阶段（18:45～19:49）内自动收集任务尚未运行**，未动金表（收尾时 `t7_final_state_test.log` 再确认一次）。
  - 库内只有 8 张金表；eNN_ 副本 / 触发器 / 视图均为 0。
- 分析：两个数字决定了本章的做法——`base_lsn` 恰是 40 × 67104768，说明第 0～39 个日志块已经"可回收"，只是占用还没到 80% 所以没回收（4.11）；78% 离 80% 只差几十 MB，写入实验要全程记录占用（安全约束 3）。
- 与指导书差异：无（指导书无此步骤）。小插曲：首跑把 `@@GLOBAL.ob_enable_show_trace` 写进查询，报 `1238 Variable 'ob_enable_show_trace' is a SESSION variable`——它只有会话级，改为只查会话值后重跑（SQL 文件注释中有记录）。

### 4.2 T1 日志文件、轮转与回收（指导书 §1.3～1.4）
- 需求理解：列出各类日志文件与轮转后的文件名、`.wf` 文件；查日志参数；按实测参数估算日志最大占用并与 `du`、指导书公式对照；说明各类日志的作用。
- SQL：`sql/exp06/t1_log_params.sql`（sys）；容器命令见 `logs/exp06/sh_t1_log_dir.log` ①～⑤。
- 结果：
  - 目录（10:47 UTC，`du` 1.6 G）：`observer.log`（当前）+ 4 个 `observer.log.<时间戳>`（各约 256 MB）、`rootservice.log`（225 MB）、`election.log`（96 MB）、`trace.log`（249 MB）、三个 `.wf`（0 / 8294 / 594 字节）、P1 导入留下的 `obloaddata.log.o8Qm31`（424 字节）。
  - **轮转**：observer.log 的历史文件后缀为 **17 位** `yyyyMMddHHmmssSSS`（含毫秒），等于该文件最后一行日志的时间（如 `observer.log.20261117093414197` 最后一行 `09:34:14.197159`）；相邻轮转间隔 23.1 / 23.5 / 23.3 / 22.2 / 22.6 / 14.3 分钟（最后一段是 T6 写入期间日志量大），即平时约 11 MB/min。
  - **`.wf` 不再一一对应**：`enable_syslog_wf = False` 时 `.wf` 从不轮转（没有任何 `.wf.<时间戳>` 文件），只在对应 `.log` 每次轮转后写入一行 `INFO New syslog file info` 横幅；observer.log.wf 的 28 行里 27 行是横幅，1 行是启动时读配置前打印的 WARN。
  - rootservice.log.wf 的横幅显示 rootservice.log 在 02:56、07:08（UTC）轮转过，但目录里**没有**它的历史文件；11:38:13 它再次轮转后，历史文件变成 `observer.log.×3 + rootservice.log.20261117113813115`，**总数仍为 4**，被删掉的是当时最老的 observer 历史文件（⑤，19:46）。
  - 参数（`t1_log_params.log`）：见 4.1；`syslog_level` 的内置说明是 "There are DEBUG, TRACE, WDIAG, EDIAG, INFO, WARN, ERROR, seven different log levels"，`source = DEFAULT`。
  - 最大占用估算（同一日志中由参数算出）：指导书公式 `4 × 256 × 3 × 1 = 3072 MB`；若每类各 4 个历史文件（含 trace.log 共 4 类）`(4 + 1) × 256 × 4 = 5120 MB`；若 4 个名额共用 `(4 + 4 个当前文件) × 256 = 2048 MB`。实测 `du` 1.4～1.6 G，与"共用"一致。
- 分析：
  - 各类日志作用：**observer.log** 是 observer 进程的运行日志（SQL、存储、事务、PALF…几乎所有模块）；**rootservice.log** 是总控服务（RS，集群元数据、租户/资源管理、合并调度）的日志，只在担任 RS 的节点有内容；**election.log** 是日志流选主（leader 租约、心跳）的日志；**trace.log** 存全链路追踪的 span（JSON，见 4.5、4.6），只在 SHOW TRACE 等开启追踪时写入，平时几乎不增长（12 分钟增长 10 KB）。
  - **回收名额是共用的**：按"每类各保留 4 个"推演，11:38 之后应有 4 个 observer + 1 个 rootservice 历史文件；实际只剩 3 + 1，且被删的是最老的 observer 文件，02:56 与 07:08 的两个 rootservice 历史文件也早已被后来的 observer 轮转挤掉。所以本版本中 `max_syslog_file_count` 是所有日志类型的历史文件**共用**的上限（至少 observer 与 rootservice 共用），最大占用 ≈ (N + 当前文件数) × 256 MB。这修正了预探结论 1 "每类只保留 4 个历史文件"。
  - 这也意味着按 trace_id 找日志的"有效期"很短：WDIAG 级别下 observer.log 约 11 MB/min，4 个名额只保留约 1.5 小时；rootservice.log 一轮转还会占掉 observer 的一个名额。
- 与指导书差异（附 A 第 1～6 条）：日志类型多了 trace.log；默认级别是 WDIAG 而非 INFO；后缀 17 位含毫秒；`.wf` 在关闭时不轮转；回收名额共用，公式 `×3` 的前提不成立；"原生支持日志归档"实为按文件数**删除**最老文件（recycle），与 clog 的归档（ARCHIVELOG）不是一回事。

### 4.3 T2 日志格式（指导书 §1.5）
- 需求理解：取真实日志逐字段拆解，与指导书的格式说明、级别列表对照。
- SQL：无；`logs/exp06/sh_t2_log_format.log`。
- 结果：当前 observer.log（193383 行）中 INFO 117476、WDIAG 27119、TRACE 505 行，**没有 WARN / ERROR / EDIAG**（多出的行是多行日志的续行）。样本（预探结论 6 那类 PALF 慢写）：
  ```
  [2026-11-17 10:44:09.890859] WDIAG [PALF] inner_append_log (palf_handle_impl.cpp:2193) [422][T1_IOWorker][T1][Y0-0000000000000000-0-0] [lt=62][errcode=-4389] write log cost too much time(ret=-4389, this={palf_id:1, …}, lsn_array=[{lsn:154209633}], scn_array=[…], curr_size=536, accum_size=1850, time_cost=13919)
  ```

  | 字段 | 本例 | 含义 |
  |---|---|---|
  | 时间 | `[2026-11-17 10:44:09.890859]` | **UTC**，微秒；北京时间 18:44:09.890859 |
  | 级别 | `WDIAG` | Warning Diagnosis（预期内、可容错的错误诊断） |
  | 模块 | `[PALF]` | 父模块（Paxos-backed Append-only Log File system，即 clog 的日志服务）；有子模块时写成 `[SQL.RESV]` 这样 |
  | 函数 | `inner_append_log` | 打印日志的函数 |
  | 文件:行 | `(palf_handle_impl.cpp:2193)` | 源码位置 |
  | 线程号 / 线程名 | `[422][T1_IOWorker]` | 线程名以 `T<租户>_` 开头的是租户专属线程（这里是 sys 租户的日志 IO 线程） |
  | 租户 | `[T1]` | 租户 ID（T1002 = test，T1001 = META$1002，T0 = 无租户） |
  | trace_id | `[Y0-0000000000000000-0-0]` | 后台任务为全 0；SQL 请求形如 `YB427F000001-00066067EA5DF163-0-0`，首段 `B42` = 端口 2882、`7F000001` = 127.0.0.1（指导书例子 `YB4206019C9E` 末字节 0x9E = 158，与其 SVR_IP `xx.xx.xx.158` 吻合） |
  | lt | `[lt=62]` | 距本线程上一条日志的处理耗时（µs） |
  | errcode | `[errcode=-4389]` | WARN 及以下级别带错误码；-4389 是"耗时过长"类的诊断码，写入本身成功（T6 中同一码也出现在 `try_recycle_blocks cost too much time`） |
  | 正文 | `write log cost too much time(…)` | 描述 + `(k=v, …)` 参数列表，复杂对象以去掉键引号的类 JSON 显示 |

  INFO 样本：`[…] INFO  [SERVER] runTimerTask (ob_eliminate_task.cpp:171) [965][T1002_ReqMemEvi][T1002][Y0-…] [lt=154] Eliminate task evict sql audit(…queue_size=100000…)`——INFO 行没有 errcode。TRACE 行几乎都是 `[TRACE]` 模块的强制打印（`[dump tenant_info_loader]`、`[err query]`、`[slow query]`、`[packet retry query]`，`sh_t4t5_trace_labels.log`），不受 syslog_level 限制。
- 分析：4.x 的格式与指导书相比去掉了协程号 `[0]` 与丢弃计数 `[dc=0]`，增加了线程名与租户 ID——租户是 4.x 的一等公民，按 `[T1002]` 过滤就能只看业务租户。级别体系为 ERROR > WARN > INFO > EDIAG > WDIAG > TRACE > DEBUG；当前级别 WDIAG 意味着 ERROR～WDIAG 五级都打印，所以 INFO 是主体。
- 与指导书差异（附 A 第 7、8 条）：§1.5 说级别有 6 个（ERROR、USER_ERR、WARN、INFO、TRACE、DEBUG），§1.6 的表又列了 7 个（含 EDIAG / WDIAG），§1.6 的 SHOW PARAMETERS 样例写"six different log levels"——指导书自相矛盾；4.2.1.7 实际是 7 级、没有 USER_ERR。

### 4.4 T3 日志级别三层设置（指导书 §1.6）
- 需求理解：分别在系统级、会话级、语句级把 SQL 模块调到 debug，对同一条查询统计它的日志行数；验证优先级"语句 > 会话 > 系统"；系统级修改要记录原值、只开 1～2 分钟、立即恢复为 WDIAG 并查询确认。
- SQL：系统级 `sql/exp06/t3a_run.sh` = `t3a_syslog_debug_on_sys.sql` → `t3a_sys_level_query.sql` → `t3a_syslog_restore_sys.sql`；会话级 / 语句级 `t3b_session_stmt_level.sql`；统计 `sql/exp06/t3_grep.sh`。被测查询：`SELECT /*+ USE_PLAN_CACHE(NONE) */ n_regionkey, COUNT(*) AS <标记> FROM nation GROUP BY n_regionkey`（列别名区分各次；`USE_PLAN_CACHE(NONE)` 让每次都硬解析，条件可比）。
- 结果：
  - 系统级窗口：18:52:56 `ALTER SYSTEM SET syslog_level = 'sql.*:debug, common.*:error'` → 18:53:06 `ALTER SYSTEM SET syslog_level = 'WDIAG'`，`SHOW PARAMETERS` 与 `GV$OB_PARAMETERS` 均为 WDIAG（`t3a_syslog_restore_sys.log`）。日志里 SQL 模块 TRACE 行的首末时间是 **10:52:56.858 ～ 10:53:06.664 UTC（9.8 s）**，共 27065 行（约 2700 行/秒，其中 sys 15563、META 8115、test 3327 行——绝大多数是内部 SQL），observer.log 18 秒内增长 21.2 MB（平时同样时长约 3 MB）（`sh_t3a_sys_level.log`）。
  - 按 trace_id 统计（`sh_t3a_grep.log`、`sh_t3b_grep.log`）：

    | 标记 | 系统级 | 会话级 | 语句级 | 行数 | 级别分布 |
    |---|---|---|---|---|---|
    | t3b_ctrl（对照） | WDIAG | — | — | **3** | 2 INFO + 1 WDIAG |
    | t3a_sys | sql debug | — | — | **385** | 382 TRACE + 2 INFO + 1 WDIAG |
    | t3a_sess_err | sql debug | sql error | — | **1** | 1 TRACE |
    | t3a_stmt_err | sql debug | — | sql error | **11** | 11 TRACE |
    | t3b_sess | WDIAG | sql debug | — | **384** | 381 TRACE + 2 INFO + 1 WDIAG |
    | t3b_sess_stmt_err | WDIAG | sql debug | sql error | **10** | 10 TRACE |
    | t3b_stmt | WDIAG | — | sql debug | **374** | 371 TRACE + 2 INFO + 1 WDIAG |
    | t3b_after（紧随其后、无 Hint） | WDIAG | — | — | **3** | 同对照 |

  - 会话级设置后 `@@SESSION.ob_log_level = sql.*:debug`、`@@GLOBAL.ob_log_level = disabled`；`SET … = DEFAULT` 后会话值回到 `disabled`。
  - 语句级 error 下仍残留的 10 行全部在 Hint 被解析之前：`[SQL.PC] get_plan / get_plan_cache…`、`[SQL.RESV] find_column_in_single_table`、`init_stmt_hint`、`init_query_hint`、`[SQL] generate_stmt`（`sh_t3b_grep.log` 末段）。
- 分析：
  - **DEBUG 在发行版里打不出来**：整个窗口里 DEBUG 级别的行数为 0，`sql.*:debug` 放出来的都是 TRACE 级日志——发行版编译时去掉了 DEBUG 级的打印语句（推断，依据：窗口内 0 行 DEBUG、27065 行 TRACE）。
  - **作用范围**：系统级影响所有租户、所有会话（2700 行/秒，绝大多数是内部 SQL）；会话级只影响本会话（GLOBAL 值不变）；语句级只影响带 Hint 的那一条，下一条立即回到 3 行。
  - **优先级**："系统 debug + 会话 error" → 1 行、"会话 debug + 语句 error" → 10 行，即语句 > 会话 > 系统；但语句级要等解析器处理到 Hint（`init_stmt_hint`）才生效，此前的计划缓存查找、列解析仍按会话 / 系统级别打印。
  - **为什么必须马上恢复**：9.8 秒多写约 18 MB；按此速率 1 小时约 6.5 GB，而 4 个共用名额只够 1 GB 历史——更早的排障证据会在几分钟内被轮转删光，同时日志 IO 受 `syslog_io_bandwidth_limit = 30MB` 限制，超出部分直接丢弃。
  - **ALTER 生效与显示**：ALTER 后 0.05 s 内的 `SHOW PARAMETERS` 仍显示 WDIAG（`t3a_syslog_debug_on_sys.log`），但日志从 10:52:56.858 起已按 debug 打印——参数显示有延迟，判断是否生效要看日志本身。
  - **kill -41 / -42（只讲原理，未执行）**：向 observer 进程发信号 41 / 42 分别把全局级别降一级 / 升一级（更详细 / 更简略），不经过 SQL；observer 刷新配置时会用配置文件里的 `syslog_level` 覆盖它，所以只建议在 SQL 连不上时应急使用。
- 与指导书差异（附 A 第 9～11 条）：DEBUG 级别在发行版无输出；语句级 Hint 不覆盖解析前的阶段；`-c` 的说明针对 MySQL C 客户端，本环境 obclient 经管道输入时不带 `-c` 也保留 Hint（P7 E25⑪；`run_sql.sh` 仍带 `-c`，无害），故不再做"不带 -c"对照。

### 4.5 T4 按 trace_id 追踪 SQL（指导书 §2.4 操作日志）+ SHOW TRACE
- 需求理解：执行指导书的错误 SQL，在 GV$OB_SQL_AUDIT 中找到它（TRACE_ID、RET_CODE 等），用 trace_id 在 observer.log 中检索；说明审计的可见范围与淘汰；把审计时间（北京）与日志时间（UTC）并排；用 SHOW TRACE 展示正常查询与慢查询的阶段耗时树。
- SQL：`t4a_err_sql_err.sql`（`-f`）、`t4b_audit.sql`（test）、`t4b_audit_sys.sql`（sys）、`t4d_audit_visibility.sql`、`t4e_show_trace.sql`；grep 见 `sh_t4c_grep_trace.log`。
- 结果：
  - `select timestamp'0001-01-33';` → `ERROR 1525 (HY000): Incorrect DATETIME value: '0001-01-33'`，trace_id `YB427F000001-00066067EA5DF163-0-0`（`t4a_err_sql_err.log`）。
  - 审计（`t4b_audit.log`）：`SVR_IP 127.0.0.1:2882`、`REQUEST_ID 1034190`、`SID 3221522893`、`TENANT test`、`USER root`、`DB tpch_2024212936`、`RET_CODE -5241`、`PLAN_ID 0`、`IS_HIT_PLAN 0`、`ELAPSED_TIME 78189 µs`（QUEUE 219 µs）。sys 租户查到同一行（`t4b_audit_sys.log`）。
  - 时间换算：

    | 来源 | 时间 | 时区 |
    |---|---|---|
    | 审计 `REQUEST_TIME` | 1794913295300088 µs → `USEC_TO_TIME` 19:01:35.300088 | 会话 +08:00 |
    | 同一值 `CONVERT_TZ(…, '+00:00')` | 11:01:35.300088 | UTC |
    | observer.log 第一行（根因） | `[2026-11-17 11:01:35.323631] WDIAG [LIB.TIME] str_to_ob_time_with_date` | UTC |
    | observer.log 最后一行 | `[…11:01:35.383884] INFO [SERVER] send_error_packet(ob_error=-5241, client error=1525…)` | UTC |

  - grep 结果（`sh_t4c_grep_trace.log`）：observer.log 中共 **29 行**（28 WDIAG + 1 INFO），从 `[LIB.TIME]` 日期转换失败开始，依次经过 `[SQL.RESV]` 解析 → `[SQL] generate_stmt / generate_physical_plan / handle_text_query / stmt_query` → `[SERVER] after_func`（`[RETRY] … need_retry=false`）→ `do_process`（带完整会话信息）→ `send_error_packet`，把内部码 -5241 映射为客户端 1525。已轮转文件与 trace.log 中均为 0。该语句没有 `[err query]` 强制打印（同一时段其他报错语句有，触发条件未查明）。
  - **可见范围**（`t4d_audit_visibility.log`）：test 租户的 GV$OB_SQL_AUDIT 里除 86 行本租户用户 SQL 外，还有 **17580 行 `tenant_id = 1`（sys）、`effective_tenant_id = 1002`、`is_inner_sql = 1` 的内部 SQL**（查 `__all_sys_stat`、`__all_table`、调度作业等）；sys 租户则能看到所有租户（tenant 1：26450 行，1002：79 行）。
  - **淘汰**：19:02 时 test 用户 SQL 最早还到 18:51:59，19:05 重跑 t5 时最早只到 19:04:36——审计队列又成批淘汰了一次（`t5_slow_sql_err.log`）；`ob_sql_audit_percentage = 3`；队列容量见 INFO 日志 `queue_size=100000, evict_high_size_level=90000, evict_low_size_level=80000`（`sh_t2_log_format.log`）。
  - SHOW TRACE（`t4e_show_trace.log`，树形线条在 utf8mb4 下正常显示）：

    | 查询 | 总耗时 | sql_compile（hard_parse：parse / resolve / rewrite / optimize / code_generate） | sql_execute（response_result） |
    |---|---|---|---|
    | `orders` 主键范围 1～1000 计数（正常） | 381.292 ms | 285.021 ms（270.308：7.397 / 50.004 / 12.375 / **178.321** / 9.093） | 89.069 ms（81.652） |
    | `lineitem` 按 l_suppkey 分组取前 5（慢） | 2428.104 ms | 75.850 ms（72.487） | **2347.295 ms**（2337.855） |

- 分析：
  - 定位链：**审计**告诉你"哪台机器、哪个 trace_id、错误码、耗时"，**日志**告诉你"在哪个模块哪一行出的错"。本例根因一眼可见：`str_to_ob_time_with_date` 日期转换失败（33 日不合法），而不是 SQL 语法问题；内部码 -5241 与客户端码 1525 的映射在 `send_error_packet` 这一行。
  - 审计在业务租户里的过滤口径是 `effective_tenant_id`（"为谁执行"），而不是 `tenant_id`（"谁的会话执行"）：系统代 test 执行的内部 SQL 也算 test 的，且占了 test 审计队列的绝大部分，用户 SQL 很快被挤出——用审计取证必须"执行后立刻查"（E21⑦）。
  - SHOW TRACE 把一条 SQL 拆成编译与执行：小查询的耗时主要在硬解析（这次 optimize 178 ms，宿主内存紧时偏大），大查询主要在执行（数据扫描与聚合）。它的数据就是全链路追踪的 span，也会写进 trace.log（4.6）。
- 与指导书差异（附 A 第 12～14 条）：§2.4 的 grep 只查 `observer.log`，实际要查 `observer.log*` 且要尽快；"登录系统租户查审计"不是必须的，业务租户能查本租户（含系统代执行的内部 SQL）；指导书本节编号为 2.4、下一节为 2.5 而其前后是 1.6、1.6.1、1.6.2，编号混乱。

### 4.6 T5 ODP 日志与慢 SQL（指导书 §2.5、§1.6.2～1.7.2）
- 需求理解：本环境没有 ODP，obproxy_digest / stat / slow / error / limit 日志不可得，不部署 obproxy；按指导书说明各日志的用途与格式，并用 OBServer 侧等价手段完成"慢 SQL 发现"。
- SQL：`sql/exp06/t5_slow_sql_err.sql`（`-f`：含指导书的 `select obproxy_error from dual`）；grep `sql/exp06/t5_grep.sh` → `sh_t5_grep.log`；trace.log 写入时机见 `sh_t5_grep.log` 末段。
- 结果（`t5_slow_sql_err.log`，19:05）：
  - `SELECT SLEEP(3)`：elapsed 3000605 µs（execute 3000272）；真实慢查询（lineitem 全表按 l_suppkey 分组）1349536 µs；快查询 `COUNT(*) FROM nation` 8809 µs；`select obproxy_error from dual` → `ERROR 1054 (42S22): Unknown column 'obproxy_error' in 'field list'`，审计 ret_code -5217。
  - 审计按 `ELAPSED_TIME > 1 s` 找出 4 行（本次与首跑的 SLEEP 与分组查询各两次）。
  - observer.log：SLEEP 与慢查询**各恰好 1 行** `TRACE [TRACE] after_process (obmp_base.cpp:145) … [slow query](TRACE=begin_ts=… |[process_begin] … |[start_sql] … |[query_begin] …`；快查询 **0 行**；报错语句 46 行（40 WDIAG + 6 INFO）。trace.log 中这 4 条都是 **0 行**。
  - trace.log 只在 11:03:40～11:03:44 UTC 有写入，内容正是 t4e 中开了 `ob_enable_show_trace` 的那几条语句的 span（`obclient → com_query_process → mpquery_single_stmt → sql_compile → … → end_transaction`）。
  - 用审计拼出的 ODP 等价视图（同一日志 ③）：
    - digest 风格：`2026-11-17 19:05:16.254629,obcluster:test:tpch_2024212936,OB_MYSQL,COM_QUERY,success,,SELECT SLEEP(3) AS t5_sleep,3000605us,293us,3000272us,YB427F000001-00066067EA1E18D1-0-0,127.0.0.1:2882`
    - stat 风格（每分钟）：19:04 总 15、[30,100) ms 4、[100,500) ms 1、≥500 ms 2、失败 1；19:05 总 14、1、2、2、1。
    - error 风格：两行 ret_code -5217 的 `select obproxy_error from dual`。
- 分析：
  - ODP 各日志的用途（据指导书）：**digest**（审计，记录超过 `query_digest_time_threshold` 的请求与错误响应）、**stat**（每分钟按耗时分桶的请求统计）、**slow**（超过 `slow_query_time_threshold` 默认 500 ms 的请求；obproxy.log 里的 `Slow Query` 还拆出 ODP 各阶段耗时与 `server_trace_id`）、**error**（失败请求及错误详情）、**limit**（被限流的请求）、Prometheus（总请求数、耗时、连接数等指标）。
  - OBServer 侧的对应关系：

    | ODP | OBServer 侧等价 | 本实验证据 |
    |---|---|---|
    | obproxy_digest.log | GV$OB_SQL_AUDIT 一行（时间、租户:库、SQL、结果、错误码、总耗时 / 排队+取计划 / 执行、trace_id、节点） | ③-a |
    | obproxy_stat.log | 审计按分钟、按耗时分桶聚合 | ③-b |
    | obproxy_slow.log / obproxy.log `Slow Query` | observer.log 的 `[slow query]` 强制打印（阈值 `trace_log_slow_query_watermark = 1s`，带各阶段时间戳） | `sh_t5_grep.log` |
    | obproxy_error.log | 审计 `ret_code <> 0`；observer.log 按 trace_id 的 WDIAG 链 | ③-c、4.5 |
    | ODP 内部 trace_id / `server_trace_id` | 审计 TRACE_ID = 日志 trace_id | 4.5 |
    | obproxy_limit.log、Prometheus | 无直接等价（OBServer 有资源隔离与 GV$SYSSTAT 等，未展开） | — |

  - 慢查询的"日志"在 observer.log，不在 trace.log：trace.log 是全链路追踪（Full Link Trace）的落盘，只记录开了追踪（SHOW TRACE / 采样）的语句；`[slow query]` 是不受 syslog_level 影响的强制打印，所以 WDIAG 级别下也能按 trace_id 找到慢查询，而快查询一行都没有。
- 与指导书差异（附 A 第 15、16 条）：ODP 日志在本环境不可得（Docker 单机镜像未部署 obproxy，ENV.md U12）；OBServer 侧的慢查询阈值是 1 s（ODP 默认 500 ms）。

### 4.7 T6-① clog 目录、数据文件与硬数字（指导书 §1.8.2）
- 需求理解：核对"指导书说 vs 实际"：clog 位置、文件大小、编号、两个水位参数、单条 redo 上限、数据文件预分配。
- SQL：`sql/exp06/t6a_log_disk_params_sys.sql`（sys）；容器命令 `logs/exp06/sh_t6a_clog_dir.log`。
- 结果：

  | 项 | 指导书 | 实际（4.2.1.7） | 证据 |
  |---|---|---|---|
  | 位置 | `store/clog/tenant_xxxx` | `/root/ob/store/clog/tenant_<租户>/<日志流>/log/<块号>` + `…/meta/0`，另有共享的 `clog/log_pool/` | `sh_t6a_clog_dir.log` |
  | 文件大小 | 64 MB | 每块恰好 67108864 字节；可写日志 **67104768 字节**（4 KiB 块头）：`base_lsn` 总是它的整数倍，回收日志里 `logical_block_size_:67104768` | `t6a_log_disk_params_sys.log`、`sh_t6e_clog_files.log` |
  | 编号 | 从 0 开始连续递增，ID 不复用 | test LS 1001：0..40 共 41 块、连续；回收后变成 1..41（块 0 被删、新块编号 41，不复用） | `sh_t6a_clog_dir.log`、`sh_t6e_clog_files.log` |
  | 预分配 | —（未提） | 日志盘整块预分配：log_pool 41 块 + 4 个日志流的 log 51 块 + 4 个 meta 各 1 块 = **96 × 64 MiB = 6442450944 字节 = `log_disk_size 6G`**；clog `du` 始终 6.1 G | `sh_t6a_clog_dir.log` 末段 |
  | 复用下限 | `log_disk_utilization_threshold = 80`，"不可修改" | 80，**租户级**、`DYNAMIC_EFFECTIVE`（可改） | `t0_state.log`、`t6a_log_disk_params_sys.log` |
  | 硬上限 | `log_disk_utilization_limit_threshold = 95`，占"总磁盘空间"百分比 | 95，租户级，相对于**本租户 Unit 的日志盘**（test 3584 MB → 3404.8 MB） | 同上 |
  | 限流 | — | `log_disk_throttling_percentage = 60`，按"不可回收量"判断（test 内部 `cur_unrecyclable_log_disk_size(MB):177`，未限流） | `sh_t6a_clog_dir.log` |
  | 单条 redo ≤ 2 MB | 文档值 | 无法直接观察；PALF 日志里单次写入的 `curr_size` 最大见到 132590 字节 | `sh_t6e_clog_files.log` |
  | 数据文件 | — | `sstable/block_file` 10737418240 字节（`datafile_size = 10G` 预分配），所有租户的宏块都在这一个文件里；`slog` 17 M | `sh_t6a_clog_dir.log` |

  `log_disk_in_use` 的口径（`t6a_log_disk_params_sys.log`，19:15）：test 2937440569 B ≈ Σ(各日志流 `end_lsn − begin_lsn` + 每块 4 KiB 块头) + 2 个 meta × 64 MiB = 2937440813 B，误差 244 B（两次读视图之间的后台写入）。即**已用量按字节随 LSN 增长**，不是按 64 MiB 跳变。
- 分析：clog 是"一个租户的每个日志流一串定长块"；块从节点级的 log_pool 里领取、用完（回收）后还回去，所以 `du` 永远不变，看日志写了多少只能看 LSN。LSN 是日志流内的字节偏移，`LSN / 67104768` 就是块号。
- 与指导书差异（附 A 第 17～20 条）。

### 4.8 T6-② 用 LSN 增量证明"先写日志"（指导书 §1.8.1、§1.8.3）
- 需求理解：建 `e06_redo_test`，记录 LS 1001 的 `end_lsn` 与日志盘占用 → 一个事务插入 1 万行 → 再记录，算每行 redo 字节；再插 1 万行逐行自动提交，对比 LSN 增量与耗时；另加 B 组（同样 1 万条单行 INSERT 放在一个事务里）以分离"提交"的影响。
- SQL：A `sql/exp06/t6b_redo_single_txn.sql`；B / C `sql/exp06/t6c_row_inserts.sh txn 2000001` / `auto 3000001`（语句在宿主生成，经管道送入**容器内** obclient，往返不经过宿主 → Docker 转发）。表 `e06_redo_test(id INT PK, k INT, v VARCHAR(100), d DATE)`，每行 v 恰 100 字符，逻辑行宽约 111 字节。
- 结果（`t6b_redo_single_txn.log`、`t6c_row_inserts_txn.log`、`t6c_row_inserts_auto.log`；"净增量"扣除了各自 10 s 空闲对照测得的背景速率 1019 / 1187 / 1165 B/s）：

  | 组 | 做法 | 耗时 | LS 1001 `end_lsn` 增量 | COMMIT 前已写 | 净增量 / 行 | 每行耗时 |
  |---|---|---|---|---|---|---|
  | 空闲 | `SLEEP(10)` | 10.5 s | 10718 / 12294 / 12172 B | — | 约 1.0～1.2 KB/s | — |
  | A | 一条 `INSERT … SELECT` 1 万行，一个事务 | 1.153 s | 1951254 B | **1950057 B（99.9%）** | **195.0 B** | 0.12 ms |
  | B | 1 万条单行 INSERT，一个事务 | 15.292 s | 1990896 B | **1970051 B（99.0%）** | **197.3 B** | 1.53 ms |
  | C | 1 万条单行 INSERT，逐条自动提交 | 272.794 s | 5347379 B | （每条都提交） | **503.0 B** | **27.28 ms** |

  - 日志盘占用随之增长：A 前后 2938074194 → 2940027924（+1953730 B，78.18% → 78.23%），C 前后 78.29% → 78.44%。
  - C 期间 test 的系统日志流 LS 1 只增长 250585 B（≈ 918 B/s，低于它自己的空闲速率 1310 B/s）——单日志流事务只写 LS 1001。
- 分析：
  - **先写日志**：`end_lsn` 是"最大连续多数派位点"，即已经持久化的日志位置。A、B 在 **COMMIT 之前** `end_lsn` 就已增加了本事务日志的 99% 以上，COMMIT 只再写 1197 / 20845 B（提交记录与最后一段 redo）。也就是说数据还只在 memtable（内存）里、事务还没提交，redo 已经先落到 clog 了——这就是 WAL，也是指导书 §1.8.3 说的"即时写日志"（大事务不等提交就分段写 redo）。本例单个事务的日志只有约 1.95 MB，也在提交前写完了，触发分段写的具体条件没有查到（推断：事务的待写日志积累到一定量或语句结束时就提交给日志服务）。
  - **每行约 195 B redo**，比逻辑行宽 111 B 多约 84 B（主键、列号、行头、mutator 头等）；A 与 B 只差语句形态，每行 redo 几乎相同（195.0 vs 197.3 B）。
  - **每次提交多写约 306 B 日志**（503.0 − 197.3）：自动提交时每行都是一个独立事务，要写自己的提交记录（单日志流事务一阶段提交的 commit / clear 等）。
  - **单副本下的 Multi-Paxos**：`PAXOS_REPLICA_NUM = 1`，多数派 = 1，"同步到多数派"退化为本地持久化，但"提交前先把日志持久化"不变——COMMIT 的返回仍要等 `end_lsn` 越过提交记录。
- 与指导书差异（附 A 第 18 条）：指导书说"当事务内数据超过 2 MB 时生成 Redo 日志"，实测不到 2 MB 的事务在提交前也已把 redo 写完。

### 4.9 T6-③ 提交为什么慢：提交要等 clog（与第 5 章对照）
- 需求理解：统计实验前后 observer.log 中 `write log cost too much time` 的条数与 `time_cost` 分布，说明逐行提交时每次提交都要等一次 clog 写盘，与 P5 批处理 ① 对上。
- SQL：`sql/exp06/t6_palf_stats.sh` → `logs/exp06/sh_t6_palf_baseline.log`（实验前全量）、`sh_t6_palf_windows.log`（按实验窗口）。
- 结果：
  - **打印阈值是 10 ms**：四个日志流的 `time_cost` 最小值都是 10001 µs（基线 147307 行），即这些 WDIAG 只记录超过 10 ms 的 clog 写入，是慢写的"尾巴"而不是全部写入。基线（09:34～11:13 UTC）：p50 13.6～14.1 ms、p90 45～54 ms、最大 3.9～4.0 s；全部日志流合计每 10 分钟 1 万～1.9 万条。
  - test 的用户日志流 LS 1001（T1002 ls1001）按窗口：

    | 窗口（UTC） | 时长 | 慢写条数 | 速率 | p50 / p90（µs） |
    |---|---|---|---|---|
    | 空闲参照 11:14:00～11:18:33 | 273 s | 1806 | 6.6 /s | 15020 / 65081 |
    | A 11:19:41～11:19:43 | 2 s | 36 | — | 26544 / 33784 |
    | B 11:21:07～11:21:23 | 16 s | 180 | 11.3 /s | 18683 / 101315 |
    | **C 11:22:10～11:26:42** | **272 s** | **8673** | **31.9 /s** | 17454 / 42514 |

    同一 C 窗口里 test 的 LS 1 为 1693 条（空闲参照 1800），其他租户的日志流也只小幅变化——增量集中在 LS 1001。
  - 每次提交的代价：B 与 C 发出的语句完全相同，只差 9999 次提交 → (272.794 − 15.292) s / 9999 = **25.75 ms / 次**；C 窗口比背景多出约 8673 − 6.6 × 272 ≈ 6870 次超过 10 ms 的写，约占 1 万次提交的 69%。
- 分析：
  - 自动提交时每条 INSERT 都要等自己的提交日志持久化后才返回（WAL 的"提交 = 日志落盘"），所以每行耗时 ≈ 执行（约 1.5 ms）+ 一次 clog 写盘（约 25 ms）。clog 写盘本身在这台机器上就慢：数据卷在 WSL2 的虚拟磁盘上，空闲时也有约 6.6 次/秒超过 10 ms，p90 在 45～65 ms。
  - 与 **P5 批处理 ①** 对照：JDBC 自动提交逐条 15067 ms / 1000 行（≈ 15 ms/行）、一个事务内 1352 ms（≈ 1.35 ms/行），每次提交约 13.7 ms（E21③）。本章（容器内 obclient，去掉了宿主 → Docker 往返）每次提交 25.75 ms——同一个数量级（10 ms 级），差异来自写盘延迟随宿主负载波动（本章写入时宿主空闲内存 0.7～1.1 GB，PALF 慢写的 p50 比基线高）。P5 的推断"客户端 commit 9.6～42.9 ms 而审计里 COMMIT 只有 0.27～2.8 ms，提交应答在日志持久化后返回"在这里得到了直接的 clog 证据。
  - 结论与 P5 一致：写入要关自动提交、按批提交；批越大，摊到每行的"等日志"越少（A 组 1 万行只等一次，0.12 ms/行）。
- 与指导书差异：指导书没有这部分（本章扩展）。

### 4.10 T6-④ memtable → sstable：MINOR FREEZE
- 需求理解：`GV$OB_MEMSTORE` 看 test 租户 memstore → `ALTER SYSTEM MINOR FREEZE` → 再查；在转储历史中找到 `e06_redo_test` 的 mini 记录。
- SQL：`sql/exp06/t6d_minor_freeze.sql`（test 租户自己执行 `ALTER SYSTEM MINOR FREEZE`，成功，不需要退到 sys）。
- 结果（`t6d_minor_freeze.log`）：
  - `e06_redo_test` = tablet **200308**，LS 1001。冻结前该 tablet 有一个空的 MAJOR（size 0，建表时生成）和一个**活跃 MEMTABLE**（is_active YES，已分配 32 MiB）；test memstore 92.0 MB（冻结触发线 620.8 MB）。
  - 19:32:04.562 发出 MINOR FREEZE；19:32:09.747（+5 s）MEMTABLE 变为非活跃；19:32:14.871（+10 s）出现 **MINI SSTable 559914 B**，MEMTABLE 消失。
  - 转储历史：`MINI_MERGE`，19:32:09.739～19:32:10.071（0.33 s），1 个宏块、30000 行、压缩比 0.12（3 万行 × 100 字符 + 主键等 → 0.53 MiB）；同一时段全租户 18 次 MINI_MERGE、13 次 MINOR_MERGE（`minor_compact_trigger = 2`：mini 多了就合成 minor）。
  - 冻结后 memstore 86.0 MB；`base_lsn` 仍为 2684190720（第 40 块），数据行数 30000 不变。
- 分析：OB 的存储是 LSM：写入先进 memtable（内存，同时写 clog），冻结后转储成磁盘上的 mini SSTable，多个 mini 再合并成 minor，每天（或手动）全量合并成 major（4.12）。转储完成后，这部分数据就不再依赖 clog 恢复，检查点（checkpoint）可以前移——这是 clog 能被回收的前提（4.11）。本次检查点本来就在第 40 块内，所以 `base_lsn` 不变；`freeze_cnt` 也没有变化（13），推断它只统计因达到冻结阈值的自动冻结。
- 与指导书差异：指导书未涉及（本章扩展）。

### 4.11 T6-⑤ 日志回收（指导书 §1.8.6）
- 需求理解：观察 `begin_lsn` 与 `log_disk_in_use` 何时变化；若写入使占用跨过 80%，记录回收前后数据；讲清三层回收约束与"数据未持久化就回收日志会导致不可恢复"。
- 决策（偏离任务卡的说明）：任务卡写"若本章写入使占用跨过 80%"。A/B/C + 冻结后占用只有 78.46%，自然不会跨过。我选择**受控地补写**，让占用跨过 80% 来观察回收：预探已指出"离 80% 约 72 MB、这是本章最好的实验之一"，t6a 又证实占用按字节增长、只差约 58 MB；补写量把本章总写入控制在约 73 MB（仍属"几十 MB"），每批后快照，一过 80% 立即停写，85% 为硬停止线（任务卡红线 90%）。没有采用"临时调低 `log_disk_utilization_threshold`"的办法，以免再多改一个租户参数。
- SQL：`sql/exp06/t6e_recycle.sh`（新副本 `e06_fill(id, v VARCHAR(2000))`，每批一个事务 `INSERT … SELECT` 5000 行 × 2000 字符）→ `logs/exp06/t6e_recycle.log`；块文件 `sh_t6e_clog_files.log`。
- 结果：
  - 每批约 10.47 MB redo（≈ 2094 B/行）。占用：R0 78.47% → R1 78.75 → R2 79.03 → R3 79.34 → R4 79.62 → **R5 79.90%（3002539966 B）** → 第 6 批写入中越过 80%（3006477107 B）→ **R6 78.39%（2945915025 B），`begin_lsn` 0 → 67104768**，停写；之后 30 s 内又观察 3 次，保持 78.39%、`begin_lsn` 不再变化。
  - 块文件：回收前 `tenant_1002/1001/log` 41 块（0..40）、log_pool 41 块；回收后 41 块（**1..41**）、log_pool 41 块；clog `du` 6.1 G 不变。
  - PALF GC 线程的日志（11:34:49.87～49.92 UTC，`sh_t6e_clog_files.log`）：`reuse_block_at success(block_path="0.tmp")` → `[CLOG] fsync_after_rename_`（log_pool 元数据 `curr_total_size:6442450944`）→ `remove_block_at` → `delete_block success(block_id=0)`（`logical_block_size_:67104768`）→ **`recycle_blocks success(… min_block_id:0, min_using_block_id:40 …)`**。
  - 占用减少量核对：R5 + 第 6 批 10472196 B − 一个块（67104768 B 日志 + 4096 B 块头）= 2945903298 B，与 R6 实测 2945915025 B 只差 11.7 KB（LS 1 的后台写入）。
  - 快照峰值 79.90%；真实峰值不超过 R5 + 第 6 批 = 80.17%；全程远低于 90%，未执行应急 MINOR FREEZE。
- 分析：
  - **回收是"到水位就复用最老的块"，一次只回收够用的**：`base_lsn` 早已在第 40 块（第 0～39 块全部可回收），但跨过 80% 时只回收了 1 块（块 0），占用回到 78.39% 就停。之后每写满一块、占用再碰 80%，就再回收最老的一块——所以正常运行时 clog 占用会一直停在 80% 附近，这正是指导书 §1.8.6"在此水位开始复用最老的日志文件……正常运行的情况下 Clog 磁盘空间占用不会超过 80%"的实证。回收的块被改名回 log_pool 重新预分配，文件总数和 `du` 都不变。
  - **三层回收约束**：
    1. **clog 水位 + 检查点**：只有 `base_lsn`（最大可回收位点）之前的块能回收；`base_lsn` 由检查点决定——它之前的日志所对应的数据都已转储到 SSTable（4.10）。占用到 80% 才开始复用最老的块；若可回收的块不够、占用继续涨到 95%（`log_disk_utilization_limit_threshold`），这个租户就停止写日志，所有写事务失败（指导书："transaction needs rollback"）。此外 60% 起按"不可回收量"限流（`log_disk_throttling_percentage`）。
    2. **系统日志**：`enable_syslog_recycle + max_syslog_file_count`，按文件数删最老的历史文件（4.2，名额各类共用）；与 clog 无关。
    3. **归档位点**：开启归档（ARCHIVELOG）时，还没归档出去的 clog 也不能回收。P4 T13 开过归档：归档轮次 1 从 13:22:10 起 DOING，归档 piece 62.31 MB，13:26 关闭（STOP），恢复窗口 [13:25:06.836, 13:26:10.63]（`logs/exp09/t13*_*.log`）；本章按约束保持 NOARCHIVELOG，未开启。
  - **为什么"数据未持久化就回收日志会导致不可恢复"**：memtable 在内存里，宕机即丢；恢复时从最近的 SSTable（检查点）开始回放 clog 才能重建 memtable 里的修改。如果检查点之后的日志被回收了，宕机后这段修改既不在 SSTable 里、也无日志可回放——已提交的事务就丢了（违反 D）。所以回收的边界是 `base_lsn`（检查点），而不是"写满了就覆盖"。
- 与指导书差异（附 A 第 19～21 条）：两个阈值都是租户级、相对于本租户日志盘；80% 可修改；实测与"80% 开始复用最老文件"一致，且细化为"一次只复用够用的块"。

### 4.12 T6-⑥（可选）全量合并 MAJOR FREEZE
- 需求理解：`ALTER SYSTEM MAJOR FREEZE` + `DBA_OB_MAJOR_COMPACTION` 观察全量合并；先确认宿主空闲内存 > 1 GB，记录开始 / 结束时间与状态。
- SQL：`sql/exp06/t6f_major_run.sh` = `t6f_drop_fill.sql`（先删 60 MB 的 e06_fill）→ `t6f_major_freeze_sys.sql`（sys：`ALTER SYSTEM MAJOR FREEZE TENANT = test`）→ `t6f_major_poll_sys.sql`（每 10 s，追加到同名日志）→ `t6f_major_result.sql`（test）。
- 结果：
  - 发起前：宿主空闲 1072 MB（19:40:13）；test `frozen_scn = 1`、`last_finish_time = 1970-01-01`（部署以来从未全量合并）。
  - 19:41:46.831 发起 → 状态 COMPACTING，599 个 tablet（62.0 MB）；19:44:00 只剩 3 个未完成；**19:45:55.043 完成**（IDLE，`last_scn = frozen_scn = 1794915706762461646`），约 4 分 8 秒；599 个 tablet 的 MAJOR_MERGE 在 19:42:54～19:45:46 之间，合计 51.8 MB、1851127 行（`t6f_major_poll_sys.log`、`t6f_major_result.log`）。
  - tablet 200308（e06_redo_test）：19:43:11 先有一次 MINI_MERGE（合并前的转储，0 行），19:43:14 MAJOR_MERGE → **MAJOR 174536 B，30000 行**；旧的空 MAJOR 与 MINI 暂时仍在列表中（等待回收）。金表 lineitem 的 tablet 也生成了新的 MAJOR（35.9 MB，与旧 MAJOR 同大小）。
  - 合并后 LS 1001 `base_lsn` 2684190720 → **2751295488（第 41 块）**——合并前的转储让检查点前移；日志盘 78.44%。收尾 check_gold PASS（数据不变）。
- 分析：全量合并把每个 tablet 的 major + minor/mini 合成新的基线 SSTable，并把冻结点 `frozen_scn` 广播给全租户；它是"每天一次"的重活（`major_freeze_duty_time = 02:00`），mini 模式下 599 个 tablet 用了约 4 分钟。旧基线来自哪里：金表 lineitem 在 P1 加主键时做的是离线 DDL，DDL 直接生成了基线 SSTable，所以虽然从未做过全量合并，金表也有 MAJOR。test 自部署以来没有自动合并的原因**未查明**：容器自 11-16 16:51 UTC 起一直在运行，按 `major_freeze_duty_time = 02:00` 理应触发过一次；相关的 rootservice.log 已被轮转删除，无法回查。
- 与指导书差异：指导书未涉及（可选扩展）。

### 4.13 T6-⑦ 系统日志与事务日志的区别（指导书 §1.2）

| 维度 | 系统日志（syslog） | 事务日志（clog / WAL） |
|---|---|---|
| 作用 | 可观测性：监控、报警、排障（"发生了什么"） | 一致性与持久性：宕机恢复、副本同步（"数据改成了什么"） |
| 内容 | 文本行：时间、级别、模块、函数、线程、租户、trace_id、参数 | 二进制 redo：事务的修改、提交记录；按 LSN 编址 |
| 组织 | 按进程 / 功能分文件：observer / rootservice / election / trace | 按**日志流**：每个租户的每个日志流一串 64 MiB 块（数据按 tablet 组织，tablet 归属日志流，见第 7 章 4.2） |
| 位置 | `/root/ob/log` | `/root/ob/store/clog/tenant_<id>/<ls_id>/log` |
| 写入时机 | 随时，异步（`enable_async_syslog`），超带宽（30MB/s）直接丢弃 | 事务执行中先写、提交前必须持久化（4.8～4.9），不能丢 |
| 级别 / 开关 | 7 级，可按模块、三层设置 | 无级别，不能关 |
| 空间与回收 | 256 MB 轮转，按文件数删最老的历史文件（名额共用） | 预分配，80% 复用最老且已过检查点的块，95% 停写；归档开启时还要等归档 |
| 丢失的后果 | 失去排障线索 | 已提交事务可能无法恢复 |

### 4.14 T7 收尾
- 需求理解：确认全局参数恢复、归档关闭、GLOBAL 变量为默认、副本清理、金表未变。
- SQL：`sql/exp06/t7_final_state_sys.sql`、`t7_final_state_test.sql`；`scripts/clean_copies.sh`（`logs/exp06/t7_cleanup.log`）；`scripts/check_gold.sh`（`logs/exp06/t7_check_gold.log`）。
- 结果（19:47～19:48）：`syslog_level = WDIAG`（SHOW PARAMETERS 与 GV$OB_PARAMETERS 两处），其他日志参数与 T0 相同；三租户 NOARCHIVELOG、归档 STOP，P4 的 `LOG_ARCHIVE_DEST` / `DATA_BACKUP_DEST` 配置保留；test GLOBAL 与 T0 完全相同；e06_ 副本（e06_fill 已在 t6f 前删除，e06_redo_test 由 clean_copies 删除）/ 触发器 / 视图为 0，库内只有 8 张金表；金表统计信息仍为 16:48:54～59，TUESDAY_WINDOW 仍未运行；**check_gold PASS（47 项，19:48:33）**。
- 分析：本章对环境的持久影响只有两处，均属正常运维且不可逆：① test LS 1001 回收了 1 个日志块（`begin_lsn` 67104768）；② test 做了一次全量合并（`frozen_scn` 1794915706762461646），金表的基线 SSTable 被重写，数据不变。
- 与指导书差异：无。

## 参数修改与恢复记录

| 参数 / 变量 | 级别 | 原值 | 临时值 | 修改时刻 | 恢复时刻 | 恢复后的值（证据） |
|---|---|---|---|---|---|---|
| `syslog_level` | 集群（sys 执行 ALTER SYSTEM） | WDIAG | `sql.*:debug, common.*:error` | 18:52:56（日志生效 10:52:56.858 UTC） | 18:53:06（日志最后一条 10:53:06.664 UTC），**开启 9.8 s** | WDIAG（`t3a_syslog_restore_sys.log`、`t7_final_state_sys.log`） |
| `ob_log_level` | 会话（test） | disabled | `sql.*:error`（t3a）/ `sql.*:debug`（t3b） | 18:53:01 / 18:56:17 | 同一会话内 `SET … = DEFAULT` | disabled（`t3a_sys_level_query.log`、`t3b_session_stmt_level.log`；GLOBAL 始终 disabled） |
| `ob_enable_show_trace` | 会话 | 0 | 1 | 19:03:40（t4e） | 同文件末尾 SET 0，会话结束 | 0（`t7_final_state_test.log`） |
| `ob_query_timeout` | 会话 | 10 s | 600 s | 各 SQL 文件开头 | 会话结束即失效 | GLOBAL 10000000（`t7_final_state_test.log`） |
| MINOR FREEZE | test 租户（操作） | — | — | 19:32:04 | — | 转储完成（`t6d_minor_freeze.log`） |
| MAJOR FREEZE TENANT = test | sys（操作） | — | — | 19:41:46 | 19:45:55 完成 | IDLE（`t6f_major_poll_sys.log`） |
| 归档 | — | NOARCHIVELOG | **未改** | — | — | NOARCHIVELOG（`t7_final_state_sys.log`） |
| 日志盘水位等其他参数 | — | 80 / 95 / 60 | **未改** | — | — | 同 T0 |

## 日志盘占用时间线（test 租户，LS 1001）

| 北京时间 | 事件 | begin_lsn | base_lsn | end_lsn | 已用（B / %） | 证据 |
|---|---|---|---|---|---|---|
| 18:46:00 | T0 | 0 | 2684190720 | 2714611405 | 2797 MB / 78.05 | `t0_state.log` |
| 19:15:21 | T6-① | 0 | 2684190720 | 2716589109 | 2937440569 / 78.16 | `t6a_log_disk_params_sys.log` |
| 19:19:41 | A 前 | 0 | 2684190720 | 2716882582 | 2938074194 / 78.18 | `t6b_redo_single_txn.log` |
| 19:19:42 | A 后（+1.95 MB） | 0 | 2684190720 | 2718833836 | 2940027924 / 78.23 | 同上 |
| 19:21:07 | B 前 | 0 | 2684190720 | 2718920617 | 2940220112 / 78.24 | `t6c_row_inserts_txn.log` |
| 19:21:23 | B 后（+1.99 MB） | 0 | 2684190720 | 2720911513 | 2942227995 / 78.29 | 同上 |
| 19:22:10 | C 前 | 0 | 2684190720 | 2720961422 | 2942335013 / 78.29 | `t6c_row_inserts_auto.log` |
| 19:26:42 | C 后（+5.35 MB） | 0 | 2684190720 | 2726308801 | 2947932733 / 78.44 | 同上 |
| 19:32:50 | MINOR FREEZE 后 | 0 | 2684190720 | 2726708927 | 2948786091 / 78.46 | `t6d_minor_freeze.log` |
| 19:34:04 | 回收实验前 R0 | 0 | 2684190720 | 2726796610 | 2948977734 / 78.47 | `t6e_recycle.log` |
| 19:34:41 | R5（第 5 批后，峰值快照） | 0 | 2684190720 | 2780309010 | 3002539966 / **79.90** | 同上 |
| 19:34:49.9 | 越过 80%，回收块 0 | — | — | — | — | `sh_t6e_clog_files.log` |
| 19:34:50 | R6（第 6 批后） | **67104768** | 2684190720 | 2790781206 | 2945915025 / 78.39 | `t6e_recycle.log` |
| 19:35:18 | 回收后 +30 s | 67104768 | 2684190720 | 2790809679 | 2945976123 / 78.39 | 同上 |
| 19:46:13 | 全量合并后 | 67104768 | **2751295488** | 2791546664 | 2947866828 / 78.44 | `t6f_major_result.log` |
| 19:48:00 | 收尾 | 67104768 | 2751295488 | 2791676918 | 2812 MB / 78.45 | `t7_final_state_sys.log` |

本章显式写入的 redo：A 1.95 + B 1.99 + C 5.35 + 回收实验 63.98 ≈ **73.3 MB**；全程未超过 80.17%，未触及 90% 停写线。

## 5 问题与处理
1. **`ob_enable_show_trace` 没有 GLOBAL 值**：t0_state_test 首跑报 1238，改为只查会话值后重跑。
2. **"时间范围"取错**：第一次 PALF 基线统计用 `cat observer.log*` 后直接取首末行当时间范围，而通配顺序（observer.log 在前）不是时间序；改写成 `t6_palf_stats.sh`（先按时间排序、支持窗口）重做，`sh_t6_palf_baseline.log` 已是新结果。
3. **注释行混入审计**：`run_sql.sh` 带 `-c`，SQL 文件里的注释行会作为空语句发送并进入审计（ENV.md §8.5），t5 首跑的 digest / stat 等价查询把它们也算进去了；加 `query_sql NOT LIKE '--%'` 后重跑，首跑日志保留为 `t5_slow_sql_err.first_run.log`。
4. **宿主没有 bc**：`t6c_row_inserts.sh` 的 txn 那次运行末行 `host_wall` 为 0.000s（`bc: command not found`），计时以日志里的 NOW(6) 快照为准；脚本已改用 awk，auto 那次正常（291.661 s，含两次 10 s 空闲与启动）。
5. **grep 正则误匹配**：找回收日志时 `-iE "…|delete|gc|…"` 把 `has_set_deleted` 也匹配进来，输出成了 PALF 慢写行；改为只看 `T1002_PalfGC` 线程后得到完整回收链（`sh_t6e_clog_files.log` 中两段都保留）。
6. **预测与实测不符（如实记录）**：开工时推断"一跨过 80% 就会把 base_lsn 之前的 40 块全部回收、占用回落到约 10%"，实测只回收 1 块（4.11）；推断"每类日志各保留 4 个历史文件"（预探结论），实测为共用名额（4.2）。

## 6 小结要点【待本人改写】
- 两种"日志"别混：syslog 管"看得见"，clog 管"不丢数据"；前者可以调级别、会被轮转删除，后者必须先于提交落盘、只能在检查点之后按水位复用。
- 排障的基本功是 trace_id：审计里找到它，再到 `observer.log*` 里 grep（要快，还要换算 UTC）；`[slow query]` / `[err query]` 这类强制打印在 WDIAG 下也有。
- 改全局日志级别的代价是实打实的：9.8 秒、2.7 万行、21 MB；所以优先用会话级或语句级 Hint，只影响自己。
- WAL 的三组数字：COMMIT 前 redo 已写 99%（先写日志）；每次提交 ≈ 25.8 ms、多写约 306 B（提交等日志）；转储后检查点前移、跨 80% 只复用最老的一块（回收以持久化为界）。
- 与第 5 章呼应：批处理快 240 倍的根本原因是少等了 999 次 clog 落盘。
- 实测推翻了自己的两个预期（回收量、syslog 名额），说明"看文档推结论"不如"做实验看数据"。

## 附 A 指导书 06-1 勘误表（四要素：指导书原写法 / 问题 / 我的做法 / 实测依据）

| # | 位置 | 指导书原写法 | 问题 | 我的做法 | 实测依据 |
|---|---|---|---|---|---|
| 1 | §1.4 | 日志文件分 observer.log、election.log、rootservice.log 三种 | 4.2.1.7 还有 trace.log（全链路追踪 span）；目录中另有 LOAD DATA 的 obloaddata.log.* | 四类分别说明作用 | `sh_t1_log_dir.log` ①④ |
| 2 | §1.4、§1.6 | "默认打印 INFO 级别以上"，"日志的默认打印级别为 INFO" | 实际默认 WDIAG（`source = DEFAULT`），即 ERROR～WDIAG 五级 | 恢复时一律恢复为 WDIAG | `t1_log_params.log` |
| 3 | §1.4 | 轮转后缀"格式为 yyyyMMddHHmmss" | 实为 17 位 `yyyyMMddHHmmssSSS`（含毫秒） | 如实记录 | `sh_t1_log_dir.log` ①② |
| 4 | §1.4 | ".wf 文件即使没到 256MB 也会一起轮转……总是一一对应" | `enable_syslog_wf = False` 时 .wf 从不轮转，只在 .log 轮转时写一行横幅 | 用该参数解释 .wf 几乎不更新 | `sh_t1_log_dir.log` ③ |
| 5 | §1.4 | 最大占用 = max_syslog_file_count × 256M × 3 × (wf ? 2 : 1) | 回收名额是各类日志**共用**的（rootservice 轮转后 observer 历史文件 4 → 3，总数仍 4）；且漏了 trace.log；按实测上限约 (4 + 4) × 256 MB = 2 GB | 三种估算并列，以实测为准 | `sh_t1_log_dir.log` ④⑤、`t1_log_params.log` |
| 6 | §1.4 | "原生支持日志归档（enable_syslog_recycle）" | 这是按文件数**删除**最老的系统日志（回收），不是归档，易与 clog 的 ARCHIVELOG 混淆 | 报告中称"回收" | `t1_log_params.log`（参数说明 "log file recycling"） |
| 7 | §1.5 | 格式 `[thread_id] [coroutine_id] [trace_id] [lt] [dc]` | 4.x 为 `[线程号][线程名][T租户][trace_id] [lt=][errcode=]`，无协程号与 dc | 按实际字段拆解 | `sh_t2_log_format.log` |
| 8 | §1.5、§1.6 | §1.5 列 6 级（含 USER_ERR）；§1.6 表列 7 级；样例写 "six different log levels" | 自相矛盾；4.2.1.7 为 7 级 DEBUG / TRACE / WDIAG / EDIAG / INFO / WARN / ERROR，无 USER_ERR | 以参数内置说明为准 | `t1_log_params.log` |
| 9 | §1.6 | 系统级 `sql.*:debug` 可打出 DEBUG 日志 | 发行版中 DEBUG 级打印语句不存在：窗口内 0 行 DEBUG、27065 行 TRACE | 以 TRACE 行统计效果 | `sh_t3a_sys_level.log` |
| 10 | §1.6 | 打印时优先级"语句 > Session > 系统" | 成立，但语句级要等 Hint 被解析（`init_stmt_hint`）后才生效，之前的约 10 行按会话 / 系统级打印 | 表中注明 | `sh_t3b_grep.log` |
| 11 | §1.6 | MySQL C 客户端不加 -c 会剥掉 Hint | 本环境 obclient 经管道输入时不带 -c 也保留（E25⑪，`00` 第 5 节已勘误） | 脚本照常带 -c | `logs/exp08/t231b_hint_c*.log` |
| 12 | §2.4（编号） | "2.4 操作日志""2.5 审计日志"夹在 1.6 与 1.6.1、1.6.2 之间 | 章节编号混乱（目录亦然） | 按内容引用 | PDF 第 10、15 页 |
| 13 | §2.4 | "登录系统租户，通过 GV$OB_SQL_AUDIT 查询" | 业务租户也能查本租户（按 effective_tenant_id，含系统代执行的内部 SQL） | test、sys 两处都查 | `t4b_audit*.log`、`t4d_audit_visibility.log` |
| 14 | §2.4 | `grep -n '<trace_id>' observer.log` | 应查 `observer.log*` 且要尽快（约 15～23 分钟轮转，历史名额只够约 1.5 小时）；日志时间为 UTC | 用 `observer.log*`，并列出审计与日志两种时间 | `sh_t4c_grep_trace.log` |
| 15 | §2.5、§1.6.2～§1.7.2 | ODP 的 digest / stat / slow / error / limit 日志与 Prometheus | 本环境（Docker 单机镜像）未部署 ODP，均不可得 | 说明 + 审计等价查询 + `[slow query]` | `t5_slow_sql_err.log`、`sh_t5_grep.log`、ENV.md U12 |
| 16 | §1.6.3 | 慢 SQL 阈值 `slow_query_time_threshold` 默认 500 ms | 那是 ODP 的；OBServer 侧是 `trace_log_slow_query_watermark = 1s`，记在 observer.log 的 `[slow query]` | 两者对照 | `t1_log_params.log`、`sh_t5_grep.log` |
| 17 | §1.8.2 | "位于 store/clog/tenant_xxxx 目录下……单个日志文件的大小为 64 MB" | 实为 `tenant_<id>/<ls_id>/log/<块号>`；块文件 64 MiB 其中 4 KiB 块头、可写 67104768 B；整个日志盘从 log_pool 预分配 | 目录与块号核对 | `sh_t6a_clog_dir.log`、`sh_t6e_clog_files.log` |
| 18 | §1.8.3 | "当事务内数据超过 2 MB 时，生成 Redo 日志" | 不到 2 MB 的事务（1.95 MB）在 COMMIT 前已把 99% 的 redo 写入 clog | 以 LSN 实测为准，触发条件写"未查明" | `t6b_redo_single_txn.log`、`t6c_row_inserts_txn.log` |
| 19 | §1.8.6 | `log_disk_utilization_limit_threshold` "占总磁盘空间的百分比"，超过后"OBServer 节点不再允许任何新事务的写入" | 4.x 为**租户级**参数，相对于该租户 Unit 的日志盘（test 3584 MB）；影响的是该租户 | 用租户占用计算水位 | `t6a_log_disk_params_sys.log` |
| 20 | §1.8.6 | `log_disk_utilization_threshold` "默认值是 80%，不可修改" | 4.2.1.7 中 `edit_level = DYNAMIC_EFFECTIVE`，可修改（本章未改） | 如实记录 | `t0_state.log` |
| 21 | §1.8.6 | 80% "开始复用最老的日志文件" | 成立；细化：一次只复用够用的块（本例 1 块），不是回收全部可回收块 | 记录回收前后 | `t6e_recycle.log`、`sh_t6e_clog_files.log` |
| 22 | §1.6 | `kill -41/-42 $pid` 调级别 | 有效但会被配置刷新覆盖；本实验为安全只讲原理、未执行 | — | 任务卡安全约束 2 |
| 23 | §1.6 操作示例 | 路径 `/opt/obdemo/oceanbase/log` | 本环境为 `/root/ob/log`（数据 `/root/ob/store`） | 用实际路径 | `sh_t1_log_dir.log` |

## 附 B 截图清单
见 `evidence/SCREENSHOTS_TODO.md` 第 6 章：S6-1 日志目录与名额共用、S6-2 日志格式与级别分布、S6-3 三层级别效果与恢复确认、S6-4 审计 + grep、S6-5 SHOW TRACE、S6-6 慢 SQL、S6-7 clog 目录与回收、S6-8 LSN 增量、S6-9 PALF 慢写统计、S6-10 freeze 前后。全部截取已提交的日志。
