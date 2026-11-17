# 第7章 数据库物理设计（对应指导书 06-2《OceanBase 数据库物理设计》v2.1）

> 素材来源：`sql/exp07/*.sql` → `logs/exp07/*.log`（同名）。前缀与任务卡对应：t1 表空间、t2 分区表、t3 普通表索引、t4 分区表索引；`*_err.sql` 含预期失败的语句，用 `run_sql.sh -f` 运行，以日志 ERROR 行为准（ERROR 行可能出现在语句回显的紧上方）。
> 计时组：`sql/exp07/timing/t7xx_*.sql`（`gen_timing.py` 生成）→ `logs/exp07/timing/*.log`，汇总 `logs/exp07/timing_summary.md`（`parse_timing.py`）。
> 多会话场景（分区 DDL 与持锁事务）：`scripts/exp07_scenarios.py` 由 `scripts/txn_harness.py --scenarios exp07_scenarios --chapter exp07` 执行 → `logs/exp07/t2_lock_*.md / .log`、`sql/exp07/t2_lock_*_session*.sql`。

## 1 实验目的
1. 了解 OceanBase 的数据如何存放：表空间在 OB 中是什么、表 / 分区 / 索引与 tablet、日志流的关系。
2. 掌握 Range / Range Columns、Hash / Key、List Columns 与组合分区的建法，理解"分区键必须包含在主键中"等约束，能按业务访问模式设计分区。
3. 掌握分区的增、删、清空、按分区查询与数据转移，验证分区裁剪对查询的作用。
4. 掌握普通表上单列、多列、唯一、表达式索引的创建、查看、重命名、删除，能用选择度判断一个索引会不会被用上。
5. 理解分区表上 LOCAL 与 GLOBAL 索引的差别，以及各自适用的查询。

## 2 实验环境
OceanBase CE 4.2.1.7（Docker 单机 mini 模式），业务租户 `test`，库 `tpch_2024212936`，客户端 obclient（`run_sql.sh`：`-c -vvv -t --unbuffered`，`-c` 保留 Hint）；多会话场景用宿主机 `.venv` 中的 PyMySQL 1.2.4（harness 1.2）。详见 `ENV.md` §1～§4、§12、§14。
- 计时时宿主空闲内存 0.83～1.55 GB（各组 `.env` 文件与 `timing_summary.md` 表头），容器 CPU 约 1 核空闲占用。
- 所有改动都在 `e07_` 副本上：同时存在的 30 万行大副本最多 3 张（t2d 时 `e07_orders_y` + `e07_orders_h` + `e07_orders_l`），用完即删；阶段末全部清理（4.19）。金表只读。

## 3 实验内容与要求

| 指导书 | 内容 | 本章做法 | 文件 |
|---|---|---|---|
| §1.1～1.2 表空间 | 建多个表空间、在其上建对象、查询 / 删除 | 本环境不支持：test、sys 两个租户逐条取证；替代实验改为"表 / 分区 / 索引 → tablet → 日志流"映射 | t1_*、t4d |
| §1.3～1.6 分区表 | 四种分区策略、建分区表 | 复现指导书示例（并说明其倾斜）；Range（按年，两种写法）、Hash、Key、List Columns、Range+Hash 组合各建一次，均写业务理由；报错链 1503 / 1659 / 1697 | t2a～t2d |
| §1.7 管理分区 | 删除、添加、重命名分区；查询分区；数据转移 | ADD / DROP / TRUNCATE、按分区查询、INSERT…SELECT；REORGANIZE / RENAME / EXCHANGE 留报错；加做：直接改已有表的分区规则、分区 DDL 与持锁事务的并发 | t2e～t2g、t2_lock_* |
| （任务卡）分区裁剪 | — | 按年分区表 vs 非分区副本：计划 + 计时；四种日期写法 × 两种分区写法 | t2h、t772 |
| §2.5 普通表索引 | 单列、多字段索引；查询、重命名、删除 | 指导书两条查询的选择度分析 + Hint 对照 + 计时；唯一索引；表达式索引（函数索引、生成列）与部分索引；主键的删除与重建 | t3a～t3h、t731～t734 |
| §2.3～2.4、§2.6 分区表索引 | LOCAL / GLOBAL 索引的创建与删除 | 默认 LOCAL；LOCAL vs GLOBAL 在带 / 不带分区键查询上的计划与计时；唯一性；全局分区索引；加做：带全局索引的滚动窗口 | t4a～t4e、t741～t742 |

- **选做取舍**：任务卡的可选项都做了（组合分区、分区 DDL 并发、全局分区索引）。分区裁剪的 lineitem 选做**未做**：30 万行的 orders 上已经测到 5.6 倍的差距（4.10），不必再建 120 万行副本。
- **加做**（任务卡外，均只动副本）：计划缓存使"按选择度选计划"失效的取证（4.12）、函数索引代价估计的追查（4.14）、带全局索引时删除分区（4.18）。

## 4 实验步骤与结果

### 4.0 公共说明
- 副本：`e07_orders`（`LIKE orders`，主键 o_orderkey、无外键，E14）与各分区表都由 `INSERT … SELECT * FROM orders` 导入，每张都用整行 CRC 和与金表比对（643769946054224，`t2a/t2c/t2d/t2g/t2h/t3f` 日志）。
- 每个文件开头 `SET ob_query_timeout = 600000000`（会话级）。
- 统计信息：看计划前用 `CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', '<表>')` 收集并留证（t3a ②、t4a）。**另有一次未留日志的探测**：15:18:06 在命令行对 `e07_orders_y` 试了一次同样的调用（确认 MySQL 模式能用 DBMS_STATS），t4a 中又正式收集了一次。
- 计时口径：同一 obclient 会话，各写法交替，预热 1 + 正式 5，取中位数；主口径为 `GV$OB_SQL_AUDIT.ELAPSED_TIME`（30 万行上的差别多为毫秒级，obclient 回显只有 1 ms 精度）。**每个计时文件开头 `ALTER SYSTEM FLUSH PLAN CACHE`**（只清本租户），原因见 4.12。

### 4.1 T1 表空间：不支持的取证（指导书 §1.1～1.2）
- 需求理解：指导书要求"创建多个表空间，并在不同的表空间上创建对象，再查询、删除"。审查窗口预探（E22 ①）已知本环境不支持，这里在 test 与 sys 两个租户留下全部错误码，并查看与表空间有关的系统对象。
- SQL：`sql/exp07/t1_tablespace_err.sql`（test，`-f`）、`sql/exp07/t1_tablespace_sys_err.sql`（sys，`-t sys -f`）。
- 结果：

  | 语句 | test 租户 | sys 租户 |
  |---|---|---|
  | `CREATE TABLESPACE e07_ts1` | **1235** statement type not supported | **1235** |
  | `… ADD DATAFILE 'x.ibd' FILE_BLOCK_SIZE = 16384`（MySQL InnoDB 写法） | 1064（near 'ADD DATAFILE…'） | 1064 |
  | `… ADD DATAFILE 'x.ibd'` | 1064 | — |
  | `… RELATIVE LOCATION '…' MAXSIZE '10G'`（指导书 §1.2 描述的 openGauss 写法） | 1064 | — |
  | `CREATE TABLE e07_ts_t (…) TABLESPACE e07_ts1` | **4354** tablespace does not exist（表未建出，计数 0） | — |
  | `ALTER TABLE e07_ts_probe TABLESPACE e07_ts1 / innodb_system` | 4354 / 4354 | — |
  | `DROP TABLESPACE e07_ts1` / `DROP TABLESPACE IF EXISTS e07_ts1` | 1235 / 1064 | 1235 / — |
  | `SELECT * FROM oceanbase.DBA_OB_TABLESPACES` | 1146 视图不存在 | — |

  内部对象倒是有：sys 里能查到 `__all_tenant_tablespace`、`__all_virtual_tenant_tablespace`（及 `_history`）与 `V$ENCRYPTED_TABLESPACES`，sys 租户 `__all_tenant_tablespace` 0 行；`information_schema.FILES` 0 行；`information_schema.PARTITIONS.TABLESPACE_NAME` 全为 NULL；三个租户的 `tde_method`（透明加密方式）都是 `none`（"cannot use tde"）。物理存储属性写在表上：`SHOW CREATE TABLE orders` 末尾是 `COMPRESSION = 'zstd_1.3.8' … BLOCK_SIZE = 16384 … TABLET_SIZE = 134217728 PCTFREE = 0`；数据目录 `data_dir = /root/ob/store`（只读集群参数）、数据文件大小 `datafile_size = 10G`。
- 分析：
  - OB 的元数据里保留了"表空间"这一对象（内部表、加密表空间视图），但用户语句在本环境一律不开放。OB 文档把 MySQL 模式的表空间描述为透明加密（TDE）的载体；本环境 `tde_method = none`，**推测**社区版 4.2.1 没有提供这项功能，所以连建表空间的语句也不开放——**这是推测，未查到官方的版本说明**。
  - OB 不靠表空间组织存储：一个租户的数据都在同一个数据文件（block_file）里，以宏块为单位分配；表的存储参数（压缩算法、宏块内微块大小、tablet 拆分阈值）直接写在表定义上。"数据放在哪里"要看 tablet 与日志流（4.2）。
- 与指导书差异：§1.2 前 9 条（控制磁盘布局、放到 SSD / 慢盘、配额、使用率 90% 只读、`pg_location` 目录、配额带来 30% 性能影响、MAXSIZE 误差 500MB）抄自 openGauss，在 OB 中都不成立；§1.2 最后一段"OceanBase 数据库并非一个多数据文件的数据库系统，表空间是为了兼容而设计的概念……系统自动管理，用户不需要显式创建"是对的，与前文矛盾。§1.1 的实验目的"学会创建多个表空间"在本环境无法完成，以取证 + 替代实验代替（附 A 第 1、2 条）。

### 4.2 T1 替代实验：表 / 分区 / 索引 → tablet → 日志流（与 T4.6 合并）
- 需求理解：用系统视图说明 OB 的数据到底放在哪里：每个分区、每个 LOCAL 索引分区是不是各自一个 tablet，GLOBAL 索引是不是独立的 tablet，它们属于哪个日志流。
- SQL：`sql/exp07/t4d_tablet_map.sql`（在 T4 的索引都建好之后执行，`DBA_OB_LS`、`DBA_OB_TABLE_LOCATIONS`、`GV$OB_SSTABLES`、`DBA_OB_TABLET_REPLICAS`）。
- 结果（`logs/exp07/t4d_tablet_map.log`）：
  - test 租户有两个日志流：LS 1（系统日志流）与 LS 1001（用户数据）。下面所有 tablet 都在 **LS 1001**，角色 LEADER。
  - | 对象 | 类型 | tablet 数 | 分区 |
    |---|---|---|---|
    | `e07_orders`（非分区） | USER TABLE | 1 | — |
    | `e07_orders_y`（按年 7 分区） | USER TABLE | 7（tablet 200176～200182） | p2015～p2021 |
    | `idx_y_status` / `idx_y_totalprice_local` / `idx_y_custkey_local` / `uk_y_cust_date_clerk`（LOCAL） | INDEX | 各 7 | 与表相同的 p2015～p2021 |
    | `idx_y_custkey_global`、`uk_y_orderkey`（GLOBAL，非分区） | INDEX | 各 **1** | — |
    | `idx_y_custkey_gp`（GLOBAL，HASH 4 分区） | INDEX | 4 | p0～p3 |
  - 索引在 `DBA_OB_TABLE_LOCATIONS` 中以内部索引表出现，表名 `__idx_500303_<索引名>`（500303 是数据表的 table_id），tablet_id 从 1152921504606847005（= 2^60 + …）起编号，与数据表的 200xxx 分属两个号段。
  - 按年分区表 7 个数据 tablet 的存储对象：MINI SSTable 7 个（共 9.8 MB，转储后的增量）、MAJOR 9 个（1.3 MB）、MemTable 1 个；`DBA_OB_TABLET_REPLICAS` 中 p2019、p2020 两个 tablet 的 data_size 约 0.66 MB（已有一次合并），其余为 0（数据还在 MINI SSTable 里）。
  - 锁视图里 TM 锁的 ID1 就是 tablet_id（4.9），用 `DBA_OB_TABLE_LOCATIONS` 可以把 tablet 反查回"表 + 分区"（⑤：p2019 → e07_orders_y）。
  - 旁证：离线 DDL 会换 tablet——`e07_orders` 在 t3a 时是 tablet 200254，经过 t3f 的删除 / 重建主键后变成 200298。
- 分析：OB 中"分区"就是 tablet：它是数据存储、迁移与负载均衡的最小单位（指导书 §1.4 说"存储单位和负载均衡单位都是分区"，4.x 中准确地说是 tablet）。tablet 归属日志流，日志流是 Paxos 复制与事务提交的单位。LOCAL 索引与表分区一一对应（同分区的数据与索引在同一个 tablet 组），GLOBAL 索引自成一个（或按自己的分区方式成为若干个）tablet。所有 tablet 的 SSTable 宏块都落在同一个数据文件里（`data_dir = /root/ob/store`；数据文件与 clog 的细节属于第 6 章，不展开）。
- 与指导书差异：§2.6.1"一个 LOCAL 索引对应一个具体分区（有多少个分区就有多少个索引文件），GLOBAL 索引则对应整个分区表（只有一个索引文件）"——"文件"说法不对，实际是 tablet，都在同一个数据文件里；而且 GLOBAL 索引也可以分区（本例 4 个 tablet）（附 A 第 13 条）。

### 4.3 T2.1 复现指导书分区示例（§1.6.1、§1.7）与数据倾斜
- 需求理解：照原样复现指导书 `partition_orders_1`（主键 o_orderkey，RANGE(o_orderkey) 100 / 200 / 300 / MAXVALUE），按指导书的顺序做 §1.7.1 删 p4、加 p_4 与 §1.7.3 导入，观察各分区行数。
- SQL：`sql/exp07/t2a_guide_example.sql`（表名改为 `e07_orders_p0`，其余照抄；`table_schema='tpc'` 改为 `DATABASE()`）。
- 结果（`logs/exp07/t2a_guide_example.log`）：
  - 建表 1.028 s；`DROP PARTITION p4` 0.278 s、`ADD PARTITION (p_4 … MAXVALUE)` 0.179 s（此时表是空的）；`INSERT … SELECT * FROM orders` 300000 行 4.671 s。
  - 各分区行数 **p1 27 / p2 28 / p3 24 / p_4 299921**（与预期值一致），p_4 占 **99.974%**；订单号 1～1200000，`o_orderkey % 32` 只有 8 种取值（稀疏键，基线 §1）。
  - 指导书的写法 `select count (*) from … partition(p2)` 在 OB 可执行，返回 28；`select * from … partition(p2)` 返回 28 行。
  - `information_schema.TABLES`：ENGINE 显示 InnoDB（兼容显示），CREATE_OPTIONS 为 NULL（MySQL 会显示 `partitioned`）；`PARTITIONS.TABLE_ROWS` 为 NULL（未收集统计信息，E22 ⑦）。
- 分析：订单号上界是 1200000（SF×6000000），按 100 / 200 / 300 切分只把前 79 个订单分出去，其余全部挤在兜底分区，分区没有起到任何作用；而且订单号与业务查询（按时间、按客户）无关，按它做 Range 也无法裁剪。正确的思路是按查询与数据生命周期的维度分区（4.5、4.6）。
- 与指导书差异：①示例的分区边界无业务意义且严重倾斜；②"此分区表分区键为 id"——表里没有 id 列，是 o_orderkey；③`table_schema='tpc'` 是旧库名；④`select count (*)` 在 MySQL 默认 sql_mode 下会报语法错误，OB 接受；⑤§1.7.3 演示 `select * from partition_orders_1` 会把 30 万行刷到屏幕上（附 A 第 3～6 条）。

### 4.4 T2.2 分区键与主键：1503 / 1659 报错链
- 需求理解：按任务卡"先故意犯错再修正"：主键只用 o_orderkey、按年份分区 → 1503 → 主键改为 (o_orderkey, o_orderdate)；顺带演示 `RANGE(o_orderdate)` 的 1659，以及 HASH / LIST / KEY 的同类错误。
- SQL：`sql/exp07/t2b_partition_err.sql`（`-f`，只建空表，成功的对照表在文件末尾删除）。
- 结果（`logs/exp07/t2b_partition_err.log`）：

  | 写法 | 结果 |
  |---|---|
  | PK(o_orderkey) + `RANGE(YEAR(o_orderdate))` | **1503** A PRIMARY KEY must include all columns in the table's partitioning function |
  | PK(o_orderkey) + `RANGE COLUMNS(o_orderdate)` | 1503 |
  | PK(o_orderkey, o_orderdate) + `RANGE(o_orderdate)` | **1659** Field 'o_orderdate' is of a not allowed type for this type of partitioning |
  | `RANGE(YEAR(…))` 但边界写日期 `'2016-01-01'` | **1697** VALUES value for partition 'p2015' must have type INT |
  | 边界不递增 | 1493 VALUES LESS THAN value must be strictly increasing |
  | PK 含日期 + `RANGE(YEAR(…))` / `RANGE COLUMNS(…)` | 都成功（0.167 / 0.129 s） |
  | PK(o_orderkey) + `HASH(o_custkey)` | 1503 |
  | `HASH(o_orderdate)`（非整型） | 1659 |
  | `LIST(o_orderpriority)`（字符列不带 COLUMNS） | 1659 |
  | PK(o_orderkey) + `LIST COLUMNS(o_orderpriority)` / `KEY(o_clerk)` | 1503 / 1503 |
  | 无显式主键 + `HASH(o_custkey)` | 成功（0.309 s，隐藏主键） |
- 分析：OB 的表按主键组织，主键唯一性只能在一个 tablet 内检查；如果主键不含分区键，同一个主键值可能落到不同分区，唯一性就无从保证——所以分区键必须是主键（以及每个唯一键）的子集（D8）。RANGE / LIST / HASH 要求整型表达式（D9），日期须经 YEAR() 之类转成整数，或改用 RANGE COLUMNS / LIST COLUMNS / KEY。
- 与指导书差异：§1.5.1"Range 分区的分区键只支持 INT 类型"与 §1.6.1 的语法 `RANGE (expr(column_name) | column_name)` 都没错，但指导书示例用主键 o_orderkey 做分区键，所以没碰到 1503；按任何非主键列分区都要先改主键（附 A 第 7 条）。

### 4.5 T2.2 Range 分区：按订单年份（两种写法）
- 需求理解：设计一个有业务意义的 Range 分区，并把另一种写法至少建一次留证。
- SQL：`sql/exp07/t2c_range_year.sql`。正式表 `e07_orders_y`：主键 (o_orderkey, o_orderdate)，`PARTITION BY RANGE (YEAR(o_orderdate))`，p2015～p2021（`VALUES LESS THAN (2016)` … `(2022)`），**不设 MAXVALUE**；对照表 `e07_orders_yc`：`RANGE COLUMNS (o_orderdate)`，边界 `'2016-01-01'` …，只导入订单号 ≤ 2000 的 500 行。
- 结果（`logs/exp07/t2c_range_year.log`）：
  - 建表 0.737 s，导入 300000 行 3.294 s。各分区 **45398 / 45124 / 45824 / 45841 / 45373 / 45393 / 27047**，每个分区的最早 / 最晚日期正好是该年的 1 月 1 日 / 12 月 31 日（2021 年到 08-02），与金表按年计数逐年相等；`PARTITION (p2019)` 的总额 **6474394098.79**；整表 CRC 与金表一致。
  - RANGE COLUMNS 表 7 个分区计数 70 / 77 / 84 / 79 / 70 / 79 / 44，与金表同条件按年计数相等。
  - 指导书 §1.6.1 说 MAXVALUE 分区"也包含空值"——用可空分区键的小表 `e07_null_probe` 实测：NULL 落在**第一个分区 p1**（与 50 同在），不在 pmax。
- 分析：
  - 业务理由：订单按时间增长；统计、对账、归档几乎都按年 / 月进行。按年分区后，①"某年的订单"只读一个分区（4.10）；②过期年份可以整分区 TRUNCATE / DROP，代替上百万行的 DELETE；③新年份 ADD PARTITION 只改元数据（4.7）。
  - 不设 MAXVALUE 是有意的：越界数据（2022 年）直接报 1526（4.7），能及时发现"忘了加新年份分区"，而不是悄悄堆进兜底分区、日后再也拆不开（本环境不支持 REORGANIZE，4.7）。
  - 两种写法的取舍要看查询怎么写：RANGE COLUMNS 对日期区间裁剪精确，RANGE(YEAR()) 对 `YEAR(d) = …` 能裁剪（4.10）。
  - NULL 的归属：MySQL 模式按 MySQL 的规则把 NULL 当作比任何值都小，放进第一个分区；"MAXVALUE 包含空值"是 Oracle 的规则。
- 与指导书差异：§1.6.1"仅允许最后一个分区的上限定义为 MAXVALUE……也包含空值"中"包含空值"不成立（附 A 第 8 条）；主键必须加上 o_orderdate（4.4）。

### 4.6 T2.2 Hash / Key / List Columns / 组合分区
- 需求理解：Hash（或 Key）、List Columns 各建一个有业务意义的分区表，看各分区是否均匀；可选的组合分区展示子分区命名与行数。
- SQL：`sql/exp07/t2d_hash_list.sql`（每张大副本计数后立即删除）。
- 结果（`logs/exp07/t2d_hash_list.log`）：
  - **HASH(o_custkey) 8 分区**（`e07_orders_h`，主键 (o_orderkey, o_custkey)，导入 3.090 s）：p0～p7 = **37644 / 37616 / 37177 / 37427 / 37685 / 37725 / 37517 / 37209**，与金表 `o_custkey % 8` 的计数逐个相同；每个分区里 `o_custkey % 8` 的最小值与最大值都等于分区号，各 2500 个客户（p2 为 2499：无订单的 28802 号 % 8 = 2）。客户 10 的 22 单全部在 p2，`EXPLAIN … WHERE o_custkey = 10` 显示 `partitions(p2)`。
  - **KEY 分区**（1000 行小表）：`PARTITION BY KEY () PARTITIONS 4` 成功，`SHOW CREATE TABLE` 显示 `partition by key()`，按主键哈希，4 个分区 230 / 249 / 263 / 258；`KEY (o_clerk)`（字符列）4 个分区 254 / 230 / 254 / 262。
  - **LIST COLUMNS(o_orderpriority)**（`e07_orders_l`，主键 (o_orderkey, o_orderpriority)，导入 3.308 s）：p_urgent / p_high / p_medium / p_notspec / p_low = **60073 / 60071 / 59418 / 60113 / 60325**，与金表一致；`… WHERE o_orderpriority IN ('1-URGENT', '2-HIGH') AND o_orderstatus = 'O'` 计划 `partitions(p[0-1])`。
  - **组合分区 RANGE(YEAR) + SUBPARTITION BY HASH(o_custkey) 4**（`e07_orders_rh`，建表 1.682 s，导入 3.534 s）：28 个子分区，自动命名 `p2015sp0`～`p2021sp3`；p2019 的 4 个子分区 11297 / 11387 / 11277 / 11412，合计 45373，与金表 2019 年按 `o_custkey % 4` 分组相同；`… WHERE o_custkey = 10 AND o_orderdate >= '2020-01-01' AND o_orderdate < '2021-01-01'` 裁剪到 `partitions(p5sp2, p6sp2)`（两个子分区，原因见 4.10）；整表 CRC 与金表一致。
- 分析：
  - HASH 的业务理由：按客户查订单（"我的订单"）是最高频的 OLTP 访问；按客户哈希后同一客户的订单集中在一个分区，带 o_custkey 的查询只读一个分区；不同客户的写入分散到 8 个分区，减少热点，且各分区大小相差不到 1.5%（37177～37725）。实测 OB 对整数分区键的 HASH 就是取模（分区号 = 值 mod 分区数），因此键值本身分布均匀时分区也均匀；若键值有规律（例如都是 8 的倍数），取模会严重倾斜。
  - LIST COLUMNS 的业务理由：优先级是固定的 5 个枚举值，催单 / 加急处理只关心 1-URGENT、2-HIGH，按优先级分区后这类查询只扫两个分区，低优先级分区可以单独归档。缺点：出现第 6 种取值时插入会失败（与无 MAXVALUE 的 Range 一样，需要先加分区）。
  - 组合分区的业务理由：一级按年满足时间裁剪与整年归档，二级按客户哈希把每年的数据再均匀打散，"某年某客户"的查询只落到 1 个子分区。
- 与指导书差异：§1.5.3"List Columns 分区……支持 INT 数据、DATE 类型和 DATETIME 类型"不完整，实测 CHAR 列可以做 LIST COLUMNS（附 A 第 9 条）；§1.5.2.2 关于 KEY 分区"不指定分区键时就是主键列"实测成立。

### 4.7 T2.3 分区管理：ADD / DROP / TRUNCATE、按分区查询，以及不支持的操作
- 需求理解：每种管理操作都留证；能成功的看前后计数，失败的留错误码并给替代方案。
- SQL：失败的在 `sql/exp07/t2e_partition_mgmt_err.sql`（`-f`），成功的在 `sql/exp07/t2f_partition_mgmt.sql`。
- 结果：
  - 失败（`logs/exp07/t2e_partition_mgmt_err.log`；每条失败后分区列表与行数都没变）：

    | 操作 | 结果 |
    |---|---|
    | 已有 MAXVALUE 时 `ADD PARTITION (p5 … LESS THAN (400))` | **1493** VALUES LESS THAN value must be strictly increasing |
    | 按年表加一个上界不大于现有上界的分区 | 1493 |
    | `REORGANIZE PARTITION p_4 INTO (…)`（拆分）/ `REORGANIZE PARTITION p1, p2 INTO (…)`（合并） | **4179** reorganize partition not allowed |
    | `RENAME PARTITION p_4 TO p4` | **1064** |
    | `EXCHANGE PARTITION p2 WITH TABLE e07_orders_ex`（含 `WITHOUT VALIDATION`） | **1064** |
    | `REMOVE PARTITIONING` / `REBUILD PARTITION` / `ANALYZE PARTITION` | 1064 / 1064 / 1064 |
    | 向无 MAXVALUE 的按年表插入 2022 年订单 | **1526** Table has no partition for value |
    | `DROP PARTITION p2030`（不存在） | 1507 Error in list of partitions to DROP |
  - 成功（`logs/exp07/t2f_partition_mgmt.log`）：
    - `SHOW PARAMETERS LIKE 'max_partition_num'` → 8192（租户级、动态生效，D9）。
    - 按年表 `ADD PARTITION (p2022 … LESS THAN (2023))` **0.151 s**；之后 2022 年订单可以插入并落在 p2022；`DROP PARTITION p2022` 0.104 s，行数 300001 → 300000，该行随分区消失。
    - 按分区查询：`PARTITION (p2019)` 与等价的 WHERE 条件都是 45373 行、6474394098.79；`PARTITION (p2019, p2020)` 90766 行。
    - `TRUNCATE PARTITION p2`：p2 28 → 0，总数 300000 → 299972，分区保留（0.135 s）。
    - `DROP PARTITION p3`：p3 的 24 行随分区删除，总数 299972 → 299948（0.098 s）；分区剩 p1 / p2 / p_4，原 [200, 300) 区间并入 p_4——随后插入订单号 250，它落在 p_4。
    - 指导书的数据转移（INSERT … SELECT）见 4.3。
- 分析：
  - ADD PARTITION 只能在末尾追加，并且要求新上界大于现有所有上界，所以有 MAXVALUE 时永远加不进去；有 MAXVALUE 的表要扩展，标准做法是 REORGANIZE 拆分兜底分区，而这在本环境被禁止（4179）——这正是 4.5 不设 MAXVALUE 的原因。
  - TRUNCATE / DROP PARTITION 是按分区删除数据最快的办法（0.1 s 级，与行数无关），代价是：DROP 会让该区间并入下一个分区，之后插入的数据会落到别处；存在 GLOBAL 索引时要同步维护索引，耗时会大幅上升（4.18：7.9 s）。
  - 替代方案：重命名分区——没有对应语法，只能在设计时取好名字，或用 `ALTER TABLE … PARTITION BY …` 重建分区定义（4.8）；交换分区——用 `INSERT … SELECT … FROM t PARTITION (p)` 搬数据，再 `TRUNCATE PARTITION`；拆分 / 合并分区——`ALTER TABLE … PARTITION BY` 整表重组。
- 与指导书差异：§1.7.1 标题有"重命名"，正文没有示例，本环境也不支持；§1.7.1 在**空表**上演示 DROP p4，没有说明有数据时 DROP 会连数据一起删；§1.7.3 列了 EXCHANGE PARTITION 的六条前提，实际演示的却是 INSERT … SELECT，而 EXCHANGE 在本环境是语法错误（附 A 第 10～12 条）。

### 4.8 T2.3 加做：改分区规则（已有非分区表 → HASH → RANGE）
- 需求理解：不新建表、不搬数据，直接把已有的非分区表改成分区表，再换一种分区方式，记录耗时（E22 ③：离线 DDL）。
- SQL：`sql/exp07/t2g_convert_partition.sql`（对象 `e07_orders_conv`，用完即删）。
- 结果（`logs/exp07/t2g_convert_partition.log`）：改前 PARTITIONS 中 0 个分区；`ALTER TABLE e07_orders_conv PARTITION BY HASH (o_orderkey) PARTITIONS 4` **9.054 s**，4 个分区各 75000 行；再 `PARTITION BY RANGE (o_orderkey) (r1 < 300001, r2 < 600001, r3 < 900001, r4 MAXVALUE)` **7.127 s**，各 75000 行；两次重组后整表 CRC 仍与金表相同。
- 分析：这是离线 DDL——整表重写到新的 tablet 中（30 万行约 7～9 s，是 INSERT … SELECT 3.3 s 的两倍多），期间会等待已有事务（P4 结论），数据量大时要安排在低峰期。它可以代替 §1.7.3 的"新建分区表 + INSERT … SELECT + 改名"：表名、索引、权限都不变。注意 HASH(o_orderkey) 恰好均匀，是因为 `o_orderkey % 4` 的分布均匀（订单号模 32 取 0～7）。
- 与指导书差异：指导书没有这种做法；它是 4.7 中 RENAME / EXCHANGE / REORGANIZE 都不可用时的统一替代方案。

### 4.9 T2.3 可选：分区维护 DDL 与持锁事务的并发
- 需求理解：D10 称 DROP / TRUNCATE PARTITION"会加分区级表锁"，P4 已证明离线 DDL 要等已有事务、在线 DDL 不等。这里让 T1 在 p2 中更新一行且不提交，另一会话分别对同一分区 / 其他分区做 TRUNCATE、DROP、ADD，看是否等待、锁视图里能看到什么、第三个会话还能不能写别的分区。
- SQL：`scripts/exp07_scenarios.py`（4 个场景；小表 `e07_plock`：orders 中订单号 < 400 的 103 行，RANGE(o_orderkey) p1 / p2 / p3 / p4，无 MAXVALUE），由 `txn_harness.py --scenarios exp07_scenarios --chapter exp07 --all` 执行；两窗口人工复现步骤在各场景 `.md` 末尾，分会话 SQL 在 `sql/exp07/t2_lock_*_session*.sql`。持锁方先调大自己的语句超时，DDL 会话设 30 s。
- 结果（`logs/exp07/t2_lock_*.md`）：

  | 场景 | T1 持锁位置 | DDL | DDL 是否等待 | 结果 |
  |---|---|---|---|---|
  | `t2_lock_truncate_same` | p2 中 100 号 | `TRUNCATE PARTITION p2` | **阻塞 5.212 s**，T1 提交（15:17:20.562）后 0.155 s 完成 | p2 清空，T1 已提交的修改也被清掉（100 号不存在） |
  | 同上，等待期间第三个会话 | — | 自动提交 `UPDATE … WHERE o_orderkey = 320`（p4） | **不阻塞**（0.008 s） | 320 号注释为 'S3 update' |
  | `t2_lock_truncate_other` | p2 | `TRUNCATE PARTITION p1` | 不等（0.115 s） | p1 清空，T1 的修改随后提交保留 |
  | `t2_lock_drop_other` | p2 | `DROP PARTITION p3` | 不等（0.094 s） | p3 删除，剩 p1 / p2 / p4 |
  | `t2_lock_add_partition` | p2 | `ADD PARTITION (p5 … LESS THAN (500))` | 不等（0.101 s） | 新增 p5 |

  锁视图：T1 持有 `TM`（ID1 = **p2 的 tablet_id** 200256，LMODE RX）、`TR`（ID2 = `事务号-{"INT":100}`，X）、`TX`；TRUNCATE 等待期间锁视图里**只有这三行**，看不到 DDL 的请求（与 P4 中离线 DDL 的观察一致）。
- 分析：DML 持有的表锁（TM，RX 意向锁）挂在**分区（tablet）**上，因此分区维护 DDL 只与"动到同一分区"的事务冲突：TRUNCATE 同一分区要等 T1 结束，操作其他分区或 ADD 新分区都不等。等待中的 DDL 不会挡住后来的、写别的分区的 DML（不像 MySQL 的元数据锁队列）。实践含义：清理历史分区不会被当前年份分区上的业务事务卡住；但要清理的分区上若有长事务，DDL 会一直等到语句超时。
- 与指导书差异：指导书没有涉及。基线 D10"DROP / TRUNCATE PARTITION 会加分区级表锁"实测成立（等待只发生在同一分区上）。

### 4.10 T2.4 分区裁剪：计划与计时
- 需求理解：同一查询（2019 年订单总额，预期 6474394098.79）在按年分区表与非分区副本上比较计划中的 `partitions(...)` 与耗时；顺带比较日期条件的四种写法。
- SQL：`sql/exp07/t2h_pruning.sql`（同时建出 T3 要用的非分区副本 `e07_orders`）；计时 `sql/exp07/timing/t772_pruning.sql`。
- 结果：
  - 计划（`logs/exp07/t2h_pruning.log`；p[4-5] 表示第 5、6 个分区即 p2019、p2020）：

    | 写法 | `e07_orders_y`（RANGE(YEAR)） | `e07_orders_yc`（RANGE COLUMNS） | `e07_orders`（非分区） |
    |---|---|---|---|
    | ① `>= '2019-01-01' AND < '2020-01-01'` | **p[4-5]**（多读 p2020） | p4 | p0（整表） |
    | ② `BETWEEN '2019-01-01' AND '2019-12-31'` | **p4** | p4 | — |
    | ③ `YEAR(o_orderdate) = 2019` | **p4** | **p[0-6]（不裁剪）** | — |
    | ④ 同①但用 `DATE '…'` 字面量 | p[4-5] | p4 | — |
    | 无条件 | p[0-6] | — | — |

    四种写法在按年分区表上的结果都是 45373 行、6474394098.79；非分区副本同样。字符串字面量与 DATE 列比较时，过滤条件显示为 `cast(o_orderdate, DATETIME(-1, -1)) >= …`，DATE 字面量则直接比较。
  - 计时（`logs/exp07/timing_summary.md` T772，服务端中位数）：A 按年表 ②写法 **29.43 ms**；B 按年表 ①写法 69.06 ms（读两个分区，2.35 倍）；C 非分区表 **163.46 ms**（5.55 倍）；D `PARTITION (p2019)` 子句 22.25 ms。
- 分析：
  - 分区裁剪把全表扫描缩小到一年的数据，耗时从 163 ms 降到 29 ms，差距与读取的数据量（1/6.6）同量级，不是"只有毫秒级"，所以没有再做 lineitem 选做。
  - RANGE(YEAR(d)) 对日期区间的裁剪是**保守**的：上界 `d < '2020-01-01'` 被换算成 `YEAR(d) <= 2020`，把 p2020 也算进来；写成闭区间（`<= '2019-12-31'`）或直接写 `YEAR(d) = 2019` 才只读 p2019。RANGE COLUMNS 正相反：日期区间裁剪精确，但 `YEAR(d) = 2019` 无法裁剪（分区键是 d 本身，函数包住列后无法映射到分区）。**分区写法要与查询写法配套**：报表若写日期区间，选 RANGE COLUMNS；若写 YEAR()，选 RANGE(YEAR())。
  - 组合分区表（4.6）中半开区间同样多读一个一级分区（p5sp2、p6sp2），原因相同。
- 与指导书差异：指导书 §1.4 只是笼统地说"查询优化器自动从查询计划中删除未引用的分区"，没有说明裁剪依赖分区表达式与查询条件的写法（附 A 第 14 条）。

### 4.11 T3.1 指导书的两条索引查询：选择度、计划、Hint 对照与计时
- 需求理解：在非分区副本 `e07_orders` 上按指导书建单列索引 `o_totalprice` 与多列索引 `(o_orderstatus, o_totalprice)`，先用选择度预测优化器会不会用它们，再看计划、用 Hint 切换、计时；补一条高选择度条件证明单列索引在合适条件下会被用上。
- SQL：`sql/exp07/t3a_index_create.sql`（选择度、统计信息、建索引、SHOW INDEX、改名）、`t3b_index_plans.sql`（计划）；计时 `sql/exp07/timing/t731～t733`（被测语句 `COUNT(o_comment)`：要读非索引列，走索引时与 `SELECT *` 一样要回表，结果只有 1 行）。
- 结果：
  - 选择度（`logs/exp07/t3a_index_create.log` ①）：`o_totalprice > 10000` **293814 行（97.94%）**；`o_orderstatus = 'O' AND o_totalprice < 10000` **3071 行（1.02%）**；补充 `o_totalprice > 400000` **308 行（0.103%）**。o_totalprice 范围 851.94～505770.15，298413 个不同值。
  - 统计信息：收集前 `DBA_TAB_STATISTICS.num_rows` 为 NULL，收集后 300000（1.043 s）；建索引 `idx_e07_totalprice` **2.312 s**、`idx_e07_more_column` **2.888 s**。
  - 计划（`logs/exp07/t3b_index_plans.log`）：

    | 查询 | 优化器自选 | 估计 EST.TIME | Hint 切换后 |
    |---|---|---|---|
    | Q1 `SELECT * … > 10000` | **TABLE FULL SCAN** | 50044 µs | `INDEX(idx_e07_totalprice)`：TABLE RANGE SCAN、`is_index_back=true`，887364 µs（17.7 倍） |
    | Q1 改为 `COUNT(*)` | TABLE RANGE SCAN idx_e07_totalprice，`is_index_back=false`（只读索引） | 7891 µs | — |
    | Q2 `SELECT * … 'O' AND < 10000` | **TABLE RANGE SCAN idx_e07_status_price**，range(O,NULL ; O,10000) | 9280 µs | `FULL`：20178 µs；只用单列索引：range(NULL ; 10000) 后回表过滤，18919 µs |
    | Q3 `SELECT * … > 400000` | **TABLE RANGE SCAN idx_e07_totalprice** | 934 µs | `FULL`：20443 µs |
    | 只按 o_totalprice 过滤却强制多列索引 | 索引全扫描（`range(MIN ; MAX)`，`filter_before_indexback[true]`） | 35551 µs | —（最左前缀用不上） |
  - 计时（`timing_summary.md`，服务端中位数，A 强制全表 / B 强制索引 / C 自选）：

    | 组 | A 全表 | B 索引 | C 自选 | 结论 |
    |---|---|---|---|---|
    | T731 `> 10000`（97.9%） | **111.64 ms** | 314.07 ms（2.81 倍） | 109.23 ms（全表） | 用索引反而慢近 3 倍 |
    | T732 `'O' AND < 10000`（1.0%） | 151.65 ms | **7.61 ms** | 5.33 ms（多列索引） | 快约 20 倍 |
    | T733 `> 400000`（0.10%） | 110.91 ms | **0.85 ms** | 0.74 ms（单列索引） | 快约 130 倍 |
- 分析：
  - 走二级索引要先在索引里找到满足条件的项，再按主键逐行回表；回表是随机访问，代价按行数线性增长。Q1 命中 97.9% 的行，回表 29 万次比顺序扫一遍整表贵得多，所以优化器选全表扫描是正确的，强制用索引实测慢 2.8 倍。同一个索引在只需要索引列（`COUNT(*)`）时又会被选中——此时不回表，扫索引比扫表读的数据少。
  - Q2 的多列索引把两个条件都变成范围键（先等值 o_orderstatus='O'，再范围 o_totalprice），只扫 3071 项、回表 3071 次；只有单列索引时要先扫 6186 项再回表过滤，估计代价翻倍。顺序很重要：只按 o_totalprice 过滤时 (o_orderstatus, o_totalprice) 用不上（最左前缀）。
  - 结论：索引是否有用取决于选择度（以及是否需要回表），不取决于"这一列常被查询"。经验上，需要回表的查询命中超过百分之几到十几时，全表扫描就会更快。
- 与指导书差异：§2.5.1 以 `o_totalprice > 10000` 作为"经常执行、因此建索引"的例子，但它命中 97.9% 的行，这个索引对该查询毫无用处（实测强制使用慢 2.8 倍）；多列索引的例子（1.0%）是合适的（附 A 第 15 条）。

### 4.12 T3.1 补充：计划缓存使"按选择度选计划"失效
- 需求理解：计时组 t733 第一次运行（15:19:57～15:20:03）时，"优化器自选"的 `o_totalprice > 400000` 中位数 86.20 ms，与全表扫描一样慢，而 EXPLAIN 显示它应走索引（约 1 ms）。追查原因并做可复现的演示。
- SQL：`sql/exp07/t3g_plan_cache.sql`（取证 + 正反两个顺序的演示 + 对策）、`t3h_plan_cache_explain.sql`（查看缓存中计划的算子）。
- 结果：
  - 取证（`logs/exp07/t3g_plan_cache.log` ①）：计划缓存里只有一条 `SELECT  COUNT(o_comment) FROM e07_orders WHERE o_totalprice > ?`（plan_id 4057），**executions 12、hit_count 11、table_scan = 1、is_bind_sensitive = 0**——t731 与 t733 的"自选"语句只差常量和注释，被参数化成同一条文本，共用了 t731 用 10000 生成的全表扫描计划（t733 首轮的审计里 C 写法 r0 就是 `is_hit_plan = 1`）。审计里这些原始记录在查询时已被淘汰（① 第一条查询为 Empty set，ENV §13 的环形队列）。
  - 演示（`t3g` ②③、`t3h`，每次先 `ALTER SYSTEM FLUSH PLAN CACHE`）：

    | 顺序 | 第一条（生成计划） | 第二条（命中缓存，`is_hit_plan = 1`） | 缓存中的计划（`GV$OB_PLAN_CACHE_PLAN_EXPLAIN`） |
    |---|---|---|---|
    | A：先 > 400000 | 63.90 ms / 7.84 ms | `> 10000` **361.59 / 313.03 ms**（t3h：619.12 ms） | PHY_TABLE_SCAN e07_orders(idx_e07_totalprice)，估计 308 行 |
    | B：先 > 10000 | 119.81 ms / 195.18 ms | `> 400000` **97.10 / 106.60 ms**（t3h：182.72 ms） | PHY_TABLE_SCAN e07_orders（全表），估计 293814 行 |
  - 对策：`/*+ USE_PLAN_CACHE(NONE) */` 每次按实际常量重新优化：`> 400000` 6.45 ms、`> 10000` 132.30 ms，两条各自得到合适的计划（plan_id 不同、`is_hit_plan = 0`）。
  - 修正：此后每个计时文件开头先清空本租户计划缓存（`gen_timing.py`），t731～t772 全部重跑，t733 的"自选"变为 0.74 ms（4.11）；第一次运行的日志被重跑覆盖，现象以 t3g / t3h 两份日志为准。
- 分析：OB 的计划缓存按"参数化后的语句文本"（常量替换为 `?`、注释去掉）共享计划，第一次执行时的常量决定了缓存哪个计划；之后同形语句不论常量选择度如何都沿用它。本例中 `is_bind_sensitive = 0`，没有触发按常量区分计划的机制（自适应游标共享）。后果是对称的：先缓存了索引计划，大范围查询就要回表 29 万次（慢 3～5 倍）；先缓存了全表计划，点查也要扫全表（慢 100 多倍）。所以 **EXPLAIN 看到的计划不一定是实际执行的计划**——EXPLAIN 现场重新优化，实际执行可能命中缓存；排查时要看 `GV$OB_SQL_AUDIT.plan_id / is_hit_plan` 与 `GV$OB_PLAN_CACHE_PLAN_EXPLAIN`。应对：对选择度差异极大的查询用不同的语句形态（例如分成两条 SQL）、加 `USE_PLAN_CACHE(NONE)`，或用 Hint / outline 固定计划。
- 与指导书差异：指导书 §2.2"当系统认为使用索引比顺序扫描更快时，就会使用索引"没有提到计划缓存；实际上"系统认为"发生在第一次硬解析时，之后同形语句沿用该计划（附 A 第 16 条）。

### 4.13 T3.2 唯一索引
- 需求理解：先用 SQL 验证某列组合在数据上真正唯一（**在建索引之前**，避免 E10 的短路），再建 UNIQUE；并演示在有重复的列组合上建 UNIQUE 失败。
- SQL：`sql/exp07/t3c_unique_err.sql`（`-f`）。两条候选业务规则：R1"一个客户一天只下一单" (o_custkey, o_orderdate)；R2"同一客户同一天由同一业务员只录一单"（防重复录入）(o_custkey, o_orderdate, o_clerk)。
- 结果（`logs/exp07/t3c_unique_err.log`）：
  - 验证：R1 的不同组合 299005 个（< 300000），**992 组重复、涉及 1987 行**，每组最多 3 单（例：客户 40 在 2016-06-11 有 541607、724965 两单，业务员不同）；R2 的不同组合 300000 个，查重的计划是真正的 HASH GROUP BY + 全表扫描，结果 Empty set。
  - `CREATE UNIQUE INDEX uk_e07_cust_date ON e07_orders (o_custkey, o_orderdate)` → **1062** Duplicate entry '40-2016-06-11' for key 'uk_e07_cust_date'，索引未建出。
  - `CREATE UNIQUE INDEX uk_e07_cust_date_clerk … (o_custkey, o_orderdate, o_clerk)` 成功，**3.854 s**。
  - 唯一索引生效：复制订单 1 的客户、日期、业务员插入新订单号 → 1062 Duplicate entry '7381-2019-01-02-Clerk#000000951'；换一个业务员 → 插入成功（随后删除，仍为 300000 行）。
  - 建好唯一索引后，同一条查重语句的计划变为扫描唯一索引 + `startup_filter([0])`（判为恒空，E10）；按 R2 三列点查走 `TABLE RANGE SCAN e07_orders(uk_e07_cust_date_clerk)`，估计 1 行。
- 分析：唯一索引一身二任：既是约束（建立时校验存量、之后拒绝重复），又是查找路径。"数据上唯一"不等于"业务上应唯一"：R2 在 30 万行上成立，但它是否应当成为规则要由业务决定；R1 在数据上就不成立，建索引必然失败，错误信息会给出第一组重复值。查重必须在建索引之前做——建好之后优化器把唯一性当作已知事实，查重查询不再真正执行。
- 与指导书差异：§2.2 只给出唯一索引的概念，没有示例；"如果一个表声明了唯一约束或者主键，则 OceanBase 自动在组成主键或唯一约束的字段上创建唯一索引"实测成立（PRIMARY 在 SHOW INDEX 中，`non_unique = 0`）。

### 4.14 T3.3 表达式索引（函数索引、生成列）与部分索引
- 需求理解：按任务卡做"无函数索引 → 全表扫描 / 有函数索引 → 索引范围扫描"对照，说明它只匹配同一表达式；试生成列写法；部分索引实测一次（基线 D6"函数索引不支持"已作废，E22 ⑤）。
- SQL：`sql/exp07/t3d_func_index.sql`；代价追查 `t3d2_func_index_cost_err.sql`（`-f` 运行，实际没有报错——当时不确定 `GATHER_INDEX_STATS` 的参数写法能否通过）；部分索引在 `t3e_index_mgmt_err.sql` ①；计时 `sql/exp07/timing/t734_year_func_index.sql`。
- 结果：
  - 建函数索引 `CREATE INDEX idx_e07_year_fn ON e07_orders ((YEAR(o_orderdate)))` 成功，**2.195 s**；`SHOW CREATE TABLE` 显示 `KEY idx_e07_year_fn (year(o_orderdate)) … LOCAL`；`SHOW INDEX` 的 Column_name 是隐藏列 **`SYS_NC25$`**，Expression 列为 `year(o_orderdate)`。
  - **自选计划没有用它**（`logs/exp07/t3d_func_index.log` ③）：`COUNT(*) … WHERE YEAR(o_orderdate) = 2019` 建索引前后都是 TABLE FULL SCAN（建后估计 45373 行、12439 µs）；`IN (2020, 2021)`、`>= 2021`、`SELECT *` 也都是全表扫描。用 Hint 强制时是 `TABLE RANGE SCAN e07_orders(idx_e07_year_fn)`，`range_cond([SYS_NC25$ = 2019])`，但**估计 113798 µs**（`t3d2`）。
  - 实测（T734，服务端中位数）：强制全表 25.84 ms，**强制函数索引 2.10 ms（快约 12 倍）**，自选 23.19 ms（全表）。
  - 追查（`logs/exp07/t3d2_func_index_cost_err.log`）：所有二级索引的 `DBA_IND_STATISTICS` 原本全为 NULL；`GATHER_INDEX_STATS` + `GATHER_TABLE_STATS(cascade => TRUE)` 后 num_rows 有值，但函数索引的估计仍是 114261 µs，自选仍为全表；`DBA_TAB_COL_STATISTICS` 中没有隐藏列 SYS_NC25$ 的统计。对照：同等规模（57949 行）的普通索引 `COUNT(*) … o_totalprice < 60000` 估计只有 1572 µs 并被选中。
  - 只匹配同一表达式（③④）：`MONTH(o_orderdate) = 3`、`YEAR(o_orderdate) + 0 = 2019`、`o_orderdate BETWEEN …` 都是全表扫描。
  - 生成列写法（⑤）：`ADD COLUMN o_year INT AS (YEAR(o_orderdate)) VIRTUAL` 0.166 s，`CREATE INDEX idx_e07_oyear (o_year)` 2.543 s；`WHERE o_year = 2019` **自选 TABLE RANGE SCAN idx_e07_oyear（估计 2272 µs）**；但 `WHERE YEAR(o_orderdate) = 2019` 即使用 Hint 指定 idx_e07_oyear 也只能整索引扫描（`range(MIN ; MAX)`）——OB 不会把表达式自动匹配到生成列。删除这个虚拟列花了 **15.575 s**（离线 DDL）。
  - 改写为对日期列本身的范围 + 普通索引（⑥）：字符串字面量、`DATE` 字面量、半开区间三种写法都是 `TABLE RANGE SCAN e07_orders(idx_e07_orderdate)`、range(2019-01-01 ; 2019-12-31 / 2020-01-01)——4.10 中字符串字面量引起的 `cast(… DATETIME)` 不妨碍索引范围扫描。
  - 部分索引（`logs/exp07/t3e_index_mgmt_err.log` ①）：`CREATE INDEX … (o_totalprice) WHERE o_orderstatus = 'O'` → **1064**。替代写法 `((CASE WHEN o_orderstatus = 'O' THEN o_totalprice END))` 能建（3.097 s），但查询 `(CASE …) < 10000` 的自选计划同样是全表扫描（3071 行）。
- 分析：
  - OB 4.2.1.7 支持函数索引：内部是一个隐藏的虚拟列 SYS_NCxx$ 加普通索引，条件中出现**完全相同的表达式**时可以按它做范围扫描，实测快 12 倍。
  - 但这个版本的代价模型对函数索引的扫描估计偏高约 9 倍于全表（114 ms 对 12 ms），实际只要 2 ms；同样结构的生成列索引估计正常并会被选中。**推测**原因是隐藏列没有列统计信息、代价按默认值估算——未查到资料证实。实践上：要么用 Hint，要么改用"生成列 + 普通索引"并在 SQL 中引用生成列，要么把 `YEAR(d) = 2019` 改写成日期区间并在日期列上建普通索引（三者都有实测）。
  - 部分索引是 PostgreSQL 的功能，OB / MySQL 都没有；用 CASE 表达式把非目标行映射为 NULL 可以得到"只含目标行"的索引，但同样受上面代价估计的影响。
- 与指导书差异：§2.2 列出的四种索引方式中，"部分索引"在 OB 中不支持（1064）；"表达式索引只有在查询时使用与创建时相同的表达式才会起作用"实测成立，但要补充"即使匹配，4.2.1.7 也可能因代价估计不选它"（附 A 第 17、18 条）。基线 D6 来自迁移服务 OMS 的文档，结论不适用于 OB 本身。

### 4.15 T3.4 / T3.5 索引管理与创建耗时；主键的删除与重建
- 需求理解：按指导书 §2.5.2 查询、重命名、删除索引；指导书的错误写法留报错；记录每个索引的创建耗时；主键的删除与重建（支持情况表要求）。
- SQL：`sql/exp07/t3a_index_create.sql` ⑤⑥、`t3e_index_mgmt_err.sql`（`-f`）、`t3f_primary_key_err.sql`（`-f`）。
- 结果：
  - 查询：`SHOW INDEX FROM e07_orders`、`information_schema.STATISTICS`（列：index_name / seq_in_index / column_name / non_unique / index_type / is_visible / expression）、`SHOW INDEX … WHERE key_name = 'idx_e07_totalprice'` 都可用；SHOW INDEX 的 Cardinality 一直为 NULL（收集统计信息后也是）。
  - 重命名：`ALTER TABLE e07_orders RENAME INDEX idx_e07_more_column TO idx_e07_status_price` **0.139 s**（在线）。
  - 删除：指导书正文的索引名 `orderscopy2_para_index` → **1091** Can't DROP …；`ALTER TABLE e07_orders DROP INDEX idx_e07_totalprice` 0.391 s；`DROP INDEX idx_e07_status_price;`（无 ON）→ **1064**；`DROP INDEX … ON e07_orders` 0.503 s；再删一次 → 1091。
  - 创建耗时（30 万行，各一次）：

    | 索引 | 耗时 |
    |---|---|
    | `idx_e07_totalprice (o_totalprice)` | 2.312 s |
    | `idx_e07_more_column (o_orderstatus, o_totalprice)` | 2.888 s |
    | `uk_e07_cust_date_clerk`（UNIQUE，三列） | 3.854 s |
    | `idx_e07_year_fn ((YEAR(o_orderdate)))` | 2.195 s |
    | `idx_e07_oyear (o_year)`（虚拟生成列） | 2.543 s |
    | `idx_e07_orderdate (o_orderdate)` | 1.772 s |
    | `idx_e07_open_price ((CASE …))` | 3.097 s |
    | 删除索引 | 0.37～0.50 s |
  - 主键（`logs/exp07/t3f_primary_key_err.log`）：`DROP PRIMARY KEY` **3.533 s**，之后按 o_orderkey 点查从 `TABLE GET`（估计 5 µs）变成 `TABLE FULL SCAN`（14837 µs），也可以插入重复订单号；有重复时 `ADD PRIMARY KEY` → **1062** Duplicated primary key；删掉重复后 `ADD PRIMARY KEY` **6.560 s**，点查恢复为 TABLE GET，整表 CRC 与金表一致。表的 tablet 也从 200254 换成了 200298（4.2）。
- 分析：建二级索引是"在线"的（不阻塞读写），耗时与行数和键长相关，30 万行 2～4 s；改名、删除只改元数据。主键不同：OB 的表按主键组织（主键就是聚集索引），删 / 加主键要按新的键重写整张表，是离线 DDL。
- 与指导书差异：§2.5.2 步骤 3 的正文（删除 orderscopy2_para_index）与语句（删除 orderscopy2_index_totalprice）不一致；§2.6.2 `drop index x;` 缺 `ON 表名`（附 A 第 19、20 条）。

### 4.16 T4.1 / T4.2 分区表上建索引：默认 LOCAL
- 需求理解：在按年分区表上不写 LOCAL / GLOBAL 建一个索引，证明默认是 LOCAL；再各建一个 LOCAL、GLOBAL 索引。
- SQL：`sql/exp07/t4a_part_index.sql`。
- 结果（`logs/exp07/t4a_part_index.log`）：
  - `CREATE INDEX idx_y_status ON e07_orders_y (o_orderstatus)`（不写关键字）5.051 s；`… idx_y_totalprice_local (o_totalprice) LOCAL` 5.950 s；`… idx_y_custkey_global (o_custkey) GLOBAL` **2.807 s**；`… idx_y_custkey_local (o_custkey) LOCAL` 5.356 s。
  - `SHOW CREATE TABLE`：`KEY idx_y_status (o_orderstatus) BLOCK_SIZE 16384 LOCAL`——**没写关键字的显示为 LOCAL**；GLOBAL 的显示为 GLOBAL。
  - `DBA_PART_INDEXES`：三个 LOCAL 索引 partitioning_type RANGE、partition_count 7、locality LOCAL、alignment NON_PREFIXED；GLOBAL 非分区索引不在此视图中。`DBA_IND_PARTITIONS`：每个 LOCAL 索引 7 个分区 p2015～p2021。
  - 收集统计信息后 `DBA_TAB_STATISTICS` 有表级与 7 个分区级行数，`information_schema.PARTITIONS.TABLE_ROWS` 也不再是 NULL（45398 … 27047）。
- 分析：LOCAL 索引按表的分区方式分区，每个分区一棵索引（7 个 tablet，4.2），所以建索引要构建 7 份，耗时约为 GLOBAL（1 个 tablet）的两倍。
- 与指导书差异：§2.4.1"没有指定 LOCAL 或者 GLOBAL 关键字，在分区表上会默认创建局部索引"实测成立。

### 4.17 T4.3 LOCAL vs GLOBAL：不带 / 带分区键的查询
- 需求理解：不带分区键的 `o_custkey = 10`（22 单）分别用 LOCAL、GLOBAL 索引（Hint 强制），比较计划与耗时；再看带分区键的查询，验证"有分区键条件时推荐 LOCAL"。演示参数客户 10：不是 3 的倍数（3 的倍数没有订单），2015:5 / 2016:5 / 2017:3 / 2018:4 / 2020:4 / 2021:1 单，2019 年没有。
- SQL：`sql/exp07/t4b_local_global_plans.sql`；计时 `sql/exp07/timing/t741_custkey_local_global.sql`、`t742_custkey_with_partkey.sql`。
- 结果：
  - 计划（`logs/exp07/t4b_local_global_plans.log`）：

    | 查询 | LOCAL idx_y_custkey_local | GLOBAL idx_y_custkey_global |
    |---|---|---|
    | `o_custkey = 10` | PX COORDINATOR → PX PARTITION ITERATOR → TABLE RANGE SCAN，`partitions(p[0-6])`（7 个索引分区各探查一次），`is_index_back=true`，估计 237 µs（自选） | **DISTRIBUTED TABLE RANGE SCAN**，`partitions(p0)`（一个索引 tablet），`is_global_index=true`，回表，估计 619 µs |
    | `o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31'` | TABLE RANGE SCAN，**`partitions(p5)`**（只探查 p2020 的索引），估计 23 µs（自选） | 仍查全局索引 22 项、回表后再按日期过滤，估计 616 µs |
    | `o_orderdate` 在 2019 年 `AND o_totalprice > 400000` | idx_y_totalprice_local，`partitions(p4)`，估计 37 行（实际 37） | — |
  - 计时（服务端中位数）：

    | 组 | LOCAL | GLOBAL | 全表 |
    |---|---|---|---|
    | T741 不带分区键（22 行） | 9.67 ms | **3.11 ms** | 84.41 ms |
    | T742 带分区键（4 行） | **0.68 ms** | 0.82 ms | 39.55 ms |
- 分析：
  - 不带分区键时，LOCAL 索引不知道客户 10 的订单在哪些年份，只能把 7 个分区的索引都查一遍，并用 PX 框架调度（每个分区一个任务），开销主要在调度；GLOBAL 索引只有一棵，一次定位到 22 项，再按主键回表到各分区——快约 3 倍。这对应指导书推荐全局索引的第二种场景"业务查询无法得到分区键的条件"。
  - 带分区键时，LOCAL 索引先被裁剪到 p2020 一个分区，只查一个小索引；GLOBAL 索引不能利用分区键，仍要取出 22 项并逐一回表再过滤。两者在这里都已是亚毫秒，差距不大，但 LOCAL 的读量与"年份数"无关、写入时也只维护本分区的索引。
  - 写入代价（指导书 §2.4 末段）：GLOBAL 索引与数据分属不同 tablet，多节点部署时每次写入都可能成为分布式事务；本实验单节点、所有 tablet 都在同一日志流，测不出这部分代价，但 4.18 的 DROP PARTITION 耗时（0.1 s → 7.9 s）体现了全局索引的维护成本。
- 与指导书差异：指导书只给出概念与推荐，没有对照实验；结论与其推荐一致。

### 4.18 T4.4 / T4.5 分区表的唯一索引与全局分区索引；加做：带全局索引的滚动窗口
- 需求理解：不含分区键的 UNIQUE 索引在 LOCAL / 不写 / GLOBAL 三种写法下的结果，解释原因；可选的全局分区索引；加做：存在 GLOBAL 索引时删除最旧年份分区，全局索引是否仍然正确。
- SQL：`sql/exp07/t4c_part_unique_err.sql`、`t4e_part_index_drop_err.sql`（均 `-f`）。
- 结果：
  - 问题的由来（`logs/exp07/t4c_part_unique_err.log` ①）：按年分区后主键是 (o_orderkey, o_orderdate)，把订单 1 以 2021-12-31 再插一次——**插入成功**，表里出现两张订单号都是 1 的订单（随后删除）。
  - `CREATE UNIQUE INDEX uk_y_orderkey ON e07_orders_y (o_orderkey) LOCAL` 与不写关键字 → 都是 **1503** A UNIQUE INDEX must include all columns in the table's partitioning function；写 **GLOBAL** → 成功（2.617 s）。再插同样的行 → **1062** Duplicate entry '1' for key 'uk_y_orderkey'。
  - 含分区键的唯一索引可以是 LOCAL：`UNIQUE (o_custkey, o_orderdate, o_clerk) LOCAL` 成功（6.526 s）。
  - 全局分区索引：`CREATE INDEX idx_y_custkey_gp … (o_custkey) GLOBAL PARTITION BY HASH (o_custkey) PARTITIONS 4` 成功（3.604 s），`DBA_PART_INDEXES` 中为 HASH / 4 / GLOBAL / PREFIXED；查客户 10 时 `partitions(p2)`（10 mod 4 = 2）；用非索引列做它的分区键 `PARTITION BY HASH (o_orderkey)` → 1503 A GLOBAL INDEX must include all columns in the table's partitioning function。
  - 滚动窗口（`logs/exp07/t4e_part_index_drop_err.log` ①）：存在 2 个 GLOBAL 索引、1 个 GLOBAL 分区索引与 4 个 LOCAL 索引时，`ALTER TABLE e07_orders_y DROP PARTITION p2015` **7.867 s**（没有全局索引时同类操作约 0.1 s，4.7）；删除后表 254602 行；客户 10 的订单经 GLOBAL、全局分区、LOCAL 索引与全表扫描查询都是 **17 单**（22 − 2015 年的 5 单）；经 GLOBAL 唯一索引查 2015 年的订单号，剩 0 个。
- 分析：LOCAL 索引的每个分区只包含本分区的数据，只能保证"分区内唯一"；唯一键不含分区键时，同一个键值可能出现在两个分区的两棵索引里，所以被拒绝（1503）。GLOBAL 索引是跨所有分区的一棵（或按自己的键分区的几棵）索引，能检查全表唯一——这是"按年分区 + 订单号全局唯一"同时成立的唯一办法，代价是写入与分区维护都要同步维护它：删除一个分区时要把该分区的数据从全局索引中逐条删除，DDL 从 0.1 s 变成 7.9 s，但结果是正确的。全局分区索引自己的分区键必须是索引列的前缀，这样按索引键查找时才能定位到索引分区。
- 与指导书差异：§2.4 推荐全局索引的第一种场景"业务上除了主键外，还有其他列的组合需要满足全局唯一性……仅能通过全局性的唯一索引来实现"实测成立；指导书没有说明 LOCAL 唯一索引必须包含分区键。

### 4.19 T4.7 删除分区表索引；收尾清理
- 需求理解：按指导书 §2.6.2 删除分区表上的索引，指导书的写法留报错；阶段末删除全部 e07_ 副本。
- SQL：`sql/exp07/t4e_part_index_drop_err.sql` ②；清理 `bash scripts/clean_copies.sh`，校验 `bash scripts/check_gold.sh`（日志 `logs/exp07/t6_cleanup_check.log`）。
- 结果：`DROP INDEX idx_y_custkey_global;` → **1064**；`DROP INDEX … ON e07_orders_y` 与 `ALTER TABLE … DROP INDEX …` 删除 7 个索引，每个 0.47～0.70 s；`ALTER TABLE … DROP INDEX idx_y_status PARTITION (p2016)`（只删 LOCAL 索引的一个分区）→ 1064；删完后 `SHOW INDEX` 只剩主键 (o_orderkey, o_orderdate)，该表的索引 tablet 0 个。收尾（`logs/exp07/t6_cleanup_check.log`，15:46）：`clean_copies.sh` 删除最后两张副本 `e07_orders`、`e07_orders_y`，之后 `--dry-run` 待删表为"（无）"；库内只剩 8 张金表，触发器 0、视图 0、非主键索引 0；test 租户 GLOBAL 变量 `transaction_isolation=READ-COMMITTED`、`autocommit=1`、`ob_query_timeout=10000000`、`ob_trx_lock_timeout=-1`、`ob_enable_plan_cache=1`，`max_partition_num=8192`（均为默认）；三个租户 `NOARCHIVELOG`；**`check_gold.sh` → PASS（47 项，15:46:52）**。本章没有修改任何参数或 GLOBAL 变量；`ALTER SYSTEM FLUSH PLAN CACHE` 只清空 test 租户的计划缓存（不是配置），统计信息只收集在 e07_ 副本上，随副本一起删除。
- 分析：LOCAL 索引的各个分区只能随索引整体删除（指导书"要删除索引只能删除整个索引"）。
- 与指导书差异：§2.6.2 的 `drop index global_index_custkey;` 缺 `ON partition_orders_0`（附 A 第 20 条）。

## 5 问题与处理
1. **计划缓存污染计时**：t733 首轮"自选"写法与全表一样慢。查审计与计划缓存后确认是参数化文本共享计划（4.12）。处理：计时文件开头一律 `ALTER SYSTEM FLUSH PLAN CACHE`，四个已跑的计时组全部重跑；现象另写 t3g / t3h 两个文件可复现地取证。首轮 t733 日志被重跑覆盖，未保留。
2. **函数索引不被自动选用**：与预探结论"会用上"不同（预探用的是小表）。处理：用 Hint 实测证明它有效且快 12 倍，再追查代价估计（t3d2），并给出生成列与日期区间改写两种可被自动选用的替代写法。原因只推测到"隐藏列无统计信息"，未查证。
3. **t3g 中 PLAN_EXPLAIN 的 JOIN 查不到行**：该虚拟表要求 WHERE 中直接给出 tenant_id / svr_ip / svr_port / plan_id。改为先取 plan_id 到用户变量（t3h）。t3g 的审计取证也因环形队列淘汰为空，以 PLAN_STAT 的计数为证。
4. **harness 只能写第 9 章目录**：为 T2.3 的并发场景给 `txn_harness.py` 增加 `--scenarios`、`--chapter` 两个可选参数（默认值不变，第 9 章行为与输出不受影响），版本号 1.1 → 1.2；另把从未使用过的会话 s3 的窗口名由"窗口3"改为"窗口4"，避免与监控窗口重名。见报告"需要决策"。
5. **分区场景计数用了 PARTITION(p3)**：DROP PARTITION 之后再引用 p3 报 1735 Unknown partition（首轮运行，日志已被重跑覆盖），改为按订单号区间计数后 4 个场景全部重跑。
6. **未留日志的探测**：15:18:06 在命令行对 e07_orders_y 执行过一次 `DBMS_STATS.GATHER_TABLE_STATS`（确认语法）；此前 t2h 的计划都在它之前、未受影响，t4a 又正式收集了一次。另在开工前对金表做过只读计数，用于选参数（o_totalprice > 400000 的 308 行、客户 10 的年份分布等），结果都已在正式日志里重算。
7. **新的数据事实**：`orders.o_comment` 全表只有一个取值 `furiously special f`（30 万行），宿主机 awk 直读原始 txt 交叉确认（`logs/exp07/a12_o_comment_awk.log`），与 p_name、p_type、l_shipinstruct、s_address 同属单值列，已记入 ENV §14。本章的 `COUNT(o_comment)` 只用来强制回表，不受影响。

## 6 小结要点【待本人改写】
- 表空间：OB 用"表 → 分区 → tablet → 日志流"组织数据，所有数据在一个数据文件里；社区版 4.2.1.7 不开放表空间语句。指导书该节大半抄自 openGauss。
- 分区键必须包含在主键 / 唯一键中（1503）；RANGE / LIST / HASH 要整型表达式（1659），日期用 YEAR() 或 COLUMNS 写法。
- 分区设计要从访问模式出发：时间维度用 Range（便于裁剪与按年清理）、按客户等高频点查用 Hash、固定枚举用 List；指导书按订单号 100 / 200 / 300 分区几乎全部数据落在一个分区。
- 分区写法要与查询写法配套：RANGE(YEAR()) 对半开日期区间多读一个分区，RANGE COLUMNS 不能裁剪 YEAR() 条件。分区裁剪使 2019 年汇总从 163 ms 降到 29 ms。
- 不要给 Range 分区加 MAXVALUE：本环境不能 REORGANIZE，加了以后再也无法追加分区。
- 分区维护 DDL 只与同一分区上的事务冲突；有 GLOBAL 索引时 DROP PARTITION 从 0.1 s 变成 7.9 s。
- 索引有没有用看选择度与是否回表：97.9% 的条件强制走索引慢 2.8 倍；1.0% / 0.1% 的条件快 20～130 倍。
- 计划缓存按参数化文本共享计划，第一次的常量决定之后的计划；EXPLAIN 不等于实际执行的计划。
- 函数索引可用但 4.2.1.7 的代价模型不爱选它；生成列 + 普通索引更可靠。部分索引不支持。
- 不带分区键的查询 GLOBAL 索引快（3.1 ms 对 9.7 ms）；带分区键时 LOCAL 索引可被裁剪；"订单号全局唯一"在按年分区表上只能靠 GLOBAL UNIQUE 索引。

## 附 A 指导书 06-2 勘误表

| # | 位置 | 原写法 | 问题 | 本章做法 | 依据 |
|---|---|---|---|---|---|
| 1 | §1.2 前 9 条 | 表空间控制磁盘布局、放到 SSD / 慢盘、配额、使用率 90% 只读、`pg_location/tablespace/tablespace_1`、配额影响性能 30%、MAXSIZE 误差 500MB | 抄自 openGauss；OB 不以表空间组织存储（同一数据文件、按 tablet 管理），与本节最后一段自相矛盾 | 取证 + tablet 映射替代实验 | `t1_tablespace_err.log`、`t4d_tablet_map.log` |
| 2 | §1.1 实验目的 | 创建多个表空间并在其上建对象、查询、删除 | 社区版 4.2.1.7 test / sys 租户 `CREATE TABLESPACE` 均 1235，`ADD DATAFILE` 1064，建表指定表空间 4354，`DBA_OB_TABLESPACES` 不存在；基线 D11"能建、是加密载体"在本环境不成立（推测社区版未提供 TDE，`tde_method = none`） | 留全部错误码 | `t1_tablespace_err.log`、`t1_tablespace_sys_err.log` |
| 3 | §1.6.1 示例 | `partition by range(o_orderkey)` 100 / 200 / 300 / MAXVALUE | 订单号取值 1～1200000 且稀疏，p1～p4 = 27 / 28 / 24 / 299921，99.97% 在兜底分区，且与业务查询无关 | 复现后改按年、按客户、按优先级分区 | `t2a_guide_example.log` |
| 4 | §1.6.1 | "此分区表分区键为 id" | 表中没有 id 列，是 o_orderkey | 更正 | 指导书建表语句 |
| 5 | §1.6.1 | `table_schema='tpc'` | 旧库名 | `DATABASE()` | `t2a_guide_example.log` |
| 6 | §1.7.3 | `select count (*) …`；`select * from partition_orders_1` | 前者在 MySQL 默认 sql_mode 下是语法错误（OB 接受）；后者把 30 万行打到屏幕 | 用 `COUNT(*)` 与按分区计数 | `t2a_guide_example.log` |
| 7 | §1.6 示例 | 主键 o_orderkey 并按 o_orderkey 分区 | 恰好没碰到"分区键必须是主键子集"；按其他列分区必须先改主键，否则 1503 | 1503 → 主键改为 (o_orderkey, o_orderdate) | `t2b_partition_err.log` |
| 8 | §1.6.1 | MAXVALUE"也包含空值" | Oracle 规则；MySQL 模式下 NULL 落在第一个分区 | 实测 | `t2c_range_year.log` 末段 |
| 9 | §1.5.3 | List Columns"支持 INT 数据、DATE 类型和 DATETIME 类型" | 不完整：CHAR 列可以做 LIST COLUMNS | 按 o_orderpriority 5 档分区 | `t2d_hash_list.log` |
| 10 | §1.3、§1.7.1 标题 | "重命名分区" | 正文无示例；`RENAME PARTITION` → 1064 | 用 `ALTER TABLE … PARTITION BY` 重建分区定义 | `t2e_partition_mgmt_err.log`、`t2g_convert_partition.log` |
| 11 | §1.7.1 | 在空表上 `DROP PARTITION p4` 再 `ADD … MAXVALUE` | 没说明有数据时 DROP 连数据一起删、区间并入下一个分区；已有 MAXVALUE 时 ADD 报 1493，且本环境 REORGANIZE 4179，加了 MAXVALUE 就无法再扩展 | 前后计数取证；正式表不设 MAXVALUE | `t2f_partition_mgmt.log`、`t2e_partition_mgmt_err.log` |
| 12 | §1.7.3 | 列出交换分区的 6 条前提，演示的却是 INSERT … SELECT | `EXCHANGE PARTITION`（含 WITHOUT VALIDATION）→ 1064 | INSERT … SELECT 或 `ALTER TABLE … PARTITION BY` | `t2e_partition_mgmt_err.log`、`t2g_convert_partition.log` |
| 13 | §2.6.1 | LOCAL 索引"有多少个分区就有多少个索引文件"，GLOBAL"只有一个索引文件" | 不是文件而是 tablet，都在同一个数据文件里；GLOBAL 索引也可以分区（4 个 tablet） | tablet 映射 | `t4d_tablet_map.log` |
| 14 | §1.4 | "查询优化器自动从查询计划中删除未引用的分区" | 裁剪效果取决于分区表达式与条件写法：RANGE(YEAR()) 对半开日期区间多读一个分区；RANGE COLUMNS 不能裁剪 YEAR() 条件 | 4 种写法 × 2 种分区计划对照 | `t2h_pruning.log`、`timing_summary.md` T772 |
| 15 | §2.5.1 | 以 `o_totalprice > 10000` 作为建单列索引的理由 | 命中 293814 行（97.9%），优化器正确地选择全表扫描，强制用索引慢 2.8 倍 | 选择度分析 + Hint 对照；补 `> 400000`（0.10%）证明索引在合适条件下被用上 | `t3b_index_plans.log`、T731 / T733 |
| 16 | §2.2 | "当系统认为使用索引比顺序扫描更快时，就会使用索引" | 只在硬解析时成立；同形语句沿用第一次常量生成的缓存计划 | 取证与演示 | `t3g_plan_cache.log`、`t3h_plan_cache_explain.log` |
| 17 | §2.2 | 部分索引"只包含满足条件表达式的元组" | `CREATE INDEX … WHERE …` → 1064（PostgreSQL 功能） | CASE 表达式索引替代 | `t3e_index_mgmt_err.log` |
| 18 | §2.2（基线 D6） | 表达式索引 | 可用（隐藏列 SYS_NCxx$），但 4.2.1.7 代价估计偏高，15% 选择度时不被自动选用（强制可快 12 倍）；D6"不支持"出自 OMS 文档，已作废 | Hint / 生成列 / 日期区间改写 | `t3d_func_index.log`、`t3d2_func_index_cost_err.log`、T734 |
| 19 | §2.5.2 步骤 3 | 正文"删除 orderscopy2_para_index 索引"，语句删的是 orderscopy2_index_totalprice | 名称不一致；按正文名称删除 → 1091 | 两种都实测 | `t3e_index_mgmt_err.log` |
| 20 | §2.6.2 | `drop index global_index_custkey; drop index local_index_totalprice;` | MySQL 模式缺 `ON 表名` → 1064 | `DROP INDEX … ON t` / `ALTER TABLE t DROP INDEX …` | `t3e_index_mgmt_err.log`、`t4e_part_index_drop_err.log` |
| 21 | §1.4 | "OceanBase 数据库的存储单位和负载均衡单位都是分区" | 4.x 中准确地说是 tablet（每个分区一个 tablet，索引分区也各是一个 tablet），复制与事务的单位是日志流 | tablet 映射 | `t4d_tablet_map.log` |

## 附 B OB 支持情况实测表（社区版 4.2.1.7，test 租户）

| 语法 | 是否支持 | 错误码 / 耗时 | 替代方案 | 证据 |
|---|---|---|---|---|
| `CREATE TABLESPACE`（test / sys） | 否 | 1235 | 无需表空间；存储参数写在表上 | `t1_tablespace_err.log`、`t1_tablespace_sys_err.log` |
| `CREATE TABLESPACE … ADD DATAFILE … FILE_BLOCK_SIZE` / openGauss 写法 | 否 | 1064 | — | 同上 |
| `CREATE TABLE … TABLESPACE x` / `ALTER TABLE … TABLESPACE x` | 否 | 4354 | — | `t1_tablespace_err.log` |
| `DROP TABLESPACE` / `DROP TABLESPACE IF EXISTS` | 否 | 1235 / 1064 | — | 同上 |
| `PARTITION BY RANGE (date_col)` | 否 | 1659 | `RANGE (YEAR(d))` 或 `RANGE COLUMNS (d)` | `t2b_partition_err.log` |
| `RANGE (YEAR(d))` 用日期字面量做边界 | 否 | 1697 | 用整数 2016、2017… | 同上 |
| 主键 / 唯一键不含分区键 | 否 | 1503 | 把分区键加入主键；全表唯一用 GLOBAL UNIQUE 索引 | `t2b_partition_err.log`、`t4c_part_unique_err.log` |
| `LIST (char_col)` / `HASH (date_col)` | 否 | 1659 | `LIST COLUMNS` / `KEY` | `t2b_partition_err.log` |
| Range / Range Columns / Hash / Key / List Columns / Range+Hash 组合 | 是 | 建表 0.1～1.7 s | — | `t2c_range_year.log`、`t2d_hash_list.log` |
| `ADD PARTITION`（无 MAXVALUE） | 是 | 0.10～0.15 s（在线） | — | `t2f_partition_mgmt.log`、`t2_lock_add_partition.md` |
| `ADD PARTITION`（已有 MAXVALUE） | 否 | 1493 | 设计时不加 MAXVALUE；或 `ALTER TABLE … PARTITION BY` 重建 | `t2e_partition_mgmt_err.log` |
| `REORGANIZE PARTITION`（拆分 / 合并） | 否 | 4179 | `ALTER TABLE … PARTITION BY` | 同上 |
| `RENAME PARTITION` | 否 | 1064 | `ALTER TABLE … PARTITION BY` | 同上 |
| `EXCHANGE PARTITION … WITH TABLE`（含 WITHOUT VALIDATION） | 否 | 1064 | `INSERT … SELECT … PARTITION (p)` + `TRUNCATE PARTITION` | 同上 |
| `REMOVE PARTITIONING` / `REBUILD PARTITION` / `ANALYZE PARTITION` | 否 | 1064 | `ALTER TABLE … PARTITION BY`；`DBMS_STATS.GATHER_TABLE_STATS` | 同上 |
| `TRUNCATE PARTITION` | 是 | 0.1 s；同一分区有活动事务时等待其结束 | — | `t2f_partition_mgmt.log`、`t2_lock_truncate_*.md` |
| `DROP PARTITION` | 是 | 0.1 s；有 GLOBAL 索引时 7.9 s | — | `t2f_partition_mgmt.log`、`t4e_part_index_drop_err.log` |
| `SELECT … PARTITION (p, …)` | 是 | — | — | `t2f_partition_mgmt.log` |
| `ALTER TABLE t PARTITION BY …`（改已有表 / 改分区规则） | 是 | 9.1 s / 7.1 s（离线，30 万行） | — | `t2g_convert_partition.log` |
| 函数索引 `CREATE INDEX i ON t ((expr))` | 是 | 2.2 s；自动选用受代价估计影响 | Hint；生成列 + 普通索引 | `t3d_func_index.log`、`t3d2_*` |
| 生成列 + 普通索引 | 是 | 加虚拟列 0.17 s，删 15.6 s（离线） | — | `t3d_func_index.log` |
| 部分索引 `CREATE INDEX … WHERE …` | 否 | 1064 | CASE 表达式索引；多列索引前导列 | `t3e_index_mgmt_err.log` |
| 分区表索引不写 LOCAL / GLOBAL | 是 | 默认 LOCAL | — | `t4a_part_index.log` |
| 不含分区键的 UNIQUE：LOCAL / 不写 / GLOBAL | 否 / 否 / 是 | 1503 / 1503 / 2.6 s | GLOBAL | `t4c_part_unique_err.log` |
| 全局分区索引 `GLOBAL PARTITION BY HASH (索引列)` | 是 | 3.6 s；分区键非索引列 → 1503 | — | `t4c_part_unique_err.log` |
| `RENAME INDEX` | 是 | 0.14 s | — | `t3a_index_create.log` |
| `DROP INDEX x;`（无 ON） | 否 | 1064 | `DROP INDEX x ON t`、`ALTER TABLE t DROP INDEX x` | `t3e_index_mgmt_err.log`、`t4e_part_index_drop_err.log` |
| 只删 LOCAL 索引的一个分区 | 否 | 1064 | 只能整体删除 | `t4e_part_index_drop_err.log` |
| `DROP PRIMARY KEY` / `ADD PRIMARY KEY` | 是 | 3.5 s / 6.6 s（离线）；有重复值时 1062 | — | `t3f_primary_key_err.log` |
| `DBMS_STATS.GATHER_TABLE_STATS / GATHER_INDEX_STATS`（MySQL 模式） | 是 | 1.0～1.8 s（30 万行） | — | `t3a_index_create.log`、`t3d2_*`、`t4a_part_index.log` |

## 附 C 截图清单
见 `evidence/SCREENSHOTS_TODO.md` 第 7 章（S7-1～S7-10）：表空间报错、tablet 映射、示例倾斜、1503 / 1659 报错链、分区管理、分区裁剪、索引选择度、计划缓存、函数索引、LOCAL / GLOBAL。全部截取已提交的日志（e07_ 副本已清理，不需要重建）。
