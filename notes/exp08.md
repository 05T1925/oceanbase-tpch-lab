# 第8章 查询优化（对应指导书 07《OceanBase 查询优化》v1.1）

> 素材来源：`sql/exp08/*.sql` → `logs/exp08/*.log`（同名）。前缀：t0 统计信息与副本、t21 执行计划、t22 视图 / WITH、t231～t238 对应指导书 2.3.1～2.3.8；`*_err.sql` 用 `run_sql.sh -f` 运行。
> 计时：`sql/exp08/timing/t8xx_*.sql`（`gen_timing.py` 生成，`run_timing.sh` 运行）→ `logs/exp08/timing/*.log / .env`，汇总 `logs/exp08/timing_summary.md`（`parse_timing.py`）。被推翻或中断的计时日志改名为 `*.superseded.log` 保留，汇总不读它们。
> 其他：`sql/exp08/t21_save_json.sh` → `logs/exp08/t21_q1_plan.json`、`t21_q2_plan.json`；`sql/exp08/t231b_run_noc.sh`（不带 `-c` 的对照运行器）→ `logs/exp08/t231b_hint_c.noc.log`。

## 1 实验目的
1. 学会用 `EXPLAIN`（BASIC / 默认 / EXTENDED / FORMAT=JSON / OUTLINE / PARTITIONS）查看 OceanBase 的执行计划，把计划中的算子对应到选择、投影、连接、分组、排序等关系代数操作，读懂 EST.ROWS、EST.TIME 与 `Outputs & filters` 段。
2. 理解统计信息对行数估计和计划选择的作用，以及计划缓存对"实际执行的是哪个计划"的影响。
3. 观察视图、WITH 临时视图与直接查询的计划，理解视图合并与公共子查询物化。
4. 对比"实现方式不同、结果相同"的 SQL（复合索引前缀、连接属性索引、小表索引、函数条件、嵌套与连接、OR 与 UNION、聚集索引、DISTINCT、UNION 与 UNION ALL、多余关系），用计划 + 实测时间解释差异，练习编写高效 SQL。

## 2 实验环境
- OceanBase CE 4.2.1.7（Docker 单机 mini 模式），业务租户 `test`，库 `tpch_2024212936`，客户端 obclient（`run_sql.sh`：`-c -vvv -t --unbuffered`）。详见 `ENV.md` §1～§4、§14，本章新事实追加在 §15。
- **统计信息**：本章第一步（T0，16:48）显式收集了 8 张金表的统计信息（4.1）。**自 P7 起金表有统计信息；第 3、4、7 章的计划是在无统计信息时取得的。** 副本在建表 / 建索引后用 `DBMS_STATS.GATHER_TABLE_STATS`（`cascade => TRUE` 带上索引）收集。
- **计划缓存**：每个计时文件开头 `ALTER SYSTEM FLUSH PLAN CACHE`（只清 test 租户）；计时汇总给出每种写法实际使用的 `plan_id` 与命中缓存次数（E23⑦）。
- 计时时宿主空闲内存 0.45～1.74 GB（`/proc/meminfo` 的 MemFree，记在各计时组 `.env` 与 `timing_summary.md` 表头），容器 CPU 空闲时约 0.8～1.9 核。内存偏紧时同一写法 5 次的波动明显（例如 T839），结论只取数量级差异。
- 所有改数据 / 改结构的操作都在 `e08_` 副本上：`e08_lineitem`（120 万行，无主键）、`e08_orders`（30 万行）两张大副本，`e08_supplier`（无主键）、`e08_customer`、`e08_nation` 三张小副本，视图 `e08_v_customer`、`e08_v_customer_building`；阶段末全部删除（4.18）。金表只读，统计信息除外（4.1）。

## 3 实验内容与要求

| 指导书 | 内容 | 本章做法 | 文件 |
|---|---|---|---|
| §2.1 | 两条指定查询的计划解读 | 先在副本上做"有无统计信息"对照，再在金表上用 6 种 EXPLAIN 看同一计划，逐个算子解释；加做：外键 / 直方图对连接估行的影响、指导书示例、DML 的计划 | t0_*、t21*、t21_save_json.sh |
| §2.2 | 视图 / WITH / 直接查询 | 按要求换成 customer；照指导书形式（SELECT * 视图）+ 带过滤的非聚合视图 + NO_MERGE 对照；加做 WITH 被引用两次（Q15） | t22、T822、T823 |
| §2.3.1 | 复合索引最左前缀 | 金表 vs 副本 + 同表 FULL / INDEX Hint；覆盖查询；INDEX_SS 跳跃扫描 | t231、t231b、T831、T832 |
| §2.3.2 | 连接属性上的索引 | 两个要求都做；DISTINCT→LIMIT 1 的陷阱；加做"只有连接条件"与"外表变大" | t232、t232b、T833～T836 |
| §2.3.3 | 小表上的索引 | 主键表 / 无主键副本 / 副本 + 二级索引；整列与点查 | t233、T837 |
| §2.3.3' | 函数对索引的影响 | 要求 (1)，并补"2019 年 3 月"四档（函数条件 / 区间改写 / 函数索引 / 生成列） | t233f、t233g、T838、T839 |
| §2.3.4 | 嵌套 vs 连接 | 要求 (2) 为主、(1) 也做；NO_UNNEST 对照；一对多语义 | t234、t234b、t234c、T8341、T8342 |
| §2.3.5 | OR 对索引的影响 | 只有一侧有索引 / 两侧都有索引 / 两侧都高选择度；USE_CONCAT、NO_EXPAND、UNION、UNION ALL | t235a、t235b、T8351、T8352 |
| §2.3.6 | 聚集运算的索引 | 要求 (1)；指导书两个单列索引 + 复合覆盖索引；HASH vs MERGE GROUP BY | t236、T8361、T8362 |
| §2.3.6' | 有无 DISTINCT | 两个要求都做；非唯一列与无主键副本对照 | t236d、T8363 |
| §2.3.7 | UNION vs UNION ALL | 两个要求都做 | t237、T8371 |
| §2.3.8 | 多余关系 | 指导书原例 + 外键 / 无外键副本 / +0 三组对照 | t238、T8381 |

- **选做取舍**：各节"二选一"的要求能做的都做了两个（2.3.2、2.3.4、2.3.6'、2.3.7）；2.3.6 只做要求 (1)（(2) 只把 AVG 的列换成 l_quantity，索引设计结论相同）；2.3.3' 指导书要求只做 (1)，(2) 只核对了 A 侧行数（1 行，数量 45）。
- **方法论**：每组对比都有 EXPLAIN（必要时 EXTENDED）+ 预热 1 + 正式 5 的服务端 / 客户端双口径中位数 + 行数与校验和；"有索引 vs 无索引"优先在同一张 `e08_lineitem` 上用 FULL / INDEX Hint 切换，再辅以指导书的"金表 vs 副本"。

## 4 实验步骤与结果

### 4.0 公共说明
- **副本**（`logs/exp08/t0_copies.log`、`t0_stats_compare.log`）：`e08_lineitem` = `LIKE lineitem` + `INSERT … SELECT`（1199969 行，16.001 s，整行 CRC 2578032286299839 = 金表）+ `ALTER TABLE … DROP PRIMARY KEY`（**21.516 s**，离线 DDL，之后 CRC 不变）；`e08_supplier` 同样去掉主键（1.341 s，CRC 4264789146345）；`e08_orders` 保留主键（CRC 643769946054224）；`e08_customer`、`e08_nation` 行数与 CRC 都与金表一致。LIKE 只复制主键、不复制外键（E14），副本上也没有 CHECK（`t238` 中核对为 0，避开 E16）。
- **堆表与索引组织表**：OB 的主键表按主键组织（数据按主键有序存放，按主键查找是 `TABLE GET`）。去掉主键后，表按隐藏的自增主键 `__pk_increment` 组织（堆表）：`EXPLAIN EXTENDED` 中 `e08_lineitem` 的 `range_key([__pk_increment])`，金表是 `range_key([l_orderkey], [l_linenumber])`；二级索引的条目是"索引列 + 隐藏主键"，回表按隐藏主键查找（`t0_copies.log`、`t231_prefix.log`）。
- **e08_lineitem 上的索引**（每个小节的 SQL 文件开头 `SHOW INDEX`，上一节的索引在本节开头删除）：2.3.1 `(l_quantity, l_tax, l_extendedprice)` → 2.3.2 `l_suppkey`、`l_partkey` → 2.3.3' `l_discount`、`l_quantity` → 2.3.5 先只留 `l_quantity`，再加 `l_discount`、`l_suppkey`、`l_partkey` → 2.3.6 留 `l_suppkey`，加 `l_extendedprice`、`(l_suppkey, l_extendedprice)`。2.3.8 用的 `e08_lineitem` 上仍有 2.3.6 的三个索引，那组查询全是全表扫描，与它们无关。120 万行上建一个索引 4.1～10.7 s，删除 0.4～0.9 s。
- **统计信息**：副本建好、每次改索引后都 `CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', '<表>', cascade => TRUE)`（120 万行 2.2～4.3 s）。
- **计时**：见第 2 节；每组 r0 硬解析生成计划，r1～r5 都命中同一个 `plan_id`（汇总表最后一列"（5/5）"）。服务端中位数为主口径，客户端口径同列于 `timing_summary.md`。
- **等价性**：每组的"r1 结果"是行数 + 校验和（`SUM(CRC32(CONCAT_WS('|', 输出列…)))`），同组等价写法逐位相同；不等价的写法（UNION ALL、去掉 DISTINCT 等）单独标注。
- **Hint 取证**：用 `EXPLAIN EXTENDED` 的 `Used Hint:` 段（只列出**被采用**的 Hint）+ 计划本身 + `Outline Data`。实测规律：①没被采用的 Hint 在该段中消失，例如 `NO_MERGE(v)`（写视图别名，不支持）、连接被化简成笛卡尔积后的 `USE_HASH`（4.4、4.8）；②写在子查询 / CTE 内部的 Hint（`NO_MERGE`、`MATERIALIZE`、`INLINE`、`NO_UNNEST`）不出现在顶层的 `Used Hint` 段，但计划与 `Outline Data` 证明它们生效了（4.4、4.5、4.12）。

### 4.1 T0 金表统计信息的现状与显式收集
- 需求理解：本章大量讨论计划与估行，而金表从未收集过统计信息；test 租户的自动收集窗口今晚 22:00 开启，会给没有统计信息的表收集——跨过 22:00 做实验，金表上的计划会中途改变。所以先记录现状，再在副本上做"有无统计信息"对照（4.2），然后显式收集 8 张金表，让全章处于同一状态。
- SQL：`sql/exp08/t0_stats_before.sql`（只读）、`t0_gather_gold_stats.sql`；收集后立即校验金表 `logs/exp08/t0_check_gold_after_stats.log`。
- 结果：
  - 收集前（16:46，`t0_stats_before.log`）：8 张金表 `DBA_TAB_STATISTICS.num_rows / last_analyzed` 全为 NULL；`DBA_TAB_COL_STATISTICS` 每列有一行但 `num_distinct` 全为 NULL；`information_schema.TABLES.TABLE_ROWS` 全为 0。维护窗口 `TUESDAY_WINDOW` 下次 **2026-11-17 22:00**、时长 14400 s，作业动作 `DBMS_STATS.GATHER_DATABASE_STATS_JOB_PROC(14400000000)`（工作日 22:00、周末 06:00 各一个窗口）；历史收集任务只有 P6 对 e07_ 副本的手动收集与审查窗口 15:53 的预探。此时金表上 2.1 两条查询的计划：① NESTED-LOOP JOIN，partsupp 估 78 行；② HASH JOIN 估 2941 行（customer 3000、nation 2）。
  - 收集（16:48:54～16:48:59，`t0_gather_gold_stats.log`）：`CALL DBMS_STATS.GATHER_TABLE_STATS('tpch_2024212936', '<表>')` 8 次，每张 0.14～0.78 s，lineitem **3.172 s**；`num_rows` 与真实行数完全一致（5 / 25 / 2000 / 30000 / 40000 / 160000 / 300000 / 1199969），`TABLE_ROWS` 随之更新，`stale_stats = NO`。
  - NDV 是近似值（与同一文件里的 `COUNT(DISTINCT)` 对照）：l_orderkey 306814（真 300000）、l_partkey / p_partkey 41146（40000）、l_suppkey 2030（2000）、l_extendedprice 223809（223734）、**l_tax 8（真 9）**、**l_discount 10（真 11）**、o_custkey 19809（19999）、o_orderdate 2392（2406）；单值列 p_name / l_shipinstruct / o_comment 均为 1。直方图（默认 `SIZE AUTO`）：l_quantity、l_discount、o_orderstatus、o_orderpriority、c_nationkey、s_nationkey 等为 FREQUENCY；l_tax 没有直方图。
  - 收集后立即 `check_gold.sh` → **PASS**（16:49:31）：统计信息不改数据与结构。阶段末再查（`t9_cleanup_check.log`，18:00）：8 张表的 `last_analyzed` 仍是 16:48:54～16:48:59，`stale_stats = NO`；`TUESDAY_WINDOW` 尚未运行（`last_start_date` NULL）。
- 分析：OB 的统计信息分表级（行数、平均行长）、列级（NDV、空值数、最小 / 最大值、直方图）与索引级三层；优化器用它们估算每个算子的输出行数与代价。收集是"采样 / 全量扫描 + 近似 NDV（HyperLogLog 类算法）"，所以 NDV 与真实值有 1%～12% 的误差，l_tax 少算了一个取值，后面 2.3.1 的估行（149997 vs 真实 133336）就来自这里（4.7）。自动收集只处理"无统计信息或已过期"的表，金表现在 `stale_stats = NO`，22:00 的任务按设计不会再改它们——本阶段结束于 22:00 之前，这一点留给后续阶段观察（见报告"需要决策"）。
- 与指导书差异：指导书全章没有提到统计信息；它的计划截图是在什么统计状态下取得的无从得知（附 A 第 1 条）。**自 P7 起金表有统计信息；第 3、4、7 章的计划是在无统计信息时取得的**（已写入 ENV §15）。

### 4.2 2.1 "有无统计信息"对照（副本 e08_customer ⋈ e08_nation）；加做：直方图让连接估行变差
- 需求理解：同一条查询②（余额 < 1000 且国家为 ALGERIA 的客户，真实 5496 个），在没有统计信息和有统计信息时，各算子的估行分别是多少、与真实值差多少；按预探结论 3，把条件拆开看：索引列（主键）范围、非索引列范围、非索引列等值、连接基数。
- SQL：`sql/exp08/t0_stats_compare.sql`；加做 `t21b_fk_cardinality.sql`。
- 结果（`logs/exp08/t0_stats_compare.log`）：

  | 条件 / 算子 | 无统计信息 EST.ROWS | 有统计信息 EST.ROWS | 真实行数 |
  |---|---|---|---|
  | ② 整条（HASH JOIN） | 2973 | **5457** | 5496 |
  | `c_acctbal < 1000`（非索引列范围） | 3001 | 5457 | 5496 |
  | `c_nationkey = 0`（非索引列等值） | 298 | 30009 | 30000 |
  | `c_custkey < 5000`（主键范围） | **5478** | **5478** | 4999 |
  | `n_name = 'ALGERIA'` | 1 | 1 | 1 |

  计划形状两次相同（nation 建哈希表、customer 探测），但收集后重新生成了计划：两次执行的审计 `plan_id` 分别为 5850、5903。收集后的列统计：c_acctbal 最小 −999.95 / 最大 9999.72、无直方图；c_nationkey NDV 1、FREQUENCY 直方图 1 个桶。
- 加做（`logs/exp08/t21b_fk_cardinality.log`）：同一条查询在**金表**上（统计信息同样新鲜）估 **219** 行（`t21_plan_reading.log`），比副本的 5457 差 25 倍。
  - 先怀疑金表多出的外键 `fk_customer_nation`：在副本上加同样的外键 → 仍是 5455；删掉 → 仍是 5455。**外键不是原因。**
  - 再比较列统计：金表 `nation.n_nationkey` 有 FREQUENCY 直方图（25 个桶），副本没有。列使用记录 `oceanbase.__all_column_usage` 显示金表 n_nationkey 的 `equality_preds = 1`（以前的章节在它上面写过等值条件），副本只有 `equijoin_preds = 2`——默认的 `SIZE AUTO` 依据列的谓词使用记录决定是否建直方图。
  - 给副本的 n_nationkey 也建直方图（`method_opt => 'FOR ALL COLUMNS SIZE 254'`）后，副本的估行立刻变成 **219**；把国家换成真实客户数为 0 的 JAPAN，估行仍是 219（无直方图时 5455）。
- 分析：
  - 无统计信息时，非索引列的条件只能用默认选择率：范围约 10%（3001 / 30010），等值约 1%（298）。有了最小 / 最大值，`c_acctbal < 1000` 按均匀分布插值：(1000 − (−999.95)) / (9999.72 − (−999.95)) × 30000 ≈ 5455，非常准；c_nationkey 的频率直方图直接给出 30000。**主键范围条件两次都是 5478**——这个数来自存储层对键区间的估算（读宏块 / 微块的元数据），不依赖统计信息，与预探结论 3 一致。所以统计信息主要影响**非索引列过滤、NDV 与连接基数**。
  - 219 是怎么来的：有两边的直方图时，连接选择率按 Σ p_c(v)·p_n(v) 计算 = 1 × 1/25；它假设"nation 上的过滤条件"与"连接列的取值"相互独立，于是认为选中的那一个国家是 25 个国家中随机的一个，只有 1/25 的客户能连上。实际上 n_name = 'ALGERIA' 选中的恰好是全部客户所在的 0 号国家（A4），条件之间高度相关。没有直方图时用 NDV 公式 1 / max(NDV_c = 1, NDV_n' = 1) = 1，反而"蒙对了"。**统计信息更细，估计反而更差**：相关列 + 独立性假设是估行误差的经典来源；同一个 `GATHER_TABLE_STATS` 在不同表上可能得到不同的直方图（取决于列的使用历史）。
  - 这里估错没有造成坏计划（小表，HASH JOIN 怎样都快），但同类误差放到大表的连接顺序上就会选错计划（4.17 的 `+0` 就是一例）。
- 与指导书差异：指导书 §2.1 只要求"查看计划、分析成本"，没有涉及统计信息；②的国家条件不过滤任何行（A4），指导书没有指出（附 A 第 2 条）。

### 4.3 2.1 执行计划的查看与分析（金表，两条指定查询）
- 需求理解：写出两条查询，用多种 EXPLAIN 视图看同一个计划，逐个算子说明对应的关系代数操作、实现方式、估行、估时与过滤条件下推的位置；JSON 另存为文件。
- SQL：`sql/exp08/t21_plan_reading.sql`；JSON：`sql/exp08/t21_save_json.sh` → `logs/exp08/t21_q1_plan.json`、`t21_q2_plan.json`（Python `json` 模块校验通过，`logs/exp08/t21_save_json.log`）。
  - ① `SELECT p.p_partkey FROM part p, partsupp ps WHERE p.p_retailprice < 920 AND ps.ps_suppkey = 5 AND p.p_partkey = ps.ps_partkey`
  - ② `SELECT c.c_name, c.c_phone FROM customer c, nation n WHERE c.c_acctbal < 1000 AND n.n_name = 'ALGERIA' AND c.c_nationkey = n.n_nationkey`
- 结果（`logs/exp08/t21_plan_reading.log`）：
  - ① **11 件**（4、1004、2004、3002、4004、5000、6004、8004、10004、12004、14004），0.103 s；真实选择度：ps_suppkey = 5 的 partsupp 80 行（/160000），零售价 < 920 的零件 209 件（/40000）。计划：

    | ID | 算子 | 名称 | EST.ROWS | EST.TIME(µs) | 关键信息 |
    |---|---|---|---|---|---|
    | 0 | NESTED-LOOP JOIN | | 79 | 9685 | `nl_params_([ps.ps_partkey(:1)])`, `use_batch=true` |
    | 1 | ├─TABLE FULL SCAN | ps | 79 | 8249 | `filter([ps.ps_suppkey = 5])`，range(MIN,MIN ; MAX,MAX) |
    | 2 | └─DISTRIBUTED TABLE GET | p | 1 | 18 | `range_cond([p.p_partkey = :1])`，`filter([p.p_retailprice < 920])` |
  - ② **5496 个**（COUNT + CRC 11826255780991，另列前 10 行）。计划：HASH JOIN（EST 219，原因见 4.2）← 1: TABLE FULL SCAN n（`filter([n.n_name = 'ALGERIA'])`，EST 1，建哈希表）、2: TABLE FULL SCAN c（`filter([c.c_acctbal < 1000])`，EST 5455，探测），`equal_conds([c.c_nationkey = n.n_nationkey])`，输出 `c_name, c_phone`。
  - 同一计划的几种视图：`EXPLAIN BASIC` 只有算子与名称（无 EST 列）；默认 `EXPLAIN` 加 EST.ROWS / EST.TIME 与 `Outputs & filters`；`EXPLAIN EXTENDED` 再加表达式地址、`Used Hint`、`Qb name trace`、`Outline Data`、`Optimization Info`（table_rows、physical_range_rows、logical_range_rows、index_back_rows、output_rows、`stats version`、`dynamic sampling level`、Plan Type LOCAL）；`EXPLAIN OUTLINE` 给出可直接作为 Hint 复用的 Outline（① 为 `LEADING(ps p) USE_NL(p) FULL(ps) FULL(p) USE_DAS(p)`）；`EXPLAIN PARTITIONS` 对非分区表与默认相同（`partitions(p0)`）；`EXPLAIN FORMAT = JSON` 是以 `CHILD_1 / CHILD_2` 嵌套的树。另：t0_copies 用的 `EXTENDED_NOADDR` 是不带地址的 EXTENDED。
  - ① 加 `DISTINCT` 后计划完全相同（DISTINCT 被消除）。
  - 指导书 §2.1 的示例（lineitem ⋈ part ⋈ orders，p_partkey = 1，38 行）：NESTED-LOOP JOIN ← [NESTED-LOOP JOIN CARTESIAN ← TABLE FULL SCAN A（`l_partkey = 1`，EST 30）、MATERIAL ← TABLE GET B]、DISTRIBUTED TABLE GET C。
  - DML 的计划（在副本上 EXPLAIN）：`UPDATE … WHERE c_custkey = 10` → UPDATE ← TABLE GET（`range[10 ; 10]`）；`DELETE … WHERE c_acctbal < -990` → DELETE ← TABLE FULL SCAN（EST 28）；`INSERT … SELECT … WHERE n_regionkey = 0` → INSERT ← SUBPLAN SCAN ← TABLE FULL SCAN（EST 5）。
- 分析：（落到算子）
  - ①：1 号算子是"选择 + 投影"σ_{ps_suppkey=5}(partsupp) → π_{ps_partkey}——partsupp 的主键是 (ps_partkey, ps_suppkey)，ps_suppkey 不是前导列，只能全表扫描再过滤（`filter`，不在 `range_cond` 里）；2 号算子按主键点查 part（TABLE GET = 主键等值），`nl_params` 把外层每行的 ps_partkey 作为参数传进来，`DISTRIBUTED` 表示通过 DAS 按批（`use_batch=true`）回查；零售价条件在取到行之后作为 filter 判断；0 号算子是连接 ⋈_{p_partkey = ps_partkey}，实现为"索引嵌套循环"（内表用主键）。EST.TIME 是累计值：9685 ≈ 8249 + 79 × 18。DISTINCT 被消除的原因：ps_suppkey 固定为 5 后 ps_partkey 在结果中唯一，与 part 按主键连接不会产生重复（加 DISTINCT 前后的 EXPLAIN 相同）。
  - ②：两个过滤条件都下推到各自的扫描算子（`filter` 出现在 1、2 号而不是 0 号），连接只做等值匹配（`equal_conds`）；小表 nation 作为建表端、customer 作为探测端，是 HASH JOIN 的标准形状。
  - 指导书示例：part 按主键等值只有 1 行，lineitem 上 l_partkey 没有索引只能全表扫描，于是先做 lineitem 与 part 的笛卡尔积（MATERIAL 把 1 行 part 物化，避免反复读），再按 l_orderkey 主键点查 orders。指导书截图中顶层是 MERGE JOIN、orders 全表扫描 30 万行；本环境有统计信息，估出 lineitem 侧只有 30 行，于是改用按主键点查 orders 的 NESTED-LOOP JOIN——同一条 SQL 的计划随统计信息变化。
- 与指导书差异：①附录 §3.5 的列名是 `COST`，4.2.1.7 输出的是 `EST.TIME(us)`（含义相同：微秒）；②指导书示例的计划与本环境不同（见上），对节点 0～5 的文字说明不能照搬（附 A 第 3、4 条）；③附录 §3.2 的 `EXPLAIN INTO table` + `DBMS_XPLAN.DISPLAY` 未测试。

### 4.4 2.2 视图 / WITH 临时视图 / 直接查询（customer）
- 需求理解：按要求选 orders 以外的表（customer）。先照指导书的形式（`SELECT *` 的视图只取一列），再按任务卡用"不带聚合、带过滤"的视图 `e08_v_customer_building`（`c_mktsegment = 'BUILDING'`），外层再加 `c_acctbal > 9000`，看视图合并；用 NO_MERGE 阻止合并作对照。
- SQL：`sql/exp08/t22_view_with.sql`；计时 `sql/exp08/timing/t822_view_with.sql`。
- 结果（`logs/exp08/t22_view_with.log`）：
  - 指导书形式：视图、WITH、直接查询三条计划完全相同——`TABLE FULL SCAN customer`，EST 30000、1165 µs。
  - 带过滤的视图：三种写法结果都是 **520 行**、CRC 1127832902896；计划都是单个 `TABLE FULL SCAN customer`（EST 556），两个条件合在同一个 filter 里；`EXPLAIN OUTLINE` 中有 `MERGE(@"SEL$2F8A4177" > "SEL$1")`（视图合并改写）。
  - NO_MERGE 的写法：`/*+ NO_MERGE(v) */`（写视图别名）**不被识别**——`Used Hint` 段为空，计划仍是合并后的单表扫描；`/*+ NO_MERGE(@"SEL$2") */`（写查询块名）被识别，计划变为 `SUBPLAN SCAN e08_v_customer_building ← TABLE FULL SCAN customer`；写在派生表 / CTE 内部的 `/*+ NO_MERGE */` 同样得到 SUBPLAN SCAN；CTE 内部写 `/*+ MATERIALIZE */` 得到 `TEMP TABLE TRANSFORMATION / TEMP TABLE INSERT / TEMP TABLE ACCESS`。不合并时外层条件 `c_acctbal > 9000` 仍被推进视图内部的扫描（Outline 中的 `PRED_DEDUCE`）。
  - 计时（T822，服务端中位数）：视图 2.21 ms、视图 + NO_MERGE 2.44 ms、WITH 2.23 ms、直接查询 2.07 ms、WITH + MATERIALIZE 2.30 ms——差别在 0.4 ms 以内，与噪声同量级。
- 分析：视图与 WITH 在 OB 中都是"查询块"，优化器先做改写：能合并的视图（不含聚合、DISTINCT、LIMIT 等）直接展开进外层查询，于是与直接查询完全一样；不能合并时以 SUBPLAN SCAN 出现，但过滤条件照样下推，所以 3 万行的表上看不出差别。聚合视图本来就不能合并（预探结论 5），这正是任务卡要求用非聚合视图的原因。
- 与指导书差异：指导书的结论"三个执行计划相同、执行时间相似"成立，但它用 `SELECT *` 视图只查一列，看不出视图合并做了什么；本章补了带过滤的视图与 NO_MERGE 对照。NO_MERGE 必须写查询块名（附 A 第 5 条）。

### 4.5 2.2 加做：WITH 被引用两次——自动物化
- 需求理解：WITH 子句被引用两次时（TPC-H Q15：2019 年第 1 季度营收最高的供应商），优化器是否把它物化一次复用；对照 INLINE Hint 与"把同一个子查询写两遍"。
- SQL：`sql/exp08/t22_view_with.sql` ③；计时 `sql/exp08/timing/t823_with_twice.sql`。
- 结果：三种写法都返回供应商 **987**、营收 1585640.9814。计划：WITH → `TEMP TABLE TRANSFORMATION`（lineitem 全表扫描 + HASH GROUP BY 一次，写入临时表 rev，再由两个 `TEMP TABLE ACCESS` 读取）；WITH + `INLINE` → 两棵相同的子树（两次全表扫描 + 两次 HASH GROUP BY）；**写两遍的派生表也被自动物化**（`TEMP TABLE INSERT TEMP1`，`VIEW1(TEMP1)` 与 `VIEW2(TEMP1)` 共享）。计时（T823）：自动物化 **330.91 ms**、INLINE **640.30 ms**（1.93 倍）、写两遍 308.64 ms。
- 分析：OB 会识别相同的子查询（公共子表达式）并物化一次；强制内联后同样的扫描与分组做了两遍，耗时几乎翻倍。另：lineitem 上 `l_shipdate >= '2019-01-01' AND < '2019-04-01'` 估 310973 行，真实 44989 行——字符串字面量与 DATE 列比较时列统计用不上（4.11 详述）。
- 与指导书差异：指导书没有涉及；E13"CTE 引用两次物化"再次确认，并补充"手写两遍也会被物化"。

### 4.6 方法论：Hint 是否生效；带 / 不带 obclient `-c`
- 需求理解：任务卡要求用 `Used Hint:` 段证明 Hint 被识别，并做一次"带 / 不带 -c"对照（obclient 默认会不会把注释和 Hint 去掉）。
- SQL：`sql/exp08/t231b_hint_c.sql`，分别用 `run_sql.sh`（带 -c）与 `sql/exp08/t231b_run_noc.sh`（参数相同、去掉 -c）运行；obclient 的选项说明 `logs/exp08/t231b_obclient_comments.log`。
- 结果：
  - 本章用到的 Hint 都被识别并改变了计划：`FULL`、`INDEX`、`INDEX_SS`、`USE_NL`、`USE_HASH`、`LEADING`、`USE_CONCAT`、`NO_EXPAND`、`NO_MERGE(@qb)`、`USE_HASH_AGGREGATION`、`NO_USE_HASH_AGGREGATION`（`Used Hint` 段中逐一出现）；`MATERIALIZE`、`INLINE`、`NO_UNNEST` 写在子查询内部，计划与 Outline 证明生效。没被采用的：`NO_MERGE(v)`、笛卡尔积上的 `USE_HASH`。
  - 带 / 不带 -c 的两份日志（`logs/exp08/t231b_hint_c.log`、`t231b_hint_c.noc.log`）**完全一致**：两条 Hint 都出现在 `Used Hint` 段、计划随 Hint 改变；审计 `query_sql` 中 Hint 文本与普通注释 `/* t231b plain comment */` 都在；不带 -c 那次两条语句 `is_hit_plan = 1`、`plan_id` 与带 -c 的相同（6574、6575）——服务端收到的文本一模一样。`obclient --help` 写着"默认 --skip-comments"，`--print-defaults` 为空、容器内无 my.cnf。
- 分析：本环境的 obclient（10.4.18-MariaDB 内核）在管道输入时并不去掉语句内的注释，所以 `-c` 有没有都一样；保留 `-c` 没有坏处。只测了 `run_sql.sh` 的管道方式，交互式输入未测。
- 与指导书差异：总体规划 §5 中 06-1 的条目"MySQL 客户端默认剥注释 → obclient 加 -c"在本客户端（管道输入）上不成立（附 A 第 6 条）。

### 4.7 2.3.1 复合索引的最左前缀（lineitem）
- 需求理解：在 `e08_lineitem`（= 指导书 lineitem_new，无主键）上建 `(l_quantity, l_tax, l_extendedprice)`；(1) 前缀条件 `l_quantity = 24`（24333 行，2.0%），(2) 非前缀条件 `l_tax = 0.02`（133336 行，11.1%），分别与无索引的金表比较。控制变量：同一张 e08_lineitem 上用 FULL / INDEX Hint 切换；`SELECT *` 的结果太大，计时与等价性都用"行数 + 整行 CRC"（同样读全部列，计划与 `SELECT *` 相同，已 EXPLAIN 核对）；另做只取索引列的覆盖查询。
- SQL：`sql/exp08/t231_prefix.sql`；计时 `sql/exp08/timing/t831_qty_prefix.sql`、`t832_tax_nonprefix.sql`。
- 结果（`logs/exp08/t231_prefix.log`）：建索引 **8.833 s**；三种访问的结果相同（l_quantity = 24：24333 行、CRC 52594066829299；l_tax = 0.02：133336 行、CRC 285656126157665）。

  | 查询 | 优化器自选（e08_lineitem） | 强制 INDEX | 其他 |
  |---|---|---|---|
  | (1) `SELECT *` | **TABLE FULL SCAN**，EST 57691 µs | TABLE RANGE SCAN，`range(24,MIN,MIN,MIN ; 24,MAX,MAX,MAX)`，`is_index_back=true`，EST 89478 µs | 金表：TABLE FULL SCAN |
  | (1) 覆盖（`COUNT(*), SUM(l_tax), SUM(l_extendedprice)`） | **TABLE RANGE SCAN**（`is_index_back=false`），EST 1451 µs | — | FULL：53466 µs |
  | (2) `SELECT *` | TABLE FULL SCAN（估 149997 行） | **TABLE FULL SCAN e08_lineitem(idx)**——索引全扫描 `range(MIN… ; MAX…)` + `filter_before_indexback[true]` + 回表，EST 610807 µs | `INDEX_SS`：**TABLE SKIP SCAN**，`prefix_columns_cnt = 1, skip_scan_range(0.02,MIN,MIN ; 0.02,MAX,MAX)`，EST 671258 µs |
  | (2) 覆盖（`COUNT(*), SUM(l_extendedprice)`） | TABLE FULL SCAN，EST 57143 µs | 索引全扫描，EST 88638 µs | `INDEX_SS`：EST 6770 µs |

  计时（服务端中位数）：

  | 组 | 金表全表 | 副本 FULL | 副本强制索引 | 副本自选 | 覆盖 FULL | 覆盖走索引 |
  |---|---|---|---|---|---|---|
  | T831 `l_quantity = 24` | 171.06 | 169.99 | **888.59**（5.2 倍） | 163.49（全表） | 79.83 | **2.98**（自选，27 倍） |
  | T832 `l_tax = 0.02` | 295.95 | 283.41 | **4332.05**（索引全扫描 + 回表，15 倍）；跳跃扫描 4454.05 | 289.50（全表） | 123.23 | 索引全扫描 **32.88**；跳跃扫描 85.36 |

  另：`_optimizer_skip_scan_enabled = False`（租户参数，`logs/exp08/t9_cleanup_check.log`），跳跃扫描只能靠 Hint。
- 分析：
  - 最左前缀：索引按 (l_quantity, l_tax, l_extendedprice) 排序，只有给出前导列 l_quantity 的条件才能定位成一段连续区间（range）；只给 l_tax 时，满足条件的项散落在 50 个 l_quantity 分组里，只能扫整个索引后过滤，或用跳跃扫描（按前导列的 50 个取值各跳一次）。
  - 回表代价决定索引是否值得用：`SELECT *` 要读索引里没有的 13 列，每命中一项就按隐藏主键随机回表一次。2% 的 24333 次回表已经比顺序扫完 120 万行慢 5 倍，11% 的 13 万次回表慢 15 倍——**优化器两次都选全表扫描是对的**。只取索引列时不回表：前缀条件读 2.4 万项、27 倍加速；非前缀条件扫完整个（比表窄得多的）索引也比扫表快 3.7 倍，但优化器估它 88638 µs、高于全表 57143 µs，没有选中——这是代价模型对"索引全扫描"估得偏高的一例。
  - 估行 149997 = 1199969 / 8：l_tax 的 NDV 被统计成 8（真 9）且没有直方图，按均匀分布估算，偏高 12%（4.1）。
- 与指导书差异：指导书分析"查询时间：不使用索引 > 不含最左前缀的索引 > 最左前缀索引"**复现不出来**：`SELECT *` 时优化器根本不用这个索引；强制用前缀索引慢 5.2 倍、用非前缀索引慢 15 倍；只有覆盖查询才快（附 A 第 7 条）。指导书称 lineitem_new"没有主键，没有索引，没有约束"——DROP PRIMARY KEY 后 NOT NULL 约束仍在，表按隐藏主键组织（附 A 第 8 条）。

### 4.8 2.3.2 在连接属性上建索引
- 需求理解：两个要求都做：(1) `l_suppkey = 10` → 供应商电话（591 条明细）；(2) `l_partkey = 928` → 零件名（24 条；p_name 单值，A1）。e08_lineitem 上按指导书建 `l_suppkey`（6.929 s）、`l_partkey`（4.146 s）两个索引；金表这两列无索引（E2），对照干净。加做：①只有连接条件（按供应商名找）——索引真正用于"连接"；②外表变大（日本的 80 家供应商）。
- SQL：`sql/exp08/t232_join_index.sql`、`t232b_distinct_limit.sql`；计时 `sql/exp08/timing/t833_join_suppkey.sql`～`t836_join_partkey.sql`。
- 结果：
  - 指导书的两条语句都只返回 1 行（`10, 34-852-489-8585`；`928, almond antique aquamarine azure beige`），金表与副本相同。**计划里的 DISTINCT 变成了 LIMIT 1**：`l_suppkey = 10` 经等值传递得到 `s_suppkey = 10`，两列都是常量，结果至多 1 行（Outline 中的 `REPLACE_CONST`）。金表计划 = LIMIT ← NESTED-LOOP JOIN CARTESIAN（TABLE GET supplier、TABLE FULL SCAN lineitem EST 592），全表扫描找到第一条匹配就停；副本计划 = LIMIT ← 笛卡尔积（TABLE RANGE SCAN e08_lineitem(idx_e08_l_suppkey)、MATERIAL ← TABLE GET supplier）。`USE_HASH` 在这里不会被采用（没有连接条件，`Used Hint` 中没有它）。
  - 第一条匹配的位置（`t232b`）：l_suppkey = 10 在第 **1437** 行（前面只有 1436 行，0.12%），l_partkey = 928 在第 82217 行（6.9%）。
  - 计时（服务端中位数，T833 / T836）：

    | | 金表（DISTINCT 原句） | 副本走索引 | 副本强制 FULL | 金表去掉 DISTINCT（读完全表） | 副本去掉 DISTINCT |
    |---|---|---|---|---|---|
    | l_suppkey = 10 | **0.48** | 0.26 | 1.36 | **37.41** | 0.59（63 倍） |
    | l_partkey = 928 | 10.81 | 0.37 | 10.96 | 59.64 | 0.36（166 倍） |
  - 加做①（T834，按 `s_name = 'Supplier#000000010'` 连接，结果 1 行）：金表 HASH JOIN + 全表扫描 **157.87 ms**；副本自选 **NESTED-LOOP JOIN**，内表 `DISTRIBUTED TABLE RANGE SCAN l(idx_e08_l_suppkey)`、`nl_params_([s.s_suppkey(:1)])`，上面是 MERGE DISTINCT，**2.03 ms**（78 倍）；副本强制 `USE_HASH + FULL` 148.14 ms。
  - 加做②（T835，日本 80 家供应商的明细 53831 行汇总）：副本自选 HASH JOIN + 全表扫描 **153.50 ms**；强制 NL + 连接键索引（逐家查索引、再回表取 l_extendedprice）**1179.45 ms**（慢 7.7 倍）；金表 149.17 ms。
- 分析：连接属性上的索引让"嵌套循环 + 按连接键查索引"成为可能：外表只有一两行、每行在内表匹配几百行时，几毫秒就能完成，比扫 120 万行快两个数量级（加做①）。但外表变大、匹配行数达到几万时，回表的随机读超过一次顺序扫描，HASH JOIN 更快，优化器也正确地选了 HASH JOIN（加做②）。指导书原句的问题在于 DISTINCT 被化简成 LIMIT 1，而 supplier 10 的第一条明细恰好在表头，金表的"全表扫描"只读了 0.12% 就结束，于是两者都不到 1 ms，看不出索引的作用；去掉 DISTINCT（要读出全部 591 行）后差距才显现。
- 与指导书差异：①要求(1)的说明文字"l_suppkey=10，列举在 orders 中找到的此订单的订单总价"与语句（supplier、s_phone）不符；要求(2)"此邻小区对应的主小区"是 TD-LTE 遗留（总体规划已列）；②p_name 全表单值，要求(2)的结果无区分度；③"查询结果一致，但不使用索引的查询时间 > 使用索引的查询时间"——对原句只差零点几毫秒，原因是 DISTINCT → LIMIT 1 与第一条匹配的位置（附 A 第 9、10 条）。

### 4.9 2.3.3 索引对小表查询的作用（supplier，2000 行）
- 需求理解：supplier（主键表）vs e08_supplier（去掉主键的堆表）vs e08_supplier + `s_suppkey` 二级索引（Hint 强制）；查询分指导书原句"取整列 s_suppkey"与"按 s_suppkey 点查电话"两类。
- SQL：`sql/exp08/t233_small_table.sql`；计时 `sql/exp08/timing/t837_small_table.sql`。
- 结果（`logs/exp08/t233_small_table.log`）：
  - 计划：取整列——supplier `TABLE FULL SCAN`（range_key 为主键 s_suppkey，EST 78 µs）、e08_supplier `TABLE FULL SCAN`（range_key 为 `__pk_increment`，78 µs）；建索引后 e08_supplier 自选**扫描索引**（`TABLE FULL SCAN e08_supplier(idx_e08_s_suppkey)`，72 µs，索引比表窄）。点查——supplier `TABLE GET`（`range[1002 ; 1002]`，5 µs）；e08_supplier 无索引时全表扫描（107 µs），有索引时 TABLE RANGE SCAN（8 µs）。对主键表加 `FULL(supplier)`，点查**仍是 TABLE GET**（`Used Hint` 中有 FULL）——主键表的"全表"就是主键这棵树，FULL 不妨碍按主键定位。
  - 两张表各占约 74 KB 数据（`data_size` 75116 / 75495 B），只用 1 个 2 MB 宏块。
  - 计时（T837，服务端中位数，ms）：取整列 主键表 0.27 / 堆表全表 0.28 / 堆表走索引 0.49；点查 主键表 GET **0.16** / 堆表全表 0.35 / 堆表走索引 0.21。客户端口径全部显示为 0.000～0.001 s。
- 分析：2000 行的表全扫一遍只要 0.3 ms，与一次网络往返相当，有没有索引对单条查询几乎没有影响；取整列时多走一层索引反而略慢。OB 的主键表本身就按主键组织（相当于聚簇索引），"给主键列再建索引"没有意义；小表的主键仍然重要，但价值在于约束和 TABLE GET 点查，而不是"加速扫描"。
- 与指导书差异：①"在 supplier 上新建查询…并没有用到索引"——主键表的 TABLE FULL SCAN 扫的就是主键索引本身，不存在"没用到主键索引"；②步骤 3"强制使用索引访问 supplier"没有给出 Hint；③结论"小表使用索引开销会增大很多，不建立索引反而查询会更快"言过其实：实测差别在 0.1～0.2 ms，点查时索引仍略快（附 A 第 11、12 条）。

### 4.10 2.3.3' 查询条件中的函数：指导书要求 (1)
- 需求理解：与"价格 16473.51、折扣 0.04"的明细数量差在 20 以内的明细的订单 key；`ABS(A.qty − B.qty) < 20` vs 改写成 `B.qty > A.qty − 20 AND B.qty < A.qty + 20`。指导书的索引：`l_discount`、`l_quantity`（5.294 s / 5.559 s）。
- SQL：`sql/exp08/t233f_function.sql` Part 1；计时 `sql/exp08/timing/t838_func_guide.sql`（DISTINCT 结果包成行数 + 和）。
- 结果：A 侧 1 行（订单 1 第 1 行，数量 17）；B 侧数量 1～36 共 **863635 行（72.0%）**；要求 (2) 的 A 侧也是 1 行（订单 5 第 1 行，数量 45，B 侧 26～50 约占一半）。两种写法结果都是 **283099 个订单**（和 169870274796）。计划：两种写法都是 HASH DISTINCT ← NESTED-LOOP JOIN（外层 B 全表扫描，内层 MATERIAL ← A 全表扫描，A 也没有用 l_discount 索引）；估行一个 194960、一个 21663（真实连接结果 863635 行）。强制 B 侧走 idx_e08_l_quantity：内层变为 `DISTRIBUTED TABLE RANGE SCAN B(idx_e08_l_quantity)`，EST 1.1 s。计时（T838）：函数写法 **1526.08 ms**、改写 **1304.55 ms**、改写 + 强制索引 **17097.83 ms**（慢 13 倍）。
- 分析：把运算从列上移走是对的（函数包住列时，该列上的索引无法形成范围），但这里 B 侧有 72% 的行满足条件，用索引就要回表 86 万次；无论写不写函数，正确的计划都是全表扫描。两种写法的 15% 差别来自每行多算一次 ABS 与不同的连接估行，与索引无关。
- 与指导书差异：指导书"第二个执行计划使用了 l_quantity 上的索引，从而查询效率更高"**复现不出来**：两种写法都不用索引，强制使用慢 13 倍；原因是选择度 72%（附 A 第 13 条）。

### 4.11 2.3.3' 补充：高选择度条件的四档对照（2019 年 3 月的订单）
- 需求理解：选一个真正适合索引的条件——e08_orders 中 2019 年 3 月的订单（3824 行，1.27%），统计 `COUNT(*), SUM(o_totalprice)`（需要回表读 o_totalprice）。四档：①函数条件 `YEAR() = 2019 AND MONTH() = 3`；②改写成日期区间；③函数索引；④生成列 + 普通索引。每加一个索引都重新收集统计信息并看计划。
- SQL：`sql/exp08/t233f_function.sql` Part 2、`t233g_func_extra_err.sql`（`-f`，多表达式函数索引与估行来源）；计时 `sql/exp08/timing/t839_func_four_tiers.sql`。
- 结果：
  - 计划随索引的变化（`t233f_function.log`）：

    | 阶段 | ①函数条件（自选） | ②日期区间（自选） |
    |---|---|---|
    | 只有主键 | 全表扫描，估 15 行 | 全表扫描，估 **142551 行** |
    | + `idx_e08_o_orderdate`（1.625 s） | **索引全扫描** `e08_orders(idx_e08_o_orderdate)` + 回表，估 **8 行** | **TABLE RANGE SCAN** idx_e08_o_orderdate，估 3824 行 |
    | + 函数索引 `((YEAR(o_orderdate)))`（1.742 s） | 全表扫描，估 227 行；强制函数索引：`range_cond([SYS_NC25$ = 2019])` + 回表后按 MONTH 过滤，EST 119897 µs（全表 26634） | 同上 |
    | + 生成列 `o_year`、`o_month`（ADD COLUMN 0.120 s）+ 索引（2.340 s） | 仍全表扫描（不会自动匹配到生成列） | `o_year = 2019 AND o_month = 3` → TABLE RANGE SCAN idx_e08_o_ym_gen，`range_cond` 两列，估 3824 行 |
  - 多表达式函数索引 `((YEAR(o_orderdate)), (MONTH(o_orderdate)))` 能建（2.645 s，复用隐藏列 SYS_NC25$，新增 SYS_NC28$），但强制使用时 `range_cond` 只有 `SYS_NC25$ = 2019`，`MONTH(o_orderdate) = 3` 仍是回表后的过滤（`filter_before_indexback[false]`）——第二个表达式没有被匹配（`t233g`）。
  - 估行的来源（`t233g`）：日期区间写成字符串字面量时过滤条件是 `cast(o_orderdate, DATETIME) >= …`，列统计用不上：e08_orders 估 142551、金表估 71276；写成 `DATE '2019-03-01'` 后分别为 7734、**3867**（真实 3824）。函数条件用默认选择率：只按年 3000、只按月 3000、年 + 月 8（真实 45373 / 27039 / 3824）。
  - 结果：所有写法都是 3824 行、543022391.10。
  - 计时（T839，服务端中位数，ms）：①函数自选 169.05 / 强制全表 166.37 / 强制日期索引（索引全扫描 + 回表）103.88；②区间（字符串字面量）74.62 / 区间（DATE 字面量）27.93；③函数索引 (YEAR) **208.84**、(YEAR, MONTH) **401.27**；④生成列 **20.42**。这一组 5 次之间波动很大（宿主空闲内存 0.6～0.7 GB；例如区间 DATE 字面量 25～92 ms），17:19 的第一次运行同样波动，已改名为 `t839_func_four_tiers.20261117_172002.superseded.log` 保留；两次的排序一致，字符串与 DATE 字面量两档在第一次运行中几乎相同（64.59 / 64.94 ms），其差别属于噪声。
- 分析：
  - 函数包住列（①）时，日期列上的普通索引无法形成范围；优化器又把这个条件估成 8 行，于是选了"扫整个索引再回表"，实测比全表还快一些只是因为真实行数少。
  - 改写成区间（②）后走索引范围扫描，只读 1.3% 的索引项并回表 3824 次，比全表快 2～6 倍，**不增加任何写成本**，是首选。DATE 字面量还让估行接近真实值。
  - 函数索引（③）只匹配完全相同的表达式：这里只有 YEAR 能用作范围键，要先取出 2019 年的 45373 项并逐一回表、再按月份过滤，比全表扫描还慢；优化器不选它是对的（与 P6 的 T734 不同：那里只做 COUNT(*)、不需要回表，函数索引快 12 倍）。多表达式的函数索引也只用上了第一个表达式。
  - 生成列（④）最快，且优化器会自动选用，但要改表结构，并且查询必须改为引用生成列名（OB 不会把 `YEAR(d)` 自动匹配到 `o_year`）。
- 与指导书差异：指导书附录 §3.6 第 22 条（把运算移到等号右边）在本例成立；但它的 2.3.3' 示例选错了条件（4.10）。

### 4.12 2.3.4 嵌套查询 vs 连接查询
- 需求理解：要求 (2) 客户 10 的订单总价（22 单）为主，要求 (1) 供应商 1002 的零件（80 件）也做；看优化器是否把 IN 子查询展开成连接、计划是否一致；用 `NO_UNNEST` 阻止展开作对照；讨论一对多时连接写法要 DISTINCT。演示参数：客户 10 不是 3 的倍数（有订单）；一对多选"有大额订单（> 350000）的客户"（2387 单、2224 个客户——阈值用只读计数挑选：> 400000 时 308 单各属不同客户，看不出重复）。
- SQL：`sql/exp08/t234_nested_join.sql`、`t234b_wrapped_plans.sql`（计时用的包装写法的计划）、`t234c_cached_plans.sql`（计划缓存中实际执行的计划）；计时 `sql/exp08/timing/t8341_nested_join.sql`、`t8342_in_join_order.sql`。
- 结果（`logs/exp08/t234_nested_join.log`）：
  - (2) IN / JOIN / EXISTS 三种写法都是 22 单、合计 3432264.57，**计划完全相同**：NESTED-LOOP JOIN CARTESIAN ← orders 全表扫描（条件经等值传递变成 `o_custkey = 10`，估 16 行）、MATERIAL ← TABLE GET customer。IN 写法的 Outline：`UNNEST(@"SEL$2")`、`SEMI_TO_INNER`、`PRED_DEDUCE`、`MERGE`——子查询先被提升为半连接，因 c_custkey 唯一再变成普通连接。子查询内写 `/*+ NO_UNNEST */` 后变成 **SUBPLAN FILTER**（orders 30 万行逐行执行一次子查询，EST 1.23 s）。子查询条件换成客户名（不能传递成常量）时，IN 与 JOIN 同为 HASH JOIN。
  - (1) IN / JOIN 都是 80 行（`COUNT(DISTINCT p_name) = 1`），计划相同：NESTED-LOOP JOIN ← partsupp 全表扫描（`ps_suppkey = 1002`）、DISTRIBUTED TABLE GET part。
  - 一对多：IN 2224 行（HASH SEMI JOIN），JOIN **2387 行**（多出 163 行：有的客户不止一张大额订单），JOIN + DISTINCT 2224 行（HASH DISTINCT ← HASH JOIN）。`o_totalprice > 350000` 估 92552 行（真实 2387，o_totalprice 无直方图，按最小 / 最大值均匀插值）。
  - 计时（T8341，服务端中位数，ms）：(2) IN 9.44 / JOIN 11.07 / EXISTS 15.90 / **NO_UNNEST 586.15**（约 60 倍）；一对多 IN 55.63 / JOIN + DISTINCT 44.95。(1) 在 T8341 中 IN **72.97**、JOIN 7.31——差 10 倍，但包装后的计划相同（`t234b`），计划缓存里实际执行的两个计划也逐行相同（`t234c`：plan 7433 与 7435 都是 SCALAR GROUP BY ← NL JOIN ← partsupp 扫描 / part 点查，平均 73728 µs vs 7516 µs）。复核（T8342）：去掉 NO_UNNEST、先 JOIN 后 IN、各重复一次——JOIN 5.37 / 4.29 ms，IN 3.77 / 6.48 ms，**没有差别**。T8341 中 IN 紧跟在 0.59 s 的 SUBPLAN FILTER（扫 orders）之后执行，推测是缓存被挤占造成的顺序效应，以 T8342 为准。
- 分析：OB 会把不相关的 IN / EXISTS 子查询提升（unnest）为半连接，能证明唯一时再化为普通连接，所以"嵌套"与"连接"两种写法最终是同一个计划、同样快。真正慢的是不能（或不允许）提升的情形：SUBPLAN FILTER 对外表逐行执行子查询，这里慢 60 倍；第 1 章的 CASE 中相关子查询 63.5 s vs 改写后 0.038 s（E4，`logs/exp01/01b_c7_correlated_variant.log`）是同一现象。语义上，子查询在"多"的一侧时，IN 天然去重（半连接），改成连接要加 DISTINCT，否则会多出 163 行。
- 与指导书差异：指导书"一般在使用多表查询的时候应该避免使用嵌套查询"对 OB 的不相关子查询不成立（会被自动展开）；它也提到"有时两种情况性能相同"，本例就是如此。要求(1)查零件名，p_name 单值（A1）（附 A 第 14 条）。

### 4.13 2.3.5 where 条件中 OR 对索引的影响
- 需求理解：指导书：只在 l_quantity 上建索引，`l_tax = 0.06 AND (l_quantity = 36 OR l_discount = 0.09)`（预期 14791 行）vs 两条 SELECT 的 UNION。三方对照：优化器自选 / `USE_CONCAT`（强制 OR 展开）/ `NO_EXPAND`（禁止展开），再加手写 UNION 与 UNION ALL。第二组给 l_discount 也建索引；加做两侧都高选择度的 OR。
- SQL：`sql/exp08/t235a_or_one_index.sql`、`t235b_or_two_indexes.sql`；计时 `sql/exp08/timing/t8351_or_one_index.sql`、`t8352_or_two_indexes.sql`。
- 结果：
  - 选择度（`t235a`）：l_tax = 0.06 134075 行；l_quantity = 36 24286（2.0%）；l_discount = 0.09 109570（9.1%）；两支各 2704 / 12323 行，同时满足两支 236 行；OR 结果 14791。
  - 等价性：OR、UNION 都是 14791 行、CRC 31773132998487；UNION ALL 15027 行（多出两支都满足的 236 行，**不等价**）。UNION 与 OR 等价的前提是表中没有完全相同的行：(l_orderkey, l_linenumber) 有 1199969 个不同值，等于总行数。
  - 计划（只有 l_quantity 有索引）：自选 TABLE FULL SCAN（估 15850 行）；`USE_CONCAT` → UNION ALL ← 两个全表扫描（`Used Hint` 中为 `USE_CONCAT(@"SEL$1" 'l_quantity = ? OR l_discount = ?')`；l_quantity 一支也没有走索引）；`NO_EXPAND` → 全表扫描；手写 UNION → HASH UNION DISTINCT ← 两个全表扫描。
  - 计划（两侧都有索引）：自选仍是全表扫描；`USE_CONCAT` + 两个 `INDEX` Hint → UNION ALL ← 两个 TABLE RANGE SCAN（EST 476068 µs，全表 95168）。
  - 两侧都高选择度（`l_suppkey = 10 OR l_partkey = 928`，591 + 24 = 615 行，无重叠）：**自选就做了 OR 展开**——UNION ALL ← TABLE RANGE SCAN idx_e08_l_suppkey（591）+ TABLE RANGE SCAN idx_e08_l_partkey（23），EST 3073 µs；`NO_EXPAND` → 全表扫描 81661 µs；金表（两列无索引）全表扫描。结果 615 行、CRC 1317847549916。
  - 计时（服务端中位数，ms）：

    | 组 | OR 自选 | USE_CONCAT | NO_EXPAND | 手写 UNION | UNION ALL | 其他 |
    |---|---|---|---|---|---|---|
    | T8351 只有一侧有索引 | **188.07** | 340.58 | 179.62 | 328.22 | 317.38 | UNION 第一支强制索引 731.77 |
    | T8352 两侧都有索引 | **254.21** | +INDEX ×2：2914.41 | — | 两支强制索引 3376.40 | — | — |
    | T8352 两侧高选择度 | **33.09**（自动展开） | — | 236.67 | 14.54 | — | 金表 OR 239.45 |
- 分析：OR 能不能用索引，取决于能否把 OR 拆成几支、每支各走一个索引（OR 展开，等价于 UNION ALL，第二支加 LNNVL 条件去掉重复）。只要有一支没有索引，那一支就得全表扫描，拆开反而多扫一遍——指导书的情形就是这样，所以 UNION 更慢。两侧都有索引时也不一定该拆：这里两支各命中 2%、9%，回表 13 万次远比扫一遍表贵，拆开慢 11 倍。只有每一支都高选择度时 OR 展开才划算，而这时 OB 会**自动**展开（快 7 倍），不需要手写 UNION。
- 与指导书差异：①结论"含有 union 的语句执行效率更低"在指导书的条件下复现（UNION 328 ms vs OR 188 ms），但原因是"拆开后两支都是全表扫描"，不是"UNION 本身慢"；②附录 §3.6 第 3、20 条"避免 OR，否则引擎放弃使用索引而全表扫描，改用 UNION"对 OB 不成立：两支都高选择度时 OB 自动把 OR 展开为索引范围扫描（附 A 第 15、16 条）。

### 4.14 2.3.6 聚集运算中的索引设计
- 需求理解：要求 (1)：按供应商分组求平均价格（2000 组）。指导书在副本上建 `l_extendedprice`、`l_suppkey` 两个单列索引（预期用不上）；本章加复合覆盖索引 `(l_suppkey, l_extendedprice)`，并用 `USE_HASH_AGGREGATION / NO_USE_HASH_AGGREGATION` 比较两种分组算法。
- SQL：`sql/exp08/t236_groupby_index.sql`；计时 `sql/exp08/timing/t8361_groupby.sql`、`t8362_groupby_single_idx.sql`（2000 行结果包成 COUNT + 校验和，包装后内层计划不变，已 EXPLAIN 核对）。
- 结果（`logs/exp08/t236_groupby_index.log`）：建 l_extendedprice 索引 6.225 s、复合索引 8.334 s；四种访问的结果都是 2000 组、CRC 4234603133527。

  | 写法 | 计划 | EST.TIME | 实测（服务端中位数） |
  |---|---|---|---|
  | 金表（无索引） | HASH GROUP BY ← TABLE FULL SCAN | 200722 µs | 351.43 ms |
  | 副本，两个单列索引都在，自选 | HASH GROUP BY ← TABLE FULL SCAN（**不用索引**） | 200832 µs | 350.36 ms（FULL） |
  | 副本 FULL + `NO_USE_HASH_AGGREGATION` | MERGE GROUP BY ← PARTITION SORT ← TABLE FULL SCAN | 309047 µs | 2012.54 ms |
  | 强制 idx_e08_l_suppkey | MERGE GROUP BY ← 索引全扫描 + 回表 120 万次 | 3064441 µs | **47.3 s**（客户端口径） |
  | 强制 idx_e08_l_extendedprice | HASH GROUP BY ← 索引全扫描 + 回表 | 3143255 µs | **54.4 s**（客户端口径） |
  | 复合覆盖索引，自选 | **MERGE GROUP BY ← TABLE FULL SCAN e08_lineitem(idx_e08_l_supp_price)**（只扫索引、不回表） | 111153 µs | **113.35 ms** |
  | 复合覆盖索引 + `USE_HASH_AGGREGATION` | HASH GROUP BY ← 同上 | 198501 µs | 121.96 ms |

  两档单列索引每次约 1 分钟：第一次与其他写法放在同一组时，整组超过了工具 600 s 的时限、客户端在 r5 被中断（服务端会话随之结束），日志改名为 `t8361_groupby.20261117_173144.incomplete.superseded.log` 保留；之后拆成 T8361（其余 5 档）与 T8362（这 2 档，后台运行 10 分钟）。T8362 跑得太久，文件末尾查审计时前 3 轮的记录已被环形队列淘汰（ENV §13），服务端口径只剩 2/5 条，所以这两档用客户端口径。
- 分析：分组聚集要读每一行的分组列与聚集列。单列索引只含其中一列，用它就得对 120 万行逐行回表，比全表扫描慢 135～155 倍——优化器不用它们是对的（指导书的观察复现）。复合索引 (分组列, 聚集列) 同时满足两点：①包含查询需要的全部列（覆盖），只扫比表窄的索引；②已按分组列排好序，可以边读边分组（MERGE GROUP BY，不用建哈希表），比全表 + HASH 快 3.1 倍。没有有序输入时，为了 MERGE GROUP BY 先排序 120 万行反而慢 5.7 倍，所以无序输入用 HASH GROUP BY。
- 与指导书差异：指导书的索引设计（分组列、聚集列各建一个单列索引）用不上，它的结论"有索引的表没有使用索引、两个计划基本相同"复现；正确的设计是复合覆盖索引。要求中的"聚集 / 非聚集索引"在 OB 中只有主键是"聚集"的（附 A 第 17 条）。

### 4.15 2.3.6' SELECT 子句中有无 DISTINCT
- 需求理解：两个要求都做：(1) 状态 'O' 且优先级 '4-NOT SPECIFIED' 的订单 key（29224）；(2) 国家 1 且余额 < 1000 的供应商 key（17）。对照：非唯一列 o_custkey 的 DISTINCT；数据同样唯一但没有主键的副本 e08_supplier / e08_lineitem。
- SQL：`sql/exp08/t236d_distinct.sql`；计时 `sql/exp08/timing/t8363_distinct.sql`。
- 结果（`logs/exp08/t236d_distinct.log`）：
  - (1) 有无 DISTINCT 都是 29224 行、和 17587015691，计划完全相同（TABLE FULL SCAN orders，估 29320）；Outline 中有 `SIMPLIFY_DISTINCT`。o_custkey：不去重 29224、去重 14764，多一个 HASH DISTINCT（估 15637）。
  - (2) 17 行（和 15399）；主键表上 DISTINCT 被消除；无主键的 e08_supplier（2000 行、2000 个不同的 s_suppkey，只有非唯一二级索引）**保留 HASH DISTINCT**。金表 lineitem 上 `DISTINCT l_orderkey, l_linenumber` 被消除，e08_lineitem 上保留 HASH DISTINCT。
  - 计时（T8363，ms）：orderkey 15.75 / DISTINCT 15.70；o_custkey 15.09 / DISTINCT 19.78（+31%）；supplier 主键表 1.34 / 无主键副本 2.09。
- 分析：优化器只能依据**声明的**唯一性（主键、非空唯一约束）消除 DISTINCT，不看数据实际是否唯一；与 E10（主键短路 GROUP BY）同类。对非唯一列，DISTINCT 是真实的去重代价（哈希表）。
- 与指导书差异：指导书的结论成立；补充"消除的前提是约束，不是数据"（附 A 第 18 条）。

### 4.16 2.3.7 UNION 与 UNION ALL
- 需求理解：两个要求都做；两种写法结果不同（UNION 去重），比较去重的代价。计时包成 COUNT + SUM，只比较去重本身，不含把 20～33 万行传回客户端的开销。
- SQL：`sql/exp08/t237_union.sql`；计时 `sql/exp08/timing/t8371_union.sql`。
- 结果（`logs/exp08/t237_union.log`）：(1) part ∪ partsupp：UNION 40000 行、UNION ALL 200000 行；(2) customer ∪ orders：30000 / 330000 行。计划：(1) UNION → **MERGE UNION DISTINCT**（part 按主键、partsupp 按主键前缀 ps_partkey 有序）；(2) UNION → **HASH UNION DISTINCT**（orders.o_custkey 无序）；UNION ALL 都是直接拼接。计时（T8371，ms）：(1) UNION 10.56 / UNION ALL 5.13；(2) UNION 32.54 / UNION ALL 13.83。
- 分析：UNION ALL 只是把两路输入接起来；UNION 还要去重——输入已按去重列有序时用归并（MERGE UNION DISTINCT），否则建哈希表（HASH UNION DISTINCT）。本例 UNION 的耗时是 UNION ALL 的 2.1～2.4 倍；P2 中"有序输入时 UNION 不比 UNION ALL 慢"的现象这里没有出现（20 万行的归并去重仍要逐行比较）。两者语义不同，选择依据是"是否需要去重"，而不是快慢。
- 与指导书差异：指导书"union all 的性能要优于 union"成立，但二者结果不同，不是等价写法的对比（附 A 第 19 条）。

### 4.17 2.3.8 FROM 中存在多余的关系表
- 需求理解：lineitem ⋈ orders 的 DISTINCT o_custkey（19999）vs 多加一张表及连接条件。金表的外键：lineitem (l_partkey, l_suppkey) → partsupp、l_orderkey → orders；lineitem 到 part **没有**直接外键。按 E3 / C9 做对照：①多余表 part（指导书原例）；②多余表 partsupp，按外键的两列连接；③同②但用无外键的 e08_lineitem；④同②但连接键写成 `+0`。
- SQL：`sql/exp08/t238_redundant_table.sql`；计时 `sql/exp08/timing/t8381_redundant.sql`。
- 结果（`logs/exp08/t238_redundant_table.log`）：五种写法都是 19999 个客户（和 299971198）；不带 DISTINCT 时加 part 前后都是 1199969 行（按主键连接，每行恰好匹配 1 行）。

  | 写法 | 计划 | EST.TIME | 实测（服务端中位数） |
  |---|---|---|---|
  | 无多余表 | HASH DISTINCT ← MERGE JOIN（orders、lineitem 都按 orderkey 有序） | 227239 µs | 309.80 ms |
  | + part（无直接外键） | HASH DISTINCT ← HASH JOIN（part）← MERGE JOIN | 393982 µs | 448.01 ms（1.45 倍） |
  | + partsupp（外键两列） | **与无多余表完全相同**；Outline：`ELIMINATE_JOIN(@"SEL$1" partsupp)` | 227239 µs | 347.04 ms |
  | 无外键副本 + partsupp | HASH JOIN（partsupp）← HASH JOIN（orders）← e08_lineitem 全表 | 608155 µs | 4267.41 ms |
  | + partsupp 且连接键 `+0` | 估行崩到 2248 → NESTED-LOOP JOIN，按主键逐行查 orders 117 万次 | 316596 µs | 4329.68 ms |
  | （对照）无外键副本、无多余表 | — | — | 1914.70 ms |

  只按外键的一列连接 partsupp（`l_partkey = ps_partkey`）时不消除（每行匹配 4 行，估 456 万行）。第一次运行没有最后一档对照，已改名为 `t8381_redundant.20261117_175731.superseded.log` 保留。
- 分析：内连接一张表，如果它的输出列不被使用、且外键能保证"每行恰好匹配一行"（连接键是完整的外键、非空、引用对方主键），这次连接就可以删去——OB 的 `ELIMINATE_JOIN` 正是这样做的（E3 的同类改写）。part 与 lineitem 之间没有直接外键，优化器无法证明这点，于是多做一次 HASH JOIN，慢 45%。无外键的副本上这张表删不掉；而且副本是堆表，优化器不知道它按 orderkey 有序，连基础的 lineitem ⋈ orders 也从 MERGE JOIN 变成 HASH JOIN（1.9 s）。`+0` 不仅阻止了消除，还让连接估行从 117 万变成 2248，选了逐行嵌套循环，慢 14 倍。
- 与指导书差异：指导书"增加多余的表会大大增加开销"在其原例（part）上成立（1.45 倍）；但当多余表能由外键证明为多余时，OB 会自动消除它。注释"多余的关系表 tbCell"是 TD-LTE 遗留（附 A 第 20 条）。

### 4.18 收尾
- 需求理解：删除全部 e08_ 对象；保留金表统计信息；确认全局参数未改、金表未变。
- SQL：`bash scripts/clean_copies.sh` 与核对查询（`logs/exp08/t9_cleanup_check.log`）。
- 结果（18:00）：清理前列出 e08_ 对象（5 张表、2 个视图）与其上的全部索引，`clean_copies.sh` 删除后 `--dry-run` 待删为空；库内只剩 8 张金表，触发器 0、视图 0、非主键索引 0；test 租户 GLOBAL 变量 `transaction_isolation=READ-COMMITTED`、`autocommit=1`、`ob_query_timeout=10000000`、`ob_trx_lock_timeout=-1`、`ob_enable_plan_cache=1`；`_optimizer_skip_scan_enabled=False`、`optimizer_dynamic_sampling=1`、`ob_sql_audit_percentage=3`（只读查看，未修改）；三个租户 NOARCHIVELOG；**金表统计信息保留**（last_analyzed 16:48:54～16:48:59，stale_stats NO）；**`check_gold.sh` → PASS（47 项，18:00:51）**。
- 分析：本章改变的全局状态只有两项：①金表统计信息（有意为之，保留）；②多次 `ALTER SYSTEM FLUSH PLAN CACHE`（清空 test 租户的计划缓存，不是配置）。没有修改任何参数或 GLOBAL 变量。
- 与指导书差异：无。

## 5 问题与处理
1. **今晚 22:00 的自动统计信息收集**：开工时金表没有统计信息，而维护窗口当晚开启。处理：T0 最先做，先留现状、在副本上做有无统计信息对照，再显式收集 8 张金表（4.1）；收集后立即 check_gold PASS。本阶段 18:00 结束，自动任务尚未运行；金表 `stale_stats = NO`，按设计不会被重新收集，留给后续阶段核对 `DBA_OB_TABLE_OPT_STAT_GATHER_HISTORY`。
2. **金表与副本估行差 25 倍**：先假设是外键所致，在副本上加 / 删外键证伪；再比对列统计，找到 n_nationkey 直方图（由列使用记录触发）这一真正原因，并在副本上复现（4.2）。
3. **T839 波动大**：宿主空闲内存只有 0.6～0.7 GB，同一写法 5 次相差 3～4 倍。重跑一次，第一次的日志按约定改名为 `*.superseded.log` 保留；两次排序一致，只按数量级下结论（4.11）。
4. **T8341 中 IN 比 JOIN 慢 10 倍**：包装后的计划、计划缓存中的实际计划都相同；去掉前一条重查询、交换顺序后（T8342）差别消失。判定为顺序效应，以 T8342 为准（4.12）。
5. **T8361 超时中断**：强制单列索引的两档每次约 1 分钟，整组超过工具 600 s 时限，客户端被中断（服务端会话随之结束，`KILL` 时已不存在）。处理：日志改名为 `*.incomplete.superseded.log` 保留；拆成 T8361 与 T8362，后者后台运行（4.14）。
6. **审计记录被淘汰**：T8362 运行 10 分钟，`GV$OB_SQL_AUDIT` 的环形队列淘汰了前 3 轮记录（ENV §13 E21⑦）。`parse_timing.py` 改为允许服务端条数不足并在汇总中标注，这一组用客户端口径（4.14）。另把客户端时间的解析扩展到 `(1 min 4.871 sec)` 这种超过 60 s 的格式。
7. **脚本错误**：①`t21_save_json.sh` 第一次运行时 Python 读不到 `/c/...` 路径（`MSYS_NO_PATHCONV=1` 下不会自动转换），改用 `cygpath -w` 后重跑；②`t238` 第一次运行报 `1054 Unknown column 'table_name'`（`information_schema.CHECK_CONSTRAINTS` 没有 table_name 列），改查 `TABLE_CONSTRAINTS` 后重跑——两者都是脚本自身的错误，没有实验数据丢失，失败的那份日志被重跑覆盖。
8. **没有留日志的只读探测**：①选一对多的阈值时对金表做过一次计数（> 350000 / > 400000 的订单数与客户数），数字已在 `t234` 正式日志中重算；②选 2.1 DML 示例时数过 `c_acctbal < -990` 的客户数，未使用；③查 `_optimizer_skip_scan_enabled` 等参数，后已写入 `t9_cleanup_check.log`；④`obclient --help` 等，后已写入 `t231b_obclient_comments.log`。
9. **带 / 不带 -c 无差别**：与预期不同（4.6），如实记录；保留 run_sql.sh 的 `-c`。
10. **计时组编号**：2.3.4 以后的组号用了 T8341 这类四位数，`parse_timing.py` 按组号数值排序，与小节顺序一致。

## 6 小结要点【待本人改写】
- 看计划先看两段：算子树（EST.ROWS、EST.TIME 单位微秒，`t(idx)` 表示走索引）与 `Outputs & filters`（`range_cond` 是用来定位的条件，`filter` 是取到行之后再判断的条件，`is_index_back` 表示回表）。
- 统计信息决定非索引列与连接的估行；主键 / 索引列的范围估行来自存储层。直方图并不总是让估计更准：相关条件 + 独立性假设能让估行差 25 倍。字符串字面量和 DATE 列比较会让列统计失效，写 `DATE '…'`。
- 计划缓存会沿用第一次的计划；计时前清缓存，结论用 `plan_id / is_hit_plan` 佐证。
- 视图、WITH、子查询在执行前先被改写：能合并的视图合并、不相关的 IN 子查询提升为连接、重复的子查询物化一次、冗余的连接借外键消除、主键列上的 DISTINCT 删除——很多"写法优化"优化器已经替我们做了。
- 索引是否有用取决于选择度与是否回表：SELECT * 命中 2% 就可能不如全表扫描；只读索引列（覆盖）时索引几乎总是更快。复合索引遵循最左前缀；聚集查询的好索引是 (分组列, 聚集列) 的复合覆盖索引。
- 函数包住列会让普通索引失效：首选改写成区间；函数索引只匹配同一表达式，且可能因回表而不如全表；生成列最稳但要改表结构。
- OR 能否用索引取决于每一支是否都有索引且高选择度；满足时 OB 自动做 OR 展开，不满足时手写 UNION 更慢。
- 指导书多处"结论"在本数据上复现不出来（函数改写、最左前缀、连接索引），原因都能用选择度与回表代价解释。

## 附 A 指导书 07 勘误表

| # | 位置 | 原写法 | 问题 | 本章做法 | 依据 |
|---|---|---|---|---|---|
| 1 | 全篇 | 只看 EXPLAIN，不提统计信息与计划缓存 | 计划随统计信息变化（4.2、4.3），实际执行的可能是缓存里的旧计划（E23⑦） | 先收集统计信息；计时前清计划缓存；用 plan_id 佐证 | `t0_*.log`、`timing_summary.md` |
| 2 | §2.1 步骤 1 | "客户国家为 ALGERIA" | 全部客户都在 ALGERIA（A4），国家条件不过滤任何行；金表上估行 219 vs 真实 5496 | 拆开各条件计数；分析直方图与独立性假设 | `t21_plan_reading.log`、`t21b_fk_cardinality.log` |
| 3 | 附录 §3.5 | 计划列名 `COST` | 4.2.1.7 输出 `EST.TIME(us)` | 按实际列名解释 | `t21_plan_reading.log` |
| 4 | §2.1 示例分析 | 节点 0 MERGE JOIN、节点 5 orders 全表扫描 30 万行 | 有统计信息时计划不同：顶层 NESTED-LOOP JOIN、orders 按主键点查 | 以本环境的计划为准 | `t21_plan_reading.log` |
| 5 | §2.2 | 用 `SELECT *` 视图只查一列 | 看不出视图合并做了什么；NO_MERGE 写视图别名不被识别 | 带过滤的非聚合视图 + `NO_MERGE(@"SEL$2")` | `t22_view_with.log` |
| 6 | （06-1 勘误，总体规划 §5） | "客户端默认剥注释，Hint 要加 -c" | 本环境 obclient 管道输入时带不带 -c 都保留注释与 Hint | 两种方式各跑一次对照 | `t231b_hint_c*.log` |
| 7 | §2.3.1 分析 | "不使用索引 > 不含最左前缀 > 最左前缀" | SELECT * 时优化器不用该索引；强制使用慢 5.2 / 15 倍；只有覆盖查询快 | Hint 对照 + 覆盖查询 + 计时 | `t231_prefix.log`、T831、T832 |
| 8 | §2.3.1 步骤 1 | lineitem_new"没有主键，没有索引，没有约束"；"无索 l 引" | 删主键后 NOT NULL 仍在，表按隐藏主键组织；错字 | 说明堆表 / 索引组织表 | `t0_copies.log` |
| 9 | §2.3.2 | "l_suppkey=10，列举在 orders 中找到的此订单的订单总价"；"此邻小区对应的主小区" | 说明与语句不符；TD-LTE 遗留 | 按语句实际含义做 | 指导书原文 |
| 10 | §2.3.2 分析 | "不使用索引的查询时间 > 使用索引的查询时间" | 原句的 DISTINCT 被化简为 LIMIT 1，金表扫描读到第 1437 行就停，两者都不到 1 ms；去掉 DISTINCT 才显出 63～166 倍；p_name 单值（A1） | 去掉 DISTINCT 对照；加做连接条件与大外表 | `t232*.log`、T833～T836 |
| 11 | §2.3.3 | 对主键表"并没有用到索引" | 主键表按主键组织，TABLE FULL SCAN 扫的就是主键树；FULL Hint 下主键点查仍是 TABLE GET | 解释索引组织表 | `t233_small_table.log` |
| 12 | §2.3.3 分析 | "小表使用索引开销会增大很多，不建立索引反而查询会更快" | 差别 0.1～0.2 ms，点查时索引仍略快 | 计时 | T837 |
| 13 | §2.3.3' 分析 | "第二个执行计划使用了 l_quantity 上的索引，查询效率更高" | B 侧 72% 的行满足条件，两种写法都不用索引；强制使用慢 13 倍 | 补高选择度四档对照 | `t233f_function.log`、T838、T839 |
| 14 | §2.3.4 分析 | "一般应避免使用嵌套查询" | OB 把不相关 IN / EXISTS 自动展开为连接，计划相同；真正慢的是不能展开的 SUBPLAN FILTER | NO_UNNEST 对照；一对多语义 | `t234*.log`、T8341、T8342 |
| 15 | §2.3.5 分析 | "OR 使索引不再起作用；UNION 效率更低" | 只在"一支无索引 / 两支都低选择度"时如此；两支都高选择度时 OB 自动 OR 展开 | 三组对照 | `t235*.log`、T8351、T8352 |
| 16 | 附录 §3.6 第 3、20 条 | 避免 OR、改用 UNION | 同上 | — | 同上 |
| 17 | §2.3.6 | 分组列、聚集列各建一个单列索引 | 用不上（强制使用慢 135～155 倍）；应建 (分组列, 聚集列) 复合覆盖索引；OB 中只有主键是"聚集" | 复合索引 + HASH / MERGE 对照 | `t236_groupby_index.log`、T8361、T8362 |
| 18 | §2.3.6' 分析 | DISTINCT 被优化器优化掉 | 成立，但前提是声明的主键 / 唯一约束；数据唯一而无约束时保留 HASH DISTINCT | 无主键副本对照 | `t236d_distinct.log`、T8363 |
| 19 | §2.3.7 分析 | "union all 的性能要优于 union" | 二者结果不同，不是等价写法 | 说明语义 | `t237_union.log`、T8371 |
| 20 | §2.3.8 | "增加了一个多余的关系表 tbCell"；"增加多余的表会大大增加开销" | TD-LTE 遗留；能由外键证明为多余时 OB 自动消除（ELIMINATE_JOIN） | 外键 / 无外键 / +0 三组对照 | `t238_redundant_table.log`、T8381 |

## 附 B 计时汇总与对照表
- 全部 20 组的明细（每次的客户端 / 服务端时间、plan_id、命中缓存次数、r1 结果、宿主内存、docker stats）见 `logs/exp08/timing_summary.md`；每组的原始日志在 `logs/exp08/timing/`，被推翻 / 中断的 3 份以 `*.superseded.log` 保留。
- 算子与关系代数（本章计划中实际出现的）：

  | 算子 | 关系代数 / 作用 | 出现处 |
  |---|---|---|
  | TABLE FULL SCAN（filter / output） | 选择 σ + 投影 π，顺序读整表或整个索引 | 几乎所有小节 |
  | TABLE RANGE SCAN（range_cond） | 按索引 / 主键区间的选择 σ | 2.3.1、2.3.2、2.3.3' |
  | TABLE GET | 主键等值的选择 σ（点查） | 2.1、2.3.3、2.3.4 |
  | TABLE SKIP SCAN | 非前导列条件的选择（跳跃扫描） | 2.3.1 |
  | DISTRIBUTED TABLE GET / RANGE SCAN | 同上，按嵌套循环传入的参数经 DAS 批量查 | 2.1、2.3.2 |
  | NESTED-LOOP JOIN（nl_params） | 连接 ⋈（索引嵌套循环） | 2.1、2.3.2、2.3.4 |
  | NESTED-LOOP JOIN CARTESIAN + MATERIAL | 笛卡尔积 ×（内侧物化） | 2.1 示例、2.3.2、2.3.4 |
  | HASH JOIN / MERGE JOIN | 等值连接 ⋈ | 2.1、2.3.2、2.3.8 |
  | HASH SEMI JOIN | 半连接 ⋉（IN 子查询展开） | 2.3.4 |
  | SUBPLAN FILTER | 带子查询的选择，逐行执行子查询 | 2.3.4（NO_UNNEST） |
  | SUBPLAN SCAN | 读视图 / 派生表的结果 | 2.2、2.3.6 |
  | HASH / MERGE / SCALAR GROUP BY | 分组聚集 γ | 2.3.6 |
  | HASH / MERGE DISTINCT | 去重 δ | 2.3.2、2.3.6'、2.3.8 |
  | HASH / MERGE UNION DISTINCT；UNION ALL | 集合并 ∪；包并 | 2.3.5、2.3.7 |
  | PARTITION SORT | 排序 τ | 2.3.6 |
  | LIMIT | 取前 n 行 | 2.3.2 |
  | TEMP TABLE TRANSFORMATION / INSERT / ACCESS | 公共子查询物化 | 2.2 |
  | UPDATE / DELETE / INSERT | 数据修改 | 2.1 |
- 本章用到的 Hint 与是否生效：见 4.6。

## 附 C 截图清单
见 `evidence/SCREENSHOTS_TODO.md` 第 8 章（S8-1～S8-12）：全部截取已提交的日志与 `timing_summary.md`（e08_ 副本已清理，不需要重建）。
