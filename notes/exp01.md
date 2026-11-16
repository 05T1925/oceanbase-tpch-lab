# 第1章 TPC-H 数据建模（对应指导书 01《TPC-H Benchmark》数据建模 v1.1）

> 素材来源：`sql/exp01/01_cardinality.sql` → `logs/exp01/01_cardinality.log`；`sql/exp01/01b_c7_correlated_variant.sql` → `logs/exp01/01b_c7_correlated_variant.log`；`sql/exp01/02_deviation.sql` → `logs/exp01/02_deviation.log`；表结构以 `sql/exp02/01_create_tables.sql` + `sql/exp02/03_constraints.sql` 为准。本章所有数字都能在这两份日志里找到。

## 1 实验目的
1. 理解 TPC-H 基准的业务背景（模拟供应商与采购商之间的交易）和 8 张关系表的含义。
2. 掌握关系模式的表示：属性、类型、主键、外键，以及表间联系的映射基数。
3. 理解雪花模型：事实表与多层规范化维度表的组织方式。
4. 用 SQL 在真实数据上**验证**指导书声称的规模与基数关系，并识别本数据集与标准 TPC-H 的偏离——后续各章的查询结果都要用这些事实来解释。

## 2 实验环境
OceanBase CE 4.2.1.7（Docker 单机 mini 模式），业务租户 `test`，库 `tpch_2024212936`，客户端 obclient（MariaDB 10.4.18 内核）。主机、资源与连接方式见 `ENV.md` §1～§4。数据为课程提供的 TPC-H SF=0.2 数据集，8 表共 1,731,999 行（`ENV.md` §6）。

## 3 实验内容与要求
指导书 01 是建模参考材料，没有编号题目。它给出了：8 表的属性与类型（§2.1、§2.3）、关系模式图（§2.1 图 2）、表间映射基数与参照完整性（§2.2）、22 条查询的业务含义（§4）、建表导入步骤（§5，指向旧版 openGauss 指导书）、TPC-C 附录（§6）。

本章的取舍：
- **做**：整理关系模式与 E-R 图；在库内用 SQL 逐条核验 §2.1 的规模/主键范围与 §2.2 的基数；用 SQL 确认数据偏离（基线 A1～A10）。
- **不单独做**：§4 的 22 条查询（由第 3、8 章覆盖相关查询）；§5 建表导入（并入第 2 章）；§6 TPC-C 附录（与本课程实验无关）。

## 4 实验步骤与结果

### 4.1 关系模式
类型取自 `sql/exp02/01_create_tables.sql`（与指导书 02 §2.3.3 一致），中文含义取自指导书 01 §2.1/§2.3（已更正其中的错别字）。所有列都是 `NOT NULL`，只有 `r_comment`、`n_comment` 允许空。

**REGION 区域（5 行，固定）**

| 列 | 类型 | 含义 | 键 |
|---|---|---|---|
| r_regionkey | INTEGER | 区域编号 | **PK** |
| r_name | CHAR(25) | 区域名（AFRICA/AMERICA/ASIA/EUROPE/MIDDLE EAST） | |
| r_comment | VARCHAR(152) | 备注 | |

**NATION 国家（25 行，固定）**

| 列 | 类型 | 含义 | 键 |
|---|---|---|---|
| n_nationkey | INTEGER | 国家编号 | **PK** |
| n_name | CHAR(25) | 国家名 | |
| n_regionkey | INTEGER | 所属区域 | FK → region(r_regionkey) |
| n_comment | VARCHAR(152) | 备注 | |

**SUPPLIER 供应商（SF×10,000 = 2000 行）**

| 列 | 类型 | 含义 | 键 |
|---|---|---|---|
| s_suppkey | INTEGER | 供应商编号 | **PK** |
| s_name | CHAR(25) | 供应商名（唯一，候选键） | |
| s_address | VARCHAR(40) | 地址 | |
| s_nationkey | INTEGER | 所在国家 | FK → nation(n_nationkey) |
| s_phone | CHAR(15) | 电话（前两位 = 国家码 = nationkey+10） | |
| s_acctbal | DECIMAL(15,2) | 账户余额 | |
| s_comment | VARCHAR(101) | 备注 | |

**PART 零件（SF×200,000 = 40000 行）**

| 列 | 类型 | 含义 | 键 |
|---|---|---|---|
| p_partkey | INTEGER | 零件编号 | **PK** |
| p_name | VARCHAR(55) | 零件名称 | |
| p_mfgr | CHAR(25) | 制造商 | |
| p_brand | CHAR(10) | 品牌 | |
| p_type | VARCHAR(25) | 类型 | |
| p_size | INTEGER | 尺寸 | |
| p_container | CHAR(10) | 包装 | |
| p_retailprice | DECIMAL(15,2) | 零售价 | |
| p_comment | VARCHAR(23) | 备注 | |

**PARTSUPP 零件供应（SF×800,000 = 160000 行）**

| 列 | 类型 | 含义 | 键 |
|---|---|---|---|
| ps_partkey | INTEGER | 零件编号 | **PK(1)**，FK → part(p_partkey) |
| ps_suppkey | INTEGER | 供应商编号 | **PK(2)**，FK → supplier(s_suppkey) |
| ps_availqty | INTEGER | 可供数量 | |
| ps_supplycost | DECIMAL(15,2) | 供应成本 | |
| ps_comment | VARCHAR(199) | 备注 | |

**CUSTOMER 客户（SF×150,000 = 30000 行）**

| 列 | 类型 | 含义 | 键 |
|---|---|---|---|
| c_custkey | INTEGER | 客户编号 | **PK** |
| c_name | VARCHAR(25) | 客户名（唯一，候选键；指导书 01 §2.3.7 误标为"主键"） | |
| c_address | VARCHAR(40) | 地址 | |
| c_nationkey | INTEGER | 所在国家 | FK → nation(n_nationkey) |
| c_phone | CHAR(15) | 电话 | |
| c_acctbal | DECIMAL(15,2) | 账户余额 | |
| c_mktsegment | CHAR(10) | 市场细分 | |
| c_comment | VARCHAR(117) | 备注 | |

**ORDERS 订单（SF×1,500,000 = 300000 行）**

| 列 | 类型 | 含义 | 键 |
|---|---|---|---|
| o_orderkey | INTEGER | 订单编号（稀疏键，见 4.4） | **PK** |
| o_custkey | INTEGER | 下单客户 | FK → customer(c_custkey) |
| o_orderstatus | CHAR(1) | 订单状态（F 145900 / O 146321 / P 7779） | |
| o_totalprice | DECIMAL(15,2) | 订单总价 | |
| o_orderdate | DATE | 下单日期 | |
| o_orderpriority | CHAR(15) | 订单优先级（1-URGENT … 5-LOW） | |
| o_clerk | CHAR(15) | 收银员 | |
| o_shippriority | INTEGER | 发货优先级 | |
| o_comment | VARCHAR(79) | 备注 | |

**LINEITEM 订单明细（约 SF×6,000,000 = 1199969 行，事实表）**

| 列 | 类型 | 含义 | 键 |
|---|---|---|---|
| l_orderkey | INTEGER | 所属订单 | **PK(1)**，FK → orders(o_orderkey) |
| l_partkey | INTEGER | 零件编号 | FK(1) → partsupp(ps_partkey, ps_suppkey) |
| l_suppkey | INTEGER | 供应商编号 | FK(2) → partsupp(ps_partkey, ps_suppkey) |
| l_linenumber | INTEGER | 明细行号（订单内 1～7） | **PK(2)** |
| l_quantity | DECIMAL(15,2) | 数量 | |
| l_extendedprice | DECIMAL(15,2) | 金额（数量×单价） | |
| l_discount | DECIMAL(15,2) | 折扣 | |
| l_tax | DECIMAL(15,2) | 税率 | |
| l_returnflag | CHAR(1) | 退货标志（A/N/R；R = 296116 行） | |
| l_linestatus | CHAR(1) | 明细状态（F/O；组合只有 A-F、N-F、N-O、R-F 四种） | |
| l_shipdate | DATE | 发货日期 | |
| l_commitdate | DATE | 预计到达日期 | |
| l_receiptdate | DATE | 实际到达日期 | |
| l_shipinstruct | CHAR(25) | 运单处理方式 | |
| l_shipmode | CHAR(10) | 运输方式 | |
| l_comment | VARCHAR(44) | 备注 | |

**主键（8 个）**：region(r_regionkey)、nation(n_nationkey)、supplier(s_suppkey)、part(p_partkey)、partsupp(ps_partkey, ps_suppkey)、customer(c_custkey)、orders(o_orderkey)、lineitem(l_orderkey, l_linenumber)。

**外键（8 个，库内命名，全部 RESTRICT）**：fk_nation_region、fk_supplier_nation、fk_customer_nation、fk_partsupp_part、fk_partsupp_supplier、fk_orders_customer、fk_lineitem_orders、fk_lineitem_partsupp（复合外键 (l_partkey, l_suppkey) → partsupp）。证据：`logs/exp02/03_constraints.log` 的 REFERENTIAL_CONSTRAINTS / KEY_COLUMN_USAGE 查询。

### 4.2 E-R / 关系图
联系上的数字是 TPC-H 规范给出、并在 4.4 中实测确认的映射基数。实体内只列键与关键属性。

```mermaid
erDiagram
    REGION   ||--|{ NATION   : "1 : 5"
    NATION   ||--o{ SUPPLIER : "1 : 0..n"
    NATION   ||--o{ CUSTOMER : "1 : 0..n"
    PART     ||--|{ PARTSUPP : "1 : 4"
    SUPPLIER ||--|{ PARTSUPP : "1 : 80"
    CUSTOMER ||--o{ ORDERS   : "1 : 0..n"
    ORDERS   ||--|{ LINEITEM : "1 : 1..7"
    PARTSUPP ||--o{ LINEITEM : "1 : 0..n"

    REGION {
        INTEGER r_regionkey PK
        CHAR r_name
    }
    NATION {
        INTEGER n_nationkey PK
        CHAR n_name
        INTEGER n_regionkey FK
    }
    SUPPLIER {
        INTEGER s_suppkey PK
        CHAR s_name
        INTEGER s_nationkey FK
        DECIMAL s_acctbal
    }
    PART {
        INTEGER p_partkey PK
        VARCHAR p_name
        CHAR p_brand
        DECIMAL p_retailprice
    }
    PARTSUPP {
        INTEGER ps_partkey PK, FK
        INTEGER ps_suppkey PK, FK
        INTEGER ps_availqty
        DECIMAL ps_supplycost
    }
    CUSTOMER {
        INTEGER c_custkey PK
        VARCHAR c_name
        INTEGER c_nationkey FK
        DECIMAL c_acctbal
    }
    ORDERS {
        INTEGER o_orderkey PK
        INTEGER o_custkey FK
        DATE o_orderdate
        DECIMAL o_totalprice
    }
    LINEITEM {
        INTEGER l_orderkey PK, FK
        INTEGER l_linenumber PK
        INTEGER l_partkey FK
        INTEGER l_suppkey FK
        DECIMAL l_extendedprice
        DATE l_shipdate
    }
```

### 4.3 雪花模型说明
- **事实表**是 `lineitem`，粒度 = 一条订单明细（某订单里某零件由某供应商供应的一行）。度量值是 `l_quantity`、`l_extendedprice`、`l_discount`、`l_tax`，分析维度是时间（三个日期）、零件、供应商、客户、地理。
- **两条维度链**：
  - 客户链：`lineitem → orders → customer → nation → region`
  - 供应链：`lineitem → partsupp → part`，以及 `partsupp → supplier → nation → region`
- **为什么是雪花而不是星型**：星型模型里每个维度只有一张宽表，直接挂在事实表上；这里的维度被**规范化成多层**——"国家/区域"没有冗余地写进 customer 和 supplier，而是拆成 `nation → region` 两张表，再由外键引用；订单也被拆成 `orders`（订单头）与 `lineitem`（订单行）两层。规范化减少了冗余（25 个国家名只存一次），代价是分析查询要多做几次连接（如按区域统计收入要连 5 张表）。
- **共享维度**：`nation`/`region` 同时被 supplier 链和 customer 链引用。TPC-H 的经典查询（如 Q5"本地供应商收入"）正是靠"客户与供应商在同一国家"这个条件把两条链连起来——而本数据的客户全在 ALGERIA（见 4.5），这类查询的结果会退化，后续章节要注意。
- **多对多联系的实现**：零件与供应商是多对多（一个零件 4 家供应商、一家供应商 80 种零件），由联系表 `partsupp` 实现，它的复合主键 (ps_partkey, ps_suppkey) 恰好就是两个外键的组合；`lineitem` 再用复合外键 (l_partkey, l_suppkey) 引用 `partsupp`，保证"只能从真正供应该零件的供应商处订货"。

### 4.4 基数核验（指导书 01 §2.1/§2.2 声称 vs 实测）
全部出自 `logs/exp01/01_cardinality.log`（各项标签 C1～C9 与 SQL 文件中的注释一致）。

| # | 指导书声称 | 实测 | 结论 |
|---|---|---|---|
| C1 | 8 表规模：region 5、nation 25，其余按 SF 计算 | 5 / 25 / 2000 / 40000 / 160000 / 30000 / 300000 / 1199969；lineitem 公式值 1200000 是约数 | ✅ 成立，反推 SF = 0.2 |
| C2 | §2.1.1 "o_orderkey 取值范围 1～SF×1500000"（=300000） | o_orderkey ∈ [1, **1200000**]，共 300000 个；`o_orderkey % 32` 只出现 0～7，各 37500 个 | ❌ **不成立**：订单号是**稀疏键**，每 32 个连续号只用 8 个，上界是 SF×6,000,000。c_custkey/s_suppkey/p_partkey 则是 1～N 连续 ✅ |
| C3 | 每笔订单 1～7 种商品，orders:lineitem = 1:(1～7) | min 1、max 7、平均 3.9999；1～7 条明细的订单各 42729～43055 个（每档约 14.3%，近似均匀分布）；无明细的订单 0 个；行号不连续的订单 0 个 | ✅ 成立 |
| C4 | 每个零件 4 个供应商，part:partsupp = 1:4 | min = max = 4，40000 个零件全部出现；无供应商的零件 0 | ✅ 成立（恒等于 4） |
| C5 | 每个供应商 80 种零件，supplier:partsupp = 1:80 | min = max = 80，2000 家全部出现 | ✅ 成立（恒等于 80） |
| C6 | 每个 region 有 5 个 nation | 5 个区域各 5 国 | ✅ 成立 |
| C7 | 约 2/3 的客户有订单 | 19999 / 30000 = 0.6666；**按 c_custkey % 3 分组：余 0 的 10000 个客户订单数全为 0**，余 1 的全部有订单，余 2 的 9999 个有订单（唯一例外是 c_custkey = 28802）；有订单的客户平均 15 单（1～40） | ✅ 成立，且找到了原因：TPC-H 生成器规定 custkey 为 3 的倍数的客户不下单 |
| C8 | 每个 nation 中 supplier : customer ≈ 1:15 | 25 国供应商数 60～96（全部有供应商）；**客户只在 ALGERIA（30000），其余 24 国为 0**；全局 2000 : 30000 = 1 : 15 | ❌ **按国家不成立**（A4）；全局比例成立 |
| C9 | lineitem 的 partkey 和 suppkey 均出现在 partsupp 中 | 不在 partsupp 中的 (partkey, suppkey) 组合 **0 行**；且有外键 fk_lineitem_partsupp 强制 | ✅ 成立 |

C9 的一个附带发现（给第 8 章埋伏笔）：直接写 `NOT EXISTS` 反连接时，OB 优化器利用外键 `fk_lineitem_partsupp` **推出结果必为空**，执行计划只剩一个带 `startup_filter([0])`（恒假）的全表扫描，0.001 s 返回；把连接键改成 `l_partkey + 0` 让优化器无法套用外键后，才真正做了 `HASH RIGHT ANTI JOIN`（120 万行，1.102 s），结果同样是 0。**约束不只保证数据正确，优化器也会利用它改写查询。**

### 4.5 数据偏离（库内确认）
全部出自 `logs/exp01/02_deviation.log`。"标准"指 TPC-H 规范 / dbgen 默认行为。

| # | 偏离 | 库内实测 | 影响到的题目 |
|---|---|---|---|
| A1 | p_name 只有 1 个取值 | `COUNT(DISTINCT p_name)=1`：`almond antique aquamarine azure beige` ×40000（同表 p_mfgr 5、p_brand 25、p_container 40、p_size 50 个取值，都正常） | 03-Q9"零件名称"无区分度；07 §2.3.2/§2.3.4 不能用零件名做对比 |
| A2 | p_type 只有 1 个取值 | `STANDARD ANODIZED TIN` ×40000 | 03-Q12 按零件类型分组退化 |
| A3 | l_shipinstruct 只有 1 个取值 | `DELIVER IN PERSON`（同表 l_shipmode 7、l_returnflag 3、l_linestatus 2 个取值正常） | 不能拿它做分组对比 |
| A4 | **c_nationkey 全为 0** | 30000 个客户全部是 0 = ALGERIA；c_phone 前两位全是 `10` | 见下方专段 |
| A5 | ps_availqty 全为 1（标准为 1～9999 随机） | partsupp 全部 160000 行 min = max = 1 | 03-Q21 供应商全员并列；08 事务实验不能用 partsupp 的库存列 |
| A6 | o_shippriority 全为 0 | 300000 行 min = max = 0（o_orderpriority 5 档各约 6 万，正常） | 03-Q1 按发货优先级排序无区分度 |
| A7 | l_quantity 最大 50 | 1.00～50.00，`> 100` 的 0 行 | 03-Q5 第二分支恒为空 |
| A8 | 发货日期晚于预计到达日期的明细占 75% | `l_shipdate > l_commitdate`：**903703 行 / 75.31%** | 04 触发器 2 的规则只能管增量，不能做表级 CHECK |
| A9 | 实际到达早于预计到达 | `l_receiptdate < l_commitdate`：133613 行；`l_receiptdate < l_shipdate`：0 行（到达总在发货之后，这条是自洽的） | 03-Q8 的结果规模 |
| A10 | 候选键 | s_name、s_phone 各 2000/2000 唯一；c_name、c_phone 各 30000/30000 唯一；p_name 1/40000 不唯一 | 04 候选键实验用 s_name / c_name |
| 日期 | 日期整体平移 | o_orderdate 2015-01-01～2021-08-02，l_shipdate 2015-01-02～2021-12-01（标准为 1992-01-01～1998-08-02 / 1992-01-02～1998-12-01，正好平移 23 年）；每年约 4.5 万单，2021 年只有半年（27047） | 题目里的日期条件要用 2015～2021 |

**A4 专段：30000 个客户全部在 ALGERIA**

库内证据：`customer` 按 `c_nationkey` 分组只有一组——`0 / ALGERIA / 30000`；`c_phone` 前两位只有 `10` 一种。TPC-H 的电话规则是"国家码 = nationkey + 10"，这条规则本身没有被破坏：供应商的国家分布正常（25 国），2000 家供应商的电话国家码**全部**等于 `s_nationkey + 10`。所以客户电话全以 10 开头不是独立的异常，而是"客户国家全为 0"的直接推论。

这一条解释了后面几章的四个"怪现象"，各章直接引用本段即可：
1. **03-Q3**：条件 `c_phone LIKE '10%'` 对所有客户恒真，所以指导书那种 `A OR B AND C` 的优先级写法会返回全部 30000 行，正确括号写法 `(A OR B) AND C` 返回 26915 行——两者的差异正好成了"运算符优先级"的最好证据。
2. **03-Q11**：题目要求"客户来自 ALGERIA"，这个条件不过滤任何客户，结果等价于只按日期筛选。
3. **03-Q18**："拥有至少 3 个客户的国家"只有 ALGERIA 一国。
4. **电话前缀**：任何"X → c_nationkey"或"电话前缀 → 国家"的函数依赖都**平凡成立**（右侧是常数），第 4 章不能拿它当函数依赖的例子。

此外它还让指导书 01 §2.2"每个 nation 中 supplier:customer 约 1:15"在本数据上不成立（C8），也让 07-2.1② 的国家条件失去选择性。

### 4.6 讨论
- **主键选择**：6 张实体表都用单列整数代理键（region/nation/supplier/part/customer/orders），简单、稳定、连接代价低；名称列（s_name、c_name）虽然唯一，但作为候选键保留，不做主键——名称可能修改，而主键被外键引用，改动代价大。
- **lineitem 用 (l_orderkey, l_linenumber) 复合主键而不是自增代理键**：①它本身就是"订单内第几行"的自然标识，C3 证明每单的行号都是从 1 开始连续编号；②OB 的表按主键组织存储（数据按 rowkey 有序存放），执行计划里 lineitem 全表扫描的 `range_key([l.l_orderkey], [l.l_linenumber])` 就是主键（`logs/exp01/01_cardinality.log` 的 EXPLAIN），因此同一订单的明细在物理上相邻，"按订单取全部明细"只需一次范围扫描；③省掉一个没有业务含义的列和一套额外的唯一索引。
- **partsupp 的复合主键 (ps_partkey, ps_suppkey)** 表达零件与供应商的多对多联系：每个组合只出现一次，这个复合键又被 lineitem 的复合外键引用。
- **订单号是稀疏键**（C2）：说明主键不必连续，只需唯一；指导书把"取值范围"写成"1～行数"是把行数当成了值域。

## 5 问题与处理
1. **指导书 01 的错误与不严谨之处**（实测依据都在 `logs/exp01/` 与 `logs/exp02/03_constraints.log`）：

   | 指导书原写法 | 问题 | 本报告的做法 | 实测依据 |
   |---|---|---|---|
   | §2.1.1 "o_orderkey 取值范围 1～SF×1500000" | 订单号是稀疏键，实际上界是 SF×6,000,000 = 1200000 | 写清"300000 个订单、取值 1～1200000，每 32 个号用 8 个" | `01_cardinality.log` C2 |
   | §2.1.4 "supplier 与表 partsupp、customer、nation 间有外键关联" | supplier 与 customer 之间没有任何外键，二者只是都引用 nation | 关系模式与 E-R 图中不画 supplier–customer 联系 | `03_constraints.log` 的 REFERENTIAL_CONSTRAINTS（8 条里没有） |
   | §2.3.7 把 `C_NAME` 标为"主键" | 主键只有 c_custkey；c_name 只是候选键（指导书 02 的 DDL 也只给 c_custkey 加主键） | 标为候选键 | `03_constraints.log`；`02_deviation.log` A10 |
   | §2.2 "part 和 partsupp 中的 partkey 是一一对应关系"（supplier 同） | 实际是一对多（1:4、1:80）；"一一对应"用词不当，原意应是"partsupp 中的每个 partkey 都能在 part 中找到" | 写成"一对多 + 参照完整性" | C4、C5 |
   | §2.2 "每个 nation 中 supplier:customer 约 1:15" | 本数据客户全在 ALGERIA，按国家不成立；全局 2000:30000 = 1:15 成立 | 分两层说明 | C8 |
   | §2.1 拼写：`o_orderestatus`、`l_receipdate`、"l_orderkey, _linenumber"、§2.3.8 `CHAR(10` 缺括号 | 排版错误 | 按 DDL 写正确列名 | `01_create_tables.log` |
   | §5.1 "参见 openGauss 指导书" | 旧版遗留 | 建表导入按指导书 02 v1.4，并入第 2 章 | — |

2. **一条慢查询的改写**：C7 第一版用 `SUM(CASE WHEN EXISTS(相关子查询) …)` 按 custkey%3 统计，留证运行耗时 **1 分 3.525 秒**，执行计划是 `SUBPLAN FILTER`（对 30000 个客户逐行执行子查询）；改成 `LEFT JOIN (SELECT DISTINCT o_custkey FROM orders)` 后 **0.038 秒**，计划变为 `MERGE OUTER JOIN` + `HASH DISTINCT`，结果完全相同（10000/0、10000/10000、10000/9999）。`01_cardinality.sql` 采用快写法；两种写法的结果、耗时与计划对照见 `logs/exp01/01b_c7_correlated_variant.log`（第 8 章"嵌套 vs 连接"可直接引用）。

## 6 小结要点【待本人改写】
- 规模公式与 4 条基数关系（1:1～7、1:4、1:80、1:5）在数据上严格成立；"约 2/3 客户有订单"背后是生成器的确定性规则（custkey%3=0 不下单）。
- 本数据集最大的坑是**客户全在 ALGERIA**（A4），它连带解释了后面多道题的"怪结果"；另有 p_name/p_type/l_shipinstruct 单值、ps_availqty 全 1、o_shippriority 全 0、日期平移 23 年等偏离。
- 键与引用是严格的（8 个外键 0 孤儿），业务语义是随机的（75% 明细"发货晚于预计到达"）——这对第 4 章"约束能管什么、不能管什么"很有启发。
- 指导书 01 有 7 处可以用数据证伪或更正的地方，其中订单号的取值范围最典型。
- 优化器会利用外键改写查询（反连接被直接消除），约束同时服务于正确性和性能。

## 附：截图清单
见 `evidence/SCREENSHOTS_TODO.md` 第 1 章：S1-1（客户国家分布）、S1-2（nation × supplier/customer 25 国表）、S1-3（每订单明细数分布与 1:4、1:80）、S1-4（偏离汇总：单值列/availqty/shippriority/75%）、S1-5（反连接被外键消除的执行计划对比）。
