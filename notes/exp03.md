# 第3章 数据查询与修改（对应指导书 03《OceanBase 数据查询与修改》v1.2）

> 素材来源：`sql/exp03/*.sql` → `logs/exp03/*.log`（同名）；计时组 `sql/exp03/timing/` → `logs/exp03/timing/*.log`，汇总 `logs/exp03/timing_summary.md`。本章所有数字都能在这些日志里找到。数据偏离（尤其"全部客户都在 ALGERIA"）见 `notes/exp01.md` 4.5 节 A4 专段。

## 1 实验目的
1. 掌握单表查询的复合条件、排序、去重、重命名，理解 `AND`/`OR` 优先级、`LIKE` 与字符串函数。
2. 掌握集合运算（UNION / UNION ALL / EXCEPT）、多表连接（等值连接、自然连接、元组变量自连接）与笛卡尔积。
3. 掌握聚集与分组、各类嵌套查询（IN / SOME / ALL / EXISTS / FROM 子查询）和 WITH 临时视图，并比较等价写法的结果与代价。
4. 能用 SQL 检验超键与函数依赖。
5. 掌握 INSERT / UPDATE / DELETE（含多表 UPDATE、INSERT … SELECT），并学会对修改结果做可核对的验证。

## 2 实验环境
OceanBase CE 4.2.1.7（Docker 单机 mini 模式），业务租户 `test`，库 `tpch_2024212936`，客户端 obclient（`-c -vvv -t --unbuffered`），会话 `sql_mode = STRICT_ALL_TABLES,NO_ZERO_IN_DATE,NO_AUTO_CREATE_USER`。主机 i9-13980HX / 16 GB，计时期间宿主空闲内存约 2.0～2.3 GB、容器内存 2.84 GiB（`logs/exp03/timing_summary.md` 表头）。详见 `ENV.md` §1～§4。

## 3 实验内容与要求
指导书 03 §2.3 共 29 题（含 15-1/15-2、16-1/16-2、17-1/17-2 子题），全部完成，用 MySQL 语法。本章的取舍与约定：
- **以题目文字为准**，指导书第 3 节"实验示例"只作参考——其中有十多处错误，逐题列在"与指导书差异"中，并汇总于附 A 勘误表。
- **"？"自选参数**：Q1 总价 [100000, 200000]、日期 2019-01-01～2020-12-31；Q2 数量 [10, 50]、价格 ≥ 10000；Q15-1 发货日期 [2015-01-02, 2015-01-03]。理由写在各小节。
- **增删改只在副本上做**：`e03_orders / e03_partsupp / e03_lineitem`，执行顺序 Q24 → Q25 → Q27 → Q28 → Q26（理由见 4.25），每题都与金表按主键连接核对。副本在阶段末已清理（`bash scripts/clean_copies.sh`）。
- **计时**（Q2、Q5、Q6、Q14 要求"比较执行时间"）：见 4.32 的统一口径。
- **大结果集**：日志里给 `COUNT(*)` + 前 20 行，被测语义保持原查询；执行计划只看算子结构，不解读 EST.ROWS（统计信息尚未收集，第 8 章再谈）。

## 4 实验步骤与结果

### 4.0 公共说明
- 等价性一律用"行数 + 校验和"判定：`SUM(CRC32(CONCAT_WS('|', 列…)))`。
- 读计划时注意 OB 会**利用约束改写查询**：本章在 Q22 又遇到一例（分组键含主键 → `HAVING COUNT(*) > 1` 被判恒假，直接返回空集，见 4.23）。凡是快得反常的结果，都先看计划，再用 `col + 0` 阻止改写做一次真实计算来核验数据（`+0` 只用于核验，不作主答案）。
- 故意报错的演示放在 `*_err.sql`，用 `run_sql.sh -f` 运行。有两处预期的报错在 OB 上**没有发生**（Q19 派生表无别名、Q29 中文弯引号），改为 `*_probe.sql` 探针记录实际行为（4.20、4.31）。

### 4.1 查询 1：单表复合条件 + 排序 + 重命名
- 需求理解：收银员 Clerk#000000951 的订单，总价、日期落在自选区间且状态非空；列 7 列，`o_orderdate` 重命名为 `o_date`；先按订单优先级从高到低、再按发货优先级从高到低排序。
- SQL：`sql/exp03/q01_single_table.sql`。主答案：
  ```sql
  SELECT o_orderkey, o_custkey, o_orderstatus, o_totalprice, o_orderdate AS o_date, o_orderpriority, o_shippriority
    FROM orders
   WHERE o_clerk = 'Clerk#000000951' AND o_totalprice BETWEEN 100000 AND 200000
     AND o_orderdate BETWEEN '2019-01-01' AND '2020-12-31' AND o_orderstatus IS NOT NULL
   ORDER BY o_orderpriority ASC, o_shippriority DESC, o_orderkey;
  ```
- 参数理由：该收银员共 304 单（与基线一致）、每年 43～55 单；总价 [100000, 200000] 是中等金额段，日期取数据中最近两个完整年度，结果 **37 行**（2019 年 17 + 2020 年 20），规模适中。
- 结果：37 行，1-URGENT 5 / 2-HIGH 12 / 3-MEDIUM 4 / 4-NOT SPECIFIED 6 / 5-LOW 10，首行 666113（1-URGENT）。耗时 0.096 s。`logs/exp03/q01_single_table.log`
- 分析：
  - 优先级是字符串 `1-URGENT … 5-LOW`，"从高到低"即编号从小到大，应 **ASC**。
  - `o_shippriority` 全表只有 0（A6），`o_orderstatus` 列定义为 NOT NULL（`is_nullable = NO`），这两项在本数据上都没有区分度，照题意写但不起作用。
  - 37 行全是 'O'：2019～2020 年的订单都还有未完成的明细。
- 与指导书差异：
  - 指导书 `ORDER BY o_orderpriority DESC` 方向反了，会让 5-LOW 排在最前（日志 ④）；
  - 指导书漏了 `AS o_date`；
  - 指导书的参数 [0, 10000000] × [2015-01-01, 2021-12-30] 等于没加条件，仍是 304 行。

### 4.2 查询 2：DISTINCT 去重与不去重
- 需求理解：数量 [10, 50]、退货标志 N、价格 ≥ 10000 的明细，列订单 key、供应商 key、价格，DISTINCT 去重、按价格降序；再写一条不去重的，比较结果与时间。
- SQL：`sql/exp03/q02a_distinct.sql`、`q02b_nodistinct.sql`；计时 `sql/exp03/timing/t02_distinct.sql`。
- 参数理由：`l_quantity` 最大就是 50（A7），指导书的 [10, 100] 与 [10, 50] 等价，这里写成有意义的上界；结果约 50 万行，足以放大去重开销。
- 结果：
  - 去重 **498303** 行，不去重 **498304** 行：全表只有 1 组重复，是订单 262310 的第 1、2 行（同一供应商 795、同价 16957.60、零件不同）。
  - 计时中位数：去重 **1.663 s**，不去重 **1.080 s**，服务端口径相同（1663.2 / 1079.8 ms），即**去重多花约 54% 的时间，只去掉了 1 行**。
  - 计划：去重版在 SORT 下多了一个 `HASH DISTINCT`。
- 分析：
  - (l_orderkey, l_suppkey, l_extendedprice) 几乎就是"键"，DISTINCT 要对 50 万行逐行做哈希去重，却几乎去不掉什么，纯属开销。
  - 对照：只取 `l_suppkey` 时，498304 行里只有 2000 个不同值，这时去重才有意义（日志 ⑤）。
  - 结论：DISTINCT 只在投影列远离键时才有价值，不应随手加。
  - 附带观察：只按价格排序时，同价行之间的先后不确定，两份日志前 20 行里同价行的顺序就不同。需要稳定输出时应加主键作为次排序键。
- 与指导书差异：数量上界 100 超过数据最大值（无害但无意义）。

### 4.3 查询 3：字符串匹配与运算符优先级
- 需求理解：(电话以 10 开头 **或** 市场领域含 BUILDING) **并且** 电话不以 8 结尾。
- SQL：`sql/exp03/q03a_guide.sql`（指导书写法）、`q03b_fixed.sql`（正确写法）。正确写法：
  ```sql
  SELECT c_custkey, c_name FROM customer
   WHERE (c_phone LIKE '10%' OR c_mktsegment LIKE '%BUILDING%') AND c_phone NOT LIKE '%8';
  ```
- 结果：
  - 指导书写法 `A OR B AND C` 返回 **30000 行**（全部客户），与显式写成 `A OR (B AND C)` 的行数完全相同。
  - 正确写法 `(A OR B) AND C` 返回 **26915 行**。
  - 差额 3085 行，正是"电话以 8 结尾却被指导书写法选中"的客户数。
  - 日志：`logs/exp03/q03a_guide.log`、`q03b_fixed.log`。
- 分析：
  - 两层原因叠加：其一，SQL 中 `AND` 优先级高于 `OR`；其二，本数据**全部 30000 个客户都在 nation 0（ALGERIA）**，国家码 = nationkey + 10，所以电话全以 "10" 开头（`GROUP BY c_nationkey` 只有一组 0/30000，电话前缀只有 "10"，A4）。
  - 三个原子条件的命中数是 A = 30000、B = 6107、C = 26915。A 恒真，所以 `A OR (…)` 恒真；而正确写法里 `A OR B` 也恒真，结果只由 C 决定，正好 26915 行。
  - 这组 30000 vs 26915 是"运算符优先级陷阱"最直观的证据。
- 与指导书差异：
  - 优先级写错，需加括号；
  - 指导书用 `LIKE 'BUILDING'`（无通配符），本数据只有 5 种细分值，与 `'%BUILDING%'` 命中数相同（6107），但"包含"语义应写通配符。

### 4.4 查询 4：客户 key 为 2 个字符、地址长度 ≥ 18
- 需求理解：custkey 是两位数（10～99）；地址字符数 ≥ 18。
- SQL：`sql/exp03/q04_custkey_len.sql`。主答案 `WHERE c_custkey BETWEEN 10 AND 99 AND CHAR_LENGTH(c_address) >= 18`。
- 结果：**64 行**。三种"2 个字符"写法（BETWEEN、`CHAR_LENGTH(CAST(… AS CHAR)) = 2`、指导书的 `LIKE '__'`）行数和校验和完全一致（64，125452063103）。`logs/exp03/q04_custkey_len.log`
- 分析：
  - **计划差异**：BETWEEN 走主键范围扫描（`TABLE RANGE SCAN`，`range[10 ; 99]`）；`LIKE '__'` 要把每个 custkey 转成字符串再匹配（`cast(c_custkey, VARCHAR)`），只能全表扫描。
  - **LENGTH 与 CHAR_LENGTH**：`LENGTH` 数字节、`CHAR_LENGTH` 数字符。本数据地址全是 ASCII，两者没有差别；`'数据库'` 则分别是 9 和 3。
  - **与基线 63 行差 1 行**：排查到 custkey = 45 的地址 `EiKJri,45fjD2xZzi ` 末尾有一个空格（原始 txt 里就有，HEX 20）。按原值是 18 个字符，满足条件；TRIM 后只有 17 个。全表有 480 个地址带尾随空格。VARCHAR 会保留尾随空格，它是值的一部分，所以主答案取 64；基线的 63 应是计算时去掉了首尾空格。
- 与指导书差异：
  - `c_custkey LIKE '__'` 依赖整数到字符串的隐式转换，且用不上主键；
  - 用 `LENGTH` 数的是字节，题意"字符"应用 `CHAR_LENGTH`（本数据两者结果相同）。

### 4.5 查询 5：UNION 与 UNION ALL
- 需求理解：发货日期早于 2016-01-01 **或** 数量 > 100 的订单 key，分别用 UNION ALL 与 UNION。
- SQL：`sql/exp03/q05_union.sql`；计时 `sql/exp03/timing/t05_union.sql`。
- 结果：
  - 分支 1 共 151587 行、41621 个不同订单；分支 2 **0 行**（`l_quantity` 最大 50.00）。
  - UNION ALL 返回 **151587** 行，UNION 返回 **41621** 行。UNION 的结果与"分支 1 的 DISTINCT l_orderkey"校验和一致。
  - 计划：UNION ALL 只是把两路拼接（`UNION ALL`）；UNION 是 `MERGE UNION DISTINCT`。
  - 日志：`logs/exp03/q05_union.log`。
- 计时（中位数，`logs/exp03/timing_summary.md` T05）：

  | 写法 | 返回行数 | 客户端 s | 说明 |
  |---|---|---|---|
  | A UNION ALL | 151587 | 0.323 | 原查询 |
  | B UNION | 41621 | 0.260 | 原查询 |
  | C COUNT(UNION ALL) | 1 | 0.290 | 外包 COUNT，排除传输量 |
  | D COUNT(UNION) | 1 | 0.243 | 同上，计划仍为 MERGE UNION DISTINCT |
  | E COUNT(UNION ALL) 输出 l_suppkey | 1 | 0.268 | 对照：输出列无序 |
  | F COUNT(UNION) 输出 l_suppkey | 1 | 0.305 | 计划变为 HASH UNION DISTINCT |

- 分析：
  - **结果**：分支 2 恒为空，UNION 却仍比 UNION ALL 少 10 万多行。说明 UNION 的去重作用于整个结果集，同一分支内部重复的 l_orderkey 也会被去掉，而不只是去掉两个分支之间的重复。
  - **时间**：本例中 UNION **不比 UNION ALL 慢**。原因有二：
    1. 两路输入都按主键 (l_orderkey, l_linenumber) 顺序扫描，输出列 l_orderkey 天然有序，`MERGE UNION DISTINCT` 可以边读边去重，不需要额外排序或哈希；
    2. UNION 向上层和客户端输出的行少 3.6 倍。
  - **对照组验证了第 1 点**：输出列换成无序的 l_suppkey 后，计划变成 `HASH UNION DISTINCT`，UNION（F）就比 UNION ALL（E）慢了。结论：去重的代价取决于输入是否已按去重列有序。
  - **谨慎表述**：各次运行之间的波动约 0.1 s（如 B 的 5 次在 0.213～0.471 s 之间），上述差异只有几十毫秒，属"同一量级、方向可解释"，不宜夸大。C 比 D 慢的原因（同样只回 1 行）从计划上解释不完整，可能与 UNION ALL 向上传递的行数多 3.6 倍有关。
- 与指导书差异：无语法问题；需说明分支 2 恒空。

### 4.6 查询 6：余额最大的供应商——EXCEPT / NOT EXISTS / MAX
- 需求理解：余额最大的供应商。EXCEPT 写法 = 全部供应商 − "存在比自己余额更大者"的供应商（元组变量自比较，教材 3.4.1）。
- SQL：`sql/exp03/q06_max_acctbal.sql`（另附 MINUS）；计时 `sql/exp03/timing/t06_max.sql`。
- 结果：
  - 四种写法都返回 **892，Supplier#000000892，9993.46**，校验和一致（1608128158）。指导书 `EXCEPT ( … )` 带括号的写法 OB 可以接受。
  - 计时中位数（客户端 / 服务端）：EXCEPT **0.202 s / 201.7 ms**，NOT EXISTS **0.022 s / 21.5 ms**，MAX **0.001 s / 0.6 ms**。
- 分析（结合计划）：
  - EXCEPT：减数部分是 2000×2000 自连接（`NESTED-LOOP JOIN` + `MATERIAL`），满足 `t1 < t2` 的组合有 **1998997** 对（1999 个不同 t1），全部生成后再做 `MERGE EXCEPT DISTINCT`，代价最大。
  - NOT EXISTS：被改写为 `NESTED-LOOP ANTI JOIN`，对每个 s1 只要找到一个更大的 s2 就停，平均只扫一部分，比 EXCEPT 快约 9 倍。
  - MAX：`SCALAR GROUP BY` 只算一次最大值，再与 2000 行比一次，最快，比 EXCEPT 快两百倍以上（客户端口径精度只到 1 ms；服务端 0.6 ms vs 201.7 ms）。
  - r0 预热的 `is_hit_plan = 0`、r1～r5 为 1：正式 5 次都命中了计划缓存。
  - 2000 个供应商有 1997 个不同余额，最大值没有并列，所以四种写法都只返回 1 行。
- 与指导书差异：无。补充了 MINUS（OB MySQL 模式下是 EXCEPT 的同义词）。

### 4.7 查询 7：无连接条件的笛卡尔积
- 需求理解：选两张小表做 `SELECT * FROM T1, T2`，观察数据库的反应。
- SQL：`sql/exp03/q07_cartesian.sql`。
- 结果：
  - `region × nation` 输出 **125 行**（= 5×25，全部列出）；`nation × supplier` 为 50000（25×2000）；`region × nation × supplier` 为 250000；
  - 加上连接条件后，nation 与 supplier 只剩 2000 行。
  - 日志：`logs/exp03/q07_cartesian.log`。
- 分析：数据库**不报错、不警告**，严格按关系代数的笛卡尔积返回两表行数之积。计划算子是 `NESTED-LOOP JOIN CARTESIAN`：较小的表先物化（`MATERIAL`），再与另一张表逐行配对，`conds(nil)` 表示没有任何连接条件。漏写连接条件不会报错，只会让结果成倍膨胀，这是多表查询最常见的错误之一。
- 与指导书差异：无。

### 4.8 查询 8：JOIN … ON / NATURAL JOIN / USING
- 需求理解：实际到达日期 < 预计到达日期的订单（明细级，每条符合条件的明细一行），列订单 key、总价、下单日期和供应商姓名/地址/电话；题目要求用 join 与 natural join。
- SQL：`sql/exp03/q08_join.sql`；报错演示 `q08_err.sql`。主答案：
  ```sql
  SELECT o.o_orderkey, o.o_totalprice, o.o_orderdate, s.s_name, s.s_address, s.s_phone
    FROM lineitem l JOIN orders o ON l.l_orderkey = o.o_orderkey JOIN supplier s ON l.l_suppkey = s.s_suppkey
   WHERE l.l_receiptdate < l.l_commitdate;
  ```
- 结果：
  - **133613 行**（涉及 107531 个订单），与基线 A9 一致；指导书写法（JOIN … ON 与逗号连接混写）也是 133613 行。
  - 三张表之间**没有任何同名列**（同名列查询为 Empty set），所以：
    - `region NATURAL JOIN nation` = 125 行，`nation NATURAL JOIN supplier` = 50000 行，都退化成了笛卡尔积；
    - 对三张大表做 NATURAL JOIN，**只看计划不执行**：`NESTED-LOOP JOIN CARTESIAN`，估算 **7.2×10¹⁴ 行**。
  - 先用派生表把连接列改成同名（`okey`、`skey`），再 NATURAL JOIN 或 JOIN … USING，都得到 133613 行，校验和与 JOIN … ON 一致（286362075426478）。
  - 直接用原列名写 `USING (l_orderkey)` 报 `ERROR 1054 (42S22): Unknown column 'l_orderkey' in 'from clause'`。
  - 日志：`logs/exp03/q08_join.log`、`q08_err.log`。
- 分析：
  - NATURAL JOIN 的语义是"按**所有同名列**做等值连接"。TPC-H 给每列加了表前缀，正是为了避免同名，因此 NATURAL JOIN 在这里不可用，强行使用就是笛卡尔积。要用它，必须先通过改名构造出同名列。
  - 计划是 `HASH JOIN(supplier, MERGE JOIN(orders, lineitem))`：orders 与 lineitem 都按 orderkey 有序存储（主键），所以能直接做归并连接。
- 与指导书差异：指导书只给了 JOIN 写法，没有演示 natural join，也没有说明它在本模式下会退化。

### 4.9 查询 9：Brand#13 零件的供应信息
- SQL：`sql/exp03/q09_brand13.sql`，`partsupp JOIN supplier JOIN part WHERE p_brand = 'Brand#13'`，列 `ps_availqty, ps_supplycost, s_name, s_phone`。
- 结果：Brand#13 零件 1606 件，供应记录 **6424 行**（= 1606 × 4），涉及 1935 家供应商。`logs/exp03/q09_brand13.log`
- 分析：供应数量 `ps_availqty` 全为 1（A5），这一列没有信息量；题目没有要求零件名称，即使要求，`p_name` 全表也只有一个取值（A1）。计划：先在 part 上按品牌过滤，再按主键前缀到 partsupp 做范围扫描（`DISTRIBUTED TABLE RANGE SCAN`），最后与 supplier 做哈希连接。
- 与指导书差异：无。

### 4.10 查询 10：元组变量（自连接）
- 需求理解：同一张 lineitem 取两个别名，T 是被查的明细，S 是基准明细（订单 1、流水号 1）；找出折扣比 S 高的 T。
- SQL：`sql/exp03/q10_tuple_var.sql`：
  ```sql
  SELECT T.l_orderkey, T.l_linenumber, T.l_partkey, T.l_discount
    FROM lineitem AS T, lineitem AS S
   WHERE S.l_orderkey = 1 AND S.l_linenumber = 1 AND T.l_discount > S.l_discount
   ORDER BY T.l_discount DESC;
  ```
- 结果：基准折扣 **0.04**，结果 **655380 行**（0.05～0.10 六档各约 10.9 万行）。与指导书的标量子查询写法比较，行数与校验和一致（1408200252733540）。`logs/exp03/q10_tuple_var.log`
- 分析：计划中 S 一侧是按主键的点查（`TABLE GET`，只有 1 行），再与 T 的全表扫描做 `NESTED-LOOP JOIN`，代价与标量子查询相当。元组变量的价值在于让"同一关系的两行互相比较"可以直接写出来。
- 与指导书差异：题目要求 as/rename，指导书用的是标量子查询；还把整数写成字符串 `'1'`，依赖隐式转换。

### 4.11 查询 11：聚集函数与并列最大值
- 需求理解：(1) 客户来自 ALGERIA、下单日期在 2015-01-01～2015-02-02 的订单明细，求数量的最大值、最小值、平均值；(2) 数量等于最大值的明细，列出发货日期和下单日期。
- SQL：`sql/exp03/q11_algeria_agg.sql`。(2) 用 `l_quantity = (SELECT MAX(…) 同条件)`。
- 结果：
  - (1) 最大 **50**、最小 **1**、平均 **25.471697**，16659 行明细、4141 个订单。**去掉 customer、nation 连接后结果完全相同**。
  - (2) 数量 = 50 的明细 **336 行**、327 个订单（基线"约 334"是估计值）。
  - 日志：`logs/exp03/q11_algeria_agg.log`。
- 分析：
  - "客户来自 ALGERIA"不过滤任何行：全部客户都在 ALGERIA（A4），这是"数据决定语义"的旁证。
  - 指导书用 `ORDER BY l_quantity DESC LIMIT 1`，并列时只返回其中任意一行：
    - 串行执行连跑三次都是 (3011, 2)，换一种连接写法也是它；
    - 只加并行 Hint（不改语义）后，`PARALLEL(2)` 返回 (69632, 1)，`PARALLEL(4)` 返回 (3011, 2)，`PARALLEL(8)` 返回 (69632, 1)。
    - 结论：LIMIT 1 返回哪一行取决于执行方式，SQL 语义并不保证，题目要的"具有最大数量的订单"有 336 行之多。
- 与指导书差异：`LIMIT 1` 会丢掉 335 行并列结果，且结果不确定，应改为 `= (SELECT MAX …)`。

### 4.12 查询 12：Brand#13 的厂商数；按类型、零售价统计供应商数
- 需求理解（题意含糊，拆成两部分）：①"有多少零件厂商提供了 Brand#13 的零件"，即 `COUNT(DISTINCT p_mfgr)`；② 这些零件按 (类型, 零售价) 分组，统计供应商数 `COUNT(DISTINCT ps_suppkey)`，按零售价降序。
- SQL：`sql/exp03/q12_brand13_mfgr.sql`。
- 结果：
  - ① **1 个厂商**（Manufacturer#1）。全表没有一个品牌对应多个厂商，Brand#11～#15 都属于 Manufacturer#1。
  - ② **1349 组**，第 1 组是零售价 1932.99：2 个零件、8 家供应商。
  - 日志：`logs/exp03/q12_brand13_mfgr.log`。
- 分析：
  - 品牌编码 Brand#MN 中的 M 就是厂商号，P_BRAND → P_MFGR 是函数依赖，所以①必为 1。
  - `p_type` 只有一个取值（A2），"按类型分组"实际退化为"按零售价分组"。
  - 指导书的 `COUNT(s_suppkey)` 数的是**供应行数**，不是**供应商数**：同价的多个零件若由同一家供应商供应，就会重复计数。1349 组中有 117 组两者不相等。
- 与指导书差异：指导书没有回答"有多少厂商"，计数口径也不对（应 `COUNT(DISTINCT …)`）。

### 4.13 查询 13：大小在 [7,14] 的零件的平均零售价
- 需求理解："平均零售价"是这批零件整体的**一个**平均值，再与每条（零件 key, 供应成本）并列输出，所以用窗口函数 `AVG(p_retailprice) OVER ()`。
- SQL：`sql/exp03/q13_avg_price.sql`。
- 结果：6521 件，平均 **1424.766537**；窗口函数输出 26084 行（= 6521 × 4），每行都带这个平均值。`logs/exp03/q13_avg_price.log`
- 分析：
  - 连接 partsupp 后每个零件出现 4 次（每件恰好 4 家供应商），各零件权重相同，所以连接后再求平均与标量平均相等。
  - 指导书按 `p_partkey, ps_supplycost` 分组：26084 组里每组只有一个零件，"平均零售价"全部等于该零件自己的零售价（0 组例外），平均失去了意义。
  - 计划中出现了 `WINDOW FUNCTION` 算子。
- 与指导书差异：按零件分组使平均值退化。

### 4.14 查询 14：IN 子查询与多表连接
- 需求理解：含折扣 < 0.01 明细的订单，列订单 key 和客户名。
- SQL：`sql/exp03/q14_in_vs_join.sql`；计时 `sql/exp03/timing/t14_in_join.sql`。
- 结果：
  - 折扣 < 0.01 的明细有 108372 行，分属 90939 个订单。
  - IN 版 **90939** 行；连接版不加 DISTINCT 是 **108372** 行，加 DISTINCT 后 90939 行。IN 版与"连接 + DISTINCT"版校验和一致（195840867408841）。
  - 计时中位数：IN **0.768 s**，连接 + DISTINCT **0.236 s**（服务端 767.3 / 235.8 ms）。
  - 日志：`logs/exp03/q14_in_vs_join.log`。
- 分析：
  - **为什么连接版要 DISTINCT**：IN 是半连接语义，一个订单只要有一条符合条件的明细就出现**一次**；普通连接则每条符合条件的明细都产生一行，有几条就重复几次。
  - **IN 被怎样执行**：优化器把 IN 展开成"子查询先去重（`MERGE DISTINCT`）→ 再按主键到 orders、customer 各做 9 万次点查（`DISTRIBUTED TABLE GET`）"；连接版则是 `MERGE JOIN(lineitem, orders)` + `HASH JOIN customer` + `HASH DISTINCT`。
  - **为什么本例 IN 慢 3.3 倍**：9 万次逐行点查不如批量归并、哈希连接高效。计划中去重后子查询的估算行数是 100（实际 90939），统计信息缺失很可能导致优化器选了点查方案。收集统计信息后计划是否改变，留到第 8 章验证。
- 与指导书差异：无（指导书连接版写了 DISTINCT，是正确的）。

### 4.15 查询 15-1 / 15-2：SOME
- 15-1 需求：明细数量大于"发货日期在 [2015-01-02, 2015-01-03] 的某个明细的数量"，列流水号、订单 key、税。参数理由：选的是数据中最早的两个发货日，子查询只有 10 行、可以全部列出，最小数量为 5，使门槛不是平凡的 1。
- 15-1 结果：**1080514 行**；`> SOME`、`> MIN(…)`、`> ANY` 三者校验和一致（2319188207730940）。指导书的开区间 (2015-01-01, 2015-02-02) 内最小数量是 1，结果为 1176049 / 1199969 行，几乎是全表。
- 15-2 需求：**外层**订单状态为 'O'，且总价 > 某个"2020 年之后下单"订单的总价，列订单 key、客户 key、收银员。"2020 年之后"取 `>= '2020-01-01'`。
- 15-2 结果：**146319 行**。指导书把 'O' 写进了子查询、外层不限状态，结果是 **299995 行**，相差一倍多。若口径改为 `>= '2021-01-01'`，结果为 146317 行。
- SQL / 日志：`sql/exp03/q15_some.sql`、`logs/exp03/q15_some.log`。
- 分析：
  - `x > SOME(S)` ⇔ `x > MIN(S)`（S 非空时）。所以"大于部分"的条件往往很宽：2020 年起订单的最低总价只有 866.01，146321 个 'O' 订单中有 146319 个满足。
  - OB 没有把 `> SOME` 改写成 `> MIN`，而是执行为 `NESTED-LOOP SEMI JOIN` + 物化子查询。子查询集合稍大时（指导书区间 2029 行），这条统计语句就跑了 14.966 s；改写成 `> MIN` 会便宜得多（本节自选区间的三法对照合计只要 2.6 s）。
- 与指导书差异：15-2 把外层条件放进了子查询；15-1 的参数使条件几乎恒真。

### 4.16 查询 16-1 / 16-2：>= ALL
- 16-1 需求：2019 年出货量最高的供应商。"出货量"取 `SUM(l_quantity)`；"2019 年"按发货日期，写成 `>= '2019-01-01' AND < '2020-01-01'`。
- 16-1 结果：**供应商 370，3371**；第 2 名 732（3226）。指导书 `<= '2019-12-30'` 漏掉了 12-31 当天的 507 条明细，但本例的结论不变（仍是 370 / 3371）。
- 16-2 结果：`s_acctbal >= ALL (…)` 返回 892（Supplier#000000892，18-893-665-3629，9993.46），与查询 6 的 MAX 写法校验和一致。
- SQL / 日志：`sql/exp03/q16_all.sql`、`logs/exp03/q16_all.log`。
- 分析：
  - 16-1 的 ALL 子查询与外层不相关，计划是 `SUBPLAN FILTER` + `init_plan_idxs_([1])`，即子查询只算一次，不会逐行执行。
  - 16-2 被改写为 `NESTED-LOOP ANTI JOIN`：`>= ALL` 等价于"不存在比我更大的"，与查询 6 的 NOT EXISTS 计划相同。
- 与指导书差异：日期上界漏一天（本例结果碰巧不受影响）。

### 4.17 查询 17-1：EXISTS
- SQL：`sql/exp03/q17a_exists_japan.sql`：
  ```sql
  SELECT s.s_suppkey FROM supplier s
   WHERE s.s_acctbal > 5000
     AND EXISTS (SELECT 1 FROM nation n WHERE n.n_nationkey = s.s_nationkey AND n.n_name = 'JAPAN');
  ```
- 结果：**42 家**（日本共 89 家供应商）。指导书把余额条件写进子查询，结果与校验和完全相同。`logs/exp03/q17a_exists_japan.log`
- 分析：余额条件只涉及外层表，放在外层更清晰，也便于优化。nation 的 n_nationkey 是主键，EXISTS 被改写成了普通的 `HASH JOIN`：每个供应商至多匹配一个国家，不会产生重复。
- 与指导书差异：写法可读性差，结果正确。

### 4.18 查询 17-2：不能供应所有零件的供应商（EXISTS + EXCEPT）
- 需求理解：s 不能供应所有零件 ⇔ "全部零件 − s 供应的零件"非空。题目列出的 customer、nation、orders、lineitem 与语义无关，只需要 supplier、part、partsupp。
- SQL：`sql/exp03/q17b_not_all_parts.sql`。正确写法：
  ```sql
  SELECT s.s_suppkey FROM supplier s
   WHERE EXISTS (SELECT p_partkey FROM part EXCEPT SELECT ps_partkey FROM partsupp WHERE ps_suppkey = s.s_suppkey);
  ```
- 结果（`logs/exp03/q17b_not_all_parts.log`）：

  | 写法 | 结果 | 校验和 | 耗时 |
  |---|---|---|---|
  | 正确：EXISTS（全部零件 EXCEPT 我供应的） | 2000 家 | 4319537849618 | 0.274 s |
  | 计数：`HAVING COUNT(DISTINCT ps_partkey) < (SELECT COUNT(*) FROM part)` | 2000 家 | 4319537849618 | 0.051 s |
  | 指导书：NOT EXISTS（我供应的 EXCEPT 全部零件） | 2000 家 | 4319537849618 | 前 20 家 0.390 s；全量 **41.146 s** |

  每家供应商都只供应 80 个零件，零件共 40000 个，所以全部 2000 家都"不能供应所有零件"。
- **指导书逻辑写反的实证**：
  - 指导书的内层集合是"我供应的 − 全部零件"。由于外键保证供应的零件都在 part 中（核验：0 行例外），这个集合对每家都是空集，NOT EXISTS 恒真，所以它也返回 2000 家——结果碰巧正确，理由却是错的。
  - 为把两者区分开，构造一个小副本 `e03_part_mini`，只含 1 号供应商所供的 80 个零件，并把它当作"全部零件"。在这个零件全集里，1 号供应商能供应所有零件：
    - 正确写法返回 **1999 家**，正好排除了 1 号；
    - 指导书写法**只返回 1 号**，结论恰好相反。
  - 实验后已删除 `e03_part_mini`。
- 分析（为什么慢 150 倍）：
  - 两种 EXISTS 写法的计划都是 `SUBPLAN FILTER`（对 2000 个供应商逐个执行）+ 内层 `LIMIT 1` + `MERGE EXCEPT DISTINCT`。
  - 正确写法的被减集合是 part（按主键有序），只要遇到第一个"该供应商不供应"的零件就能输出一行并停止，几乎立即结束。
  - 指导书写法要证明差集**为空**，必须把该供应商的全部供应记录比完才能下结论。而 partsupp 的主键是 (ps_partkey, ps_suppkey)，按 `ps_suppkey = ?` 过滤用不上主键范围，每次都要扫完整张 partsupp，每次约 20 ms，2000 次合计约 41 s。
  - 结论：同样是 SUBPLAN FILTER，内层能否**提前终止**决定了约 150 倍的差距（第 8 章"嵌套 vs 连接"可引用）。
- 与指导书差异：EXCEPT 的两边写反了；题目列出的无关表不需要。

### 4.19 查询 18：COUNT 与 GROUP BY 规范
- SQL：`sql/exp03/q18_nation_count.sql`（主答案 `GROUP BY n.n_nationkey, n.n_name HAVING COUNT(c.c_custkey) >= 3`）、`q18_err.sql`。
- 结果：
  - **只有 1 行：0 / ALGERIA / 30000**。用 LEFT JOIN 列出全部 25 国，其余 24 国客户数都是 0（A4）。
  - 当前 sql_mode 不含 `ONLY_FULL_GROUP_BY`，所以指导书写法（GROUP BY 只含 n_nationkey，却 SELECT 了 n_name）能跑通；甚至 SELECT 组内不唯一的 c_name 也不报错，返回组内任意一行（Customer#000000001）。
  - 会话级加上 `ONLY_FULL_GROUP_BY` 后，两条不规范写法都报 `ERROR 1055 (42000): '…nation.n_name' is not in GROUP BY` / `'…customer.c_name' is not in GROUP BY`；规范写法正常执行；GLOBAL 值不受影响。
  - 日志：`logs/exp03/q18_nation_count.log`、`q18_err.log`。
- 分析：宽松模式会悄悄返回不确定的值，所以分组查询应把 SELECT 中的非聚合列都写进 GROUP BY。
  - 值得注意的版本差异：n_name 函数依赖于主键 n_nationkey。MySQL 5.7.5 起会识别这种依赖，在 `ONLY_FULL_GROUP_BY` 下放行（据 MySQL 文档，本实验未在 MySQL 上实测）；而 OB 4.2.1.7 仍然报 1055。所以在 OB 上更要写全。
- 与指导书差异：GROUP BY 没有写全非聚合列。

### 4.20 查询 19：FROM 子句中的子查询
- 需求理解与口径："2 个以上""20 以上"按汉语规范**含本数**（《民法典》第 1259 条："以上、以下、以内、届满，包括本数"），即供应商数 ≥ 2、p_size ≥ 20；同时给出指导书 > 2、> 20 口径的结果。
- SQL：`sql/exp03/q19_from_subquery.sql`（派生表起别名 `AS t`）。
- 结果：
  - ≥ 口径 **24593 件**（校验和 52911592687073），指导书 > 口径 **23757 件**（51115194618425）。
  - 每个零件恰好 4 家供应商，40000 件全部满足 ≥ 2 和 > 2，计数条件恒真，结果只由大小条件决定：size ≥ 20 有 24593 件，> 20 有 23757 件，差 836 件正是 size = 20 的零件。
  - 日志：`logs/exp03/q19_from_subquery.log`。
- **派生表不加别名**（`sql/exp03/q19b_noalias_probe.sql`）：MySQL 对此报 ERROR 1248 "Every derived table must have its own alias"（据 MySQL 文档）。但 **OB 4.2.1.7 不报错**：指导书原句直接返回 23757 行，计划里 OB 给它自动命名为 `VIEW1`，结果与加别名版校验和一致。为了可移植，主答案仍加别名。首次按 `*_err.sql` 运行时没有出现预期的报错，因此改成探针文件。
- 与指导书差异：
  - 缺别名：MySQL 下会报错，OB 下可以执行；
  - "以上"的口径值得商榷。

### 4.21 查询 20：WITH 临时视图实现查询 19
- SQL：`sql/exp03/q20_with.sql`，`WITH part_supp_cnt AS (…) SELECT … WHERE p_size >= 20`。
- 结果：WITH 版 24593 件，校验和与查询 19 一致（52911592687073）；指导书 WITH 写法 23757 件，与查询 19 的指导书口径一致。`logs/exp03/q20_with.log`
- 分析：非递归 CTE 只被引用一次时会被**内联展开**，计划与派生表写法相同。优化器还利用"p_partkey 是 part 主键"把分组简化为只在 partsupp 上按 ps_partkey 分组（`MERGE GROUP BY`），再按主键到 part 取 p_size。
- 与指导书差异：无。

### 4.22 查询 21：WITH 求供应数量最多的供应商
- SQL：`sql/exp03/q21_with_max.sql`：
  ```sql
  WITH s AS (SELECT ps_suppkey, SUM(ps_availqty) AS total FROM partsupp GROUP BY ps_suppkey)
  SELECT ps_suppkey, total FROM s WHERE total = (SELECT MAX(total) FROM s);
  ```
- 结果：**2000 家全部并列，total = 80**。`ps_availqty` 全表 160000 行的最小值、最大值都是 1（A5），每家恰好 80 行。若按"供应零件种类最多"（COUNT）理解，同样是 2000 家并列于 80。指导书写法输出 2000 行，每行 quantity = 1。`logs/exp03/q21_with_max.log`
- 分析：
  - 数据退化导致全员并列。这是如实结果，不是写法错误；用 `= (SELECT MAX …)` 能把并列的全部保留下来。
  - CTE s 被引用了两次，计划是 `TEMP TABLE TRANSFORMATION`：先物化一次（`TEMP TABLE INSERT`），再读两次（`TEMP TABLE ACCESS`）。与查询 20 的"内联"形成对照。
- 与指导书差异：指导书对每家取 MAX(ps_availqty) 后全部列出，没有求"最多"；而且 MAX 求的是单个零件的最大可供量，不是供应总量。

### 4.23 查询 22：超键检验
- SQL：`sql/exp03/q22_superkey.sql`；UNIQUE 谓词探针 `q22_err.sql`。
- 结果：
  - 指导书判定语句（按四列 GROUP BY … HAVING COUNT(*) > 1）返回 **Empty set**；总行数与四列不同组合数都是 1199969，所以**是超键**。
  - **但该语句只用了 0.000 s**：计划只剩带 `startup_filter([0])` 的全表扫描。分组键包含主键 (l_orderkey, l_linenumber)，优化器据此推出"每组恰好 1 行、HAVING 恒假"，根本没有分组计算，与 P1b 发现的"外键消除反连接"（基线 §9 E3）同类。
  - 用 `l_orderkey + 0`、`l_linenumber + 0` 阻止这一改写后真正分组：重复组 **0**（6.190 s）；对主键两列做同样的强制核验，也是 0（1.758 s）。
  - 进一步：{l_orderkey, l_linenumber} 是主键，任何超集都是超键；它的真子集 {l_orderkey}（256945 个重复组）和 {l_linenumber}（7 组）都不唯一，所以它是**候选键**。另外，{l_orderkey, l_partkey} 有 51 个重复组（同一订单里同一零件出现两次），{l_orderkey, l_suppkey} 有 1169 个重复组，都不是键。
  - SQL 标准的 `UNIQUE (子查询)` 谓词（指导书 §2.2 实验内容 4 提到"unique 的嵌套查询"）在 OB 上报 `ERROR 1064` 语法错误；用 `NOT EXISTS (… GROUP BY … HAVING COUNT(*) > 1)` 可以等价改写（订单号 ≤ 100 的 28 个订单里零件都不重复）。
  - 日志：`logs/exp03/q22_superkey.log`、`q22_err.log`。
- 分析：
  - 超键是"能唯一标识元组"的属性集，候选键是其中**极小**的。
  - 数据上唯一不等于模式上是键：{orderkey, partkey} 即使在某份数据上唯一，也不能当作键，因为同一订单可以买两次同一零件，本数据中就有 51 例。
  - 优化器会利用主键做推理，这类检验必须先看计划确认是真算过。
- 与指导书差异：判定方法正确，但没有指出它在有主键时会被优化器"短路"，也没有讨论极小性。

### 4.24 查询 23：函数依赖 零件 key → 价格
- SQL：`sql/exp03/q23_fd.sql`。
- 结果：
  - **40000 / 40000 个零件都违例**，例如零件 1 有 38 行明细、24 个不同价格；违例零件涉及的元组就是全部 **1199969 行**（只展示 COUNT + 前 20 行）。
  - 延伸：单价 `l_extendedprice / l_quantity` 由零件唯一决定（**0** 个零件有多个单价）；逐行核对 `l_extendedprice = l_quantity × p_retailprice`，**1199969 行全部成立**、0 行不符。
  - 日志：`logs/exp03/q23_fd.log`。
- 分析：
  - l_extendedprice 是明细金额 = 数量 × 单价，同一零件买的数量不同金额就不同，所以 partkey → extendedprice 不成立。
  - 真正成立的是 partkey → 单价，而且单价就是 part.p_retailprice。这说明 l_extendedprice 是**派生属性**，存在冗余（可由 l_quantity 和 part 推出），也是第 4 章讨论函数依赖与规范化的好例子。
- 与指导书差异：指导书第二条语句会列出全部 120 万行违例元组，实际只需展示 COUNT 和样例。

### 4.25 增删改的准备与执行顺序
- 副本（`sql/exp03/dml_00_copies.sql`）：`CREATE TABLE e03_x LIKE x; INSERT INTO e03_x SELECT * FROM x;`，x = orders、partsupp、lineitem。
  - **LIKE 复制了主键，没有复制外键**：三张副本的约束各只有 1 个 PRIMARY KEY，金表则另有 1～2 个外键。因此在副本上插入时，引用完整性要自己检查（Q24 先查客户是否存在）。
  - INSERT 耗时：orders 2.160 s、partsupp 1.474 s、lineitem **13.046 s**（1199969 行单事务）；未触发 -4030，memstore 从 140 MB 涨到 314 MB，期间自动冻结 3 次。
  - 三张副本的行数和整行校验和与金表完全一致。`logs/exp03/dml_00_copies.log`
- **执行顺序：Q24 → Q25 → Q27 → Q28 → Q26**（本节仍按题号排列）。理由：Q27 改 receiptdate、Q28 改 commitdate、Q26 删除行。先做两个 UPDATE、最后删除，两个 UPDATE 就都作用在**完整的** 120 万行上，Rows matched 可以直接与基线对照，全程不用重建副本。
- 核对方法：金表就是"修改前的快照"，每题都把副本与金表按主键连接，统计"该变的变了、不该变的没变"，而不只看受影响行数。

### 4.26 查询 24：插入一条订单
- SQL：`sql/exp03/q24_insert.sql`，用列清单 + 数值字面量插入 (1200001, 20045, 'F', 61365.24, '2017-03-19', '2-HIGH', 'Clerk#000000098', 0, 'furiously special f')。
- 结果：
  - 执行前：最大订单号 1200000，1200001 不存在，客户 20045 存在。
  - 执行后：300000 → **300001** 行，按主键能查回该行。
  - 与金表按主键核对：副本只多出 1200001 一行，金表的 300000 行全部存在且没有任何改动；金表自身仍是 300000 行。
  - 日志：`logs/exp03/q24_insert.log`。
- 分析：订单号是稀疏键（上界 1200000），1200001 不会冲突。副本没有外键，客户是否存在要手工检查。
- 与指导书差异：指导书把整数写成字符串 `'1200001'`、`'20045'`，依赖隐式转换，也没有写列清单。

### 4.27 查询 25：零件 32 的供应商加为零件 20 的供应商
- SQL：`sql/exp03/q25_insert_select.sql`：
  ```sql
  INSERT INTO e03_partsupp (ps_partkey, ps_suppkey, ps_availqty, ps_supplycost, ps_comment)
  SELECT 20, s.ps_suppkey, s.ps_availqty, s.ps_supplycost, 'added by Q25: supplier of part 32 now supplies part 20'
    FROM e03_partsupp s
   WHERE s.ps_partkey = 32
     AND NOT EXISTS (SELECT 1 FROM e03_partsupp t WHERE t.ps_partkey = 20 AND t.ps_suppkey = s.ps_suppkey);
  ```
- 取值理由：没有零件 20 的报价数据，可供数量和供应成本沿用该供应商供应零件 32 的条件作为初值（ps_availqty 全表本就是 1）；ps_comment 写明来源，便于追溯。
- 结果：
  - 零件 20 原有供应商 21 / 521 / 1021 / 1521，零件 32 的是 33 / 533 / 1033 / 1533，没有重叠。
  - **插入 4 行**，160000 → 160004 行，零件 20 变为 8 家供应商。
  - 与金表按主键核对：只多出 (20, 33/533/1033/1533) 这 4 行，金表的 160000 行全部存在且没有改动。
  - 指导书写法 `insert into partsupp( select … not in … )` 在 OB 上可以执行，在事务中试跑插入了 4 行，随后 ROLLBACK，回到 160000 行。
  - 日志：`logs/exp03/q25_insert_select.log`。
- 分析：插入的数据与被查询的是同一张表，OB 允许这样做（INSERT … SELECT 先完成读取）。NOT EXISTS 排除已有组合，保证主键不冲突、可重复执行。
- 与指导书差异：用 NOT IN 时，若子查询里有 NULL 会得到空结果（本数据无 NULL），NOT EXISTS 更稳妥；指导书用字符串字面量、照抄零件 32 的备注（备注语义不再正确）。

### 4.28 查询 26：删除已退货明细（最后执行）
- SQL：`sql/exp03/q26_delete.sql`，`DELETE FROM e03_lineitem WHERE l_returnflag = 'R'`。
- 结果：
  - 执行前 A 295349 / N 608504 / R 296116，共 1199969 行。
  - **删除 296116 行**（14.578 s），剩 903853 行，R 为 0。
  - 与金表按主键核对：金表中 R 行在副本里全部消失（296116）、仍残留 0 行；非 R 行缺失 0 行（没有误删）；副本里没有金表中不存在的行；金表自身三类行数不变。
  - memstore 176 → 294 MB，未触发 -4030。
  - 日志：`logs/exp03/q26_delete.log`。
- 分析：DELETE 本身简单，关键是确认"删对了、没多删"。用金表左连接副本，可以同时得到"应删已删、应删未删、不应删被删"三类计数。
- 与指导书差异：无（指导书直接对金表执行，本实验在副本上做）。

### 4.29 查询 27：用预计到达日期替换实际到达日期（UPDATE … JOIN）
- 口径：交易即订单，"2019 年之后"取下单日期 `o_orderdate >= '2019-01-01'`（口径 A），与查询 15-2 把"2020 年之后"取为 `>= 2020-01-01` 的读法一致。指导书答案用 `>= '2020-01-01'`（口径 B），与它自己在 15-2 中的读法矛盾。
- SQL：`sql/exp03/q27_update_join.sql`：
  ```sql
  UPDATE e03_lineitem e JOIN e03_orders o ON e.l_orderkey = o.o_orderkey
     SET e.l_receiptdate = e.l_commitdate
   WHERE o.o_orderdate >= '2019-01-01';
  ```
- 结果：
  - 执行前三种口径的规模：A 匹配 470931 行、实际会改变 467174 行；B（指导书）289715 / 287369；C（按发货日期 ≥ 2019）501616 / 497814。三者都与基线一致。
  - 执行回显：**`Rows matched: 470931  Changed: 467174`**（23.151 s，计划为 `MERGE JOIN` 上的 `UPDATE`）。
  - 与金表按主键核对：
    - 口径内 470931 行的新 receiptdate **全部**等于原 commitdate，其中 467174 行与原值不同；
    - 口径内除 receiptdate 外其余列变化 0 行；
    - 口径外 729038 行与金表整行相同（0 行不同）。
  - receiptdate = commitdate 的行从 9539 变为 476713（= 9539 + 467174）。
  - 日志：`logs/exp03/q27_update_join.log`。
- 分析：matched 与 changed 不相等是正常的：口径内有 3757 行原本就 receiptdate = commitdate（全表共 9539 行），MySQL/OB 只统计值真正改变的行为 Changed。
- 与指导书差异：日期口径与查询 15-2 不一致；三种口径的结果相差可达 21 万行，必须写明所选口径。

### 4.30 查询 28：UPDATE … JOIN + CASE
- 需求理解：优先级从高到低依次是 1-URGENT、2-HIGH、3-MEDIUM、4-NOT SPECIFIED、5-LOW。"低于 medium"即后两档，推后 2 天，其余推后 1 天。
- SQL：`sql/exp03/q28_update_case.sql`：
  ```sql
  UPDATE e03_lineitem e JOIN e03_orders o ON e.l_orderkey = o.o_orderkey
     SET e.l_commitdate = CASE WHEN o.o_orderpriority IN ('4-NOT SPECIFIED', '5-LOW') THEN DATE_ADD(e.l_commitdate, INTERVAL 2 DAY)
                               ELSE DATE_ADD(e.l_commitdate, INTERVAL 1 DAY) END;
  ```
- 结果：
  - 回显 **`Rows matched: 1199969  Changed: 1199969`**（44.056 s，单事务 120 万行）。memstore 304 → 392 MB、自动冻结 4 → 7 次，未触发 -4030，不需要分批。
  - 与金表按主键核对（优先级 × 推后天数）：1-URGENT 240170、2-HIGH 240343、3-MEDIUM 237901 均为 +1；4-NOT SPECIFIED 239844、5-LOW 241711 均为 +2。合计 **+2 天 481555 行、+1 天 718414 行**，其他天数 0 行。
  - receiptdate 仍是 Q27 之后的值（0 行不符），其余列 0 行变化。
  - 日志：`logs/exp03/q28_update_case.log`。
- 指导书写法的后果（只计算、未执行）：它用 `= '3-MEDIUM'` 判断 +2，会让 3-MEDIUM 的 **237901 行被错误推后 2 天**，而真正低于 medium 的 481555 行只推后 1 天。它的计划是 `SUBPLAN FILTER`，子查询为 `init_plan`（与外层不相关，只算一次）。任务卡列为可选的"事务内执行后回滚"没有做：需要再跑一次 120 万行的未提交大事务（估算约 29 s，且占用 memstore），而上面的连接计数已经能精确给出它的后果。
- 与指导书差异：把"低于 medium"写成了"等于 medium"。

### 4.31 查询 29：RANK 窗口函数
- SQL：`sql/exp03/q29_rank.sql`，`RANK() OVER (ORDER BY o_totalprice DESC) AS rnk`；探针 `q29b_curly_quote_probe.sql`、报错演示 `q29_err.sql`。
- 结果：
  - 第 1 名 **209028（505770.15）**，第 2 名 528388（497758.84），前 20 名见日志。
  - 300000 个订单只有 298413 个不同总价。最高的并列价是 331674.50（订单 274405、870630）：RANK 两者都是 4472、下一名跳到 **4474**；DENSE_RANK 是 4472、4472、4473；ROW_NUMBER 依次为 4472、4473。
  - 日志：`logs/exp03/q29_rank.log`。
- 指导书 `as ‘Rank’`（中文弯引号）实测：
  - **没有报语法错误**，原句直接返回全部 30 万行，列名显示为 `‘Rank’`。
  - 原因：MySQL/OB 的不加引号标识符允许 U+0080 以上的字符，弯引号 `‘` `’`（UTF-8 E28098 / E28099）不是字符串定界符，被当成了标识符的一部分。别名就是含两个弯引号的 6 个字符，用反引号按原名才能引用；用 `Rank` 去引用会报 `ERROR 1054 Unknown column 'Rank'`（`logs/exp03/q29b_curly_quote_probe.log`、`q29_err.log`）。
  - 另外，OB 4.2.1（MySQL 5.7 语法）中 rank 不是保留字，`AS rank`、`AS 'Rank'`、``AS `Rank` `` 都能执行。MySQL 8.0 中 RANK 是保留字，裸写会报错（据 MySQL 文档）。
- 分析：RANK 并列同名次、后面跳号；DENSE_RANK 不跳号；ROW_NUMBER 强制连续，并列者的先后由次排序键决定。
- 与指导书差异：弯引号让别名变成了怪名字（不是语法错误）。建议用 `rnk` 或反引号。

### 4.32 计时汇总与口径
- 口径：每组一个 SQL 文件，在**同一个 obclient 会话**里各写法交替执行，r0 预热、r1～r5 正式，取**中位数**。
  - 客户端口径：obclient `-vvv` 回显的 `(x sec)`，包含把结果集取回客户端的时间。
  - 服务端口径：同一会话末尾查询 `oceanbase.GV$OB_SQL_AUDIT` 的 `ELAPSED_TIME`，与客户端口径吻合，误差在毫秒级。
  - 被测语句都是原查询（含 ORDER BY），没有外包 COUNT；结果行由 `sql/exp03/timing/run_timing.sh` 过滤，不写入日志。
  - r0 的 `is_hit_plan = 0`、正式各次都为 1，正式 5 次都命中计划缓存。
  - 计时前已在对应 qNN 文件里 EXPLAIN，确认没有"被约束改写成几乎不做事"的情况。
- 汇总（`logs/exp03/timing_summary.md`，计时时段 11:04～11:07，宿主空闲内存约 2.0～2.3 GB，容器空闲时 CPU 约 0.7～0.9 核，为 OB 后台线程）：

  | 组 | 写法：中位数（客户端 s） | 结论 |
  |---|---|---|
  | Q2 | DISTINCT 1.663 / 不去重 1.080 | 去重多花约 54%，却只去掉 1 行 |
  | Q5 | UNION ALL 0.323 / UNION 0.260；外包 COUNT：0.290 / 0.243；无序列 l_suppkey：0.268 / 0.305 | 输入已按去重列有序时 UNION 不慢；无序时需哈希去重，才比 UNION ALL 慢 |
  | Q6 | EXCEPT 0.202 / NOT EXISTS 0.022 / MAX 0.001 | 2000×2000 自连接最贵；反连接可提前停止；聚集最便宜 |
  | Q14 | IN 0.768 / 连接 + DISTINCT 0.236 | 本例 IN 被执行为"去重 + 9 万次主键点查"，慢 3.3 倍 |

## 5 问题与处理
1. **Q4 结果比基线多 1 行（64 vs 63）**：按约定先查自己的语句。用宿主 awk 直读原始 customer.txt 复算，得到 ≥ 18 共 64 行；库内定位到 custkey = 45 的地址带尾随空格，TRIM 后为 63。结论：基线计算去掉了空格，主答案取 64，排查过程写进 `q04` 的 ⑤。
2. **Q11 并列行数 336（基线"约 334"）**：基线是估计值，以实测为准。
3. **两处"预期报错"没有发生**：
   - Q19 派生表无别名：OB 自动命名为 VIEW1；
   - Q29 中文弯引号：被当成标识符字符。
   - 两次首跑都把大结果刷进了日志（2 万多行、30 万行，后者 12.9 MB），已删除这两份日志，改写为 `q19b_noalias_probe.sql`、`q29b_curly_quote_probe.sql`（加 LIMIT/COUNT），并补了一个真正会报错的 `q29_err.sql`（Unknown column）。
4. **Q22 只用 0.000 s 就返回空集**：查计划发现是主键推理把 GROUP BY/HAVING 短路了（`startup_filter([0])`），补了 `+0` 强制计算的数据核验。
5. **Q5 的 UNION 反而更快**：补了"外包 COUNT"和"无序列 l_suppkey"两组对照（计划都先看过），确认原因是有序输入可以归并去重。
6. **Q11 的 LIMIT 1 串行时结果稳定**：串行跑三次都返回同一行，用并行 Hint 才暴露出不确定性；探索时的结果没有当作证据，只引用日志中的三次并行结果。
7. **计时日志**：Q2 的结果约 50 万行，不能写进日志。写了专用运行器 `run_timing.sh`，只过滤被测语句的结果行，并用同会话的 SQL 审计做服务端口径交叉核对。
8. **可选项未做**：Q28 指导书错误写法的"事务内执行后回滚"，理由见 4.30。

## 6 小结要点【待本人改写】
- 运算符优先级（Q3）、ORDER BY 方向（Q1）、外层/内层条件放错（Q15-2）、集合差写反（Q17-2）、"低于"写成"等于"（Q28），都是**能跑通但结果错**的错误，只能靠理解题意、用数据核对来发现。
- 本数据的偏离（客户全在 ALGERIA、availqty 全 1、p_type 单值）让好几题的结果"退化"（Q3 恒真、Q11 条件失效、Q18 只剩一国、Q21 全员并列），要如实说明而不是硬解释。
- 等价写法的代价可以差几个数量级：EXCEPT 自连接 vs MAX 相差两百倍以上；同样是 SUBPLAN FILTER，能否提前终止决定了 Q17-2 相差约 150 倍。
- 优化器会利用主键、外键改写查询（Q22 的分组被短路），快得反常时要先看计划。
- 增删改要先在副本上做、与修改前的快照逐行比对；matched 与 changed 的区别（Q27）、LIKE 不复制外键（副本准备）都是实测得到的细节。
- OB 与 MySQL 的几处差异：派生表可以不加别名、`ONLY_FULL_GROUP_BY` 不识别主键函数依赖、rank 不是保留字、`> SOME` 不改写为 MIN、不支持 UNIQUE 谓词。

## 附 A 指导书勘误表（本章）

| # | 位置 | 指导书原写法 | 问题 | 本报告的做法 | 实测依据 |
|---|---|---|---|---|---|
| 1 | Q1 | `ORDER BY o_orderpriority DESC` | "从高到低"应让 1-URGENT 在前，DESC 让 5-LOW 在前 | ASC | `q01_single_table.log` ④ |
| 2 | Q1 | 未写 `AS O_DATE`；参数 [0,1e7]×[2015,2021] | 漏重命名；参数没有选择性（仍 304 行） | 补 AS；自选有意义的区间（37 行） | `q01_single_table.log` ③⑤ |
| 3 | Q2 | `l_quantity BETWEEN 10 AND 100` | 上界超过数据最大值 50 | [10, 50] | `q05_union.log`（max 50.00） |
| 4 | Q3 | `A OR B AND C` | AND 优先 → A OR (B AND C)；因 A4 返回全部 30000 行 | `(A OR B) AND C` → 26915 行 | `q03a_guide.log`、`q03b_fixed.log` |
| 5 | Q4 | `c_custkey LIKE '__'`、`length(…)` | 依赖隐式转换且用不上主键；LENGTH 数字节 | BETWEEN 10 AND 99、CHAR_LENGTH | `q04_custkey_len.log` ③④ |
| 6 | Q5 | — | 数量 > 100 恒为空 | 照写并说明 | `q05_union.log` ① |
| 7 | Q8 | 只有 JOIN … ON | 题目要求 natural join；列名带前缀，NATURAL JOIN 退化为笛卡尔积 | 小表 + COUNT 演示退化；改名后 NATURAL/USING 等价 | `q08_join.log` ③～⑦、`q08_err.log` |
| 8 | Q9 | — | p_name 单值、availqty 全 1，无区分度 | 说明 | `q09_brand13.log` ③ |
| 9 | Q10 | 标量子查询、`'1'` 字符串 | 题目要求元组变量 as/rename | `lineitem AS T, lineitem AS S` 自连接 | `q10_tuple_var.log` ⑤ |
| 10 | Q11(2) | `ORDER BY … LIMIT 1` | 有 336 行并列，只返回 1 行且不确定 | `= (SELECT MAX …)` | `q11_algeria_agg.log` (2)(2'') |
| 11 | Q12 | `COUNT(s_suppkey)`；未答"多少厂商" | 数的是供应行数而非供应商数；缺少厂商数 | COUNT(DISTINCT p_mfgr) + COUNT(DISTINCT ps_suppkey) | `q12_brand13_mfgr.log` ①③ |
| 12 | Q13 | 按 p_partkey, ps_supplycost 分组 | "平均"退化为每个零件自己的价格 | 标量 AVG + 窗口函数 | `q13_avg_price.log` ③ |
| 13 | Q15-1 | 区间 (2015-01-01, 2015-02-02) | 子查询最小数量为 1，条件几乎恒真 | 选最早两个发货日（最小数量 5） | `q15_some.log` ④ |
| 14 | Q15-2 | 'O' 写在子查询 | 题目是外层订单状态为 'O'；299995 vs 146319 | 移到外层 | `q15_some.log` ⑥⑦ |
| 15 | Q16-1 | `<= '2019-12-30'` | 漏掉 12-31（507 行明细） | `< '2020-01-01'` | `q16_all.log` ③ |
| 16 | Q17-1 | 余额条件写在 EXISTS 子查询里 | 结果正确但语义不清 | 移到外层 | `q17a_exists_japan.log` ② |
| 17 | Q17-2 | NOT EXISTS（自己供应的 EXCEPT 全部零件） | 逻辑写反：恒返回全部供应商；换成小零件全集后结论相反；慢约 150 倍 | EXISTS（全部零件 EXCEPT 自己供应的）+ 计数对照 | `q17b_not_all_parts.log` ②④⑥ |
| 18 | Q18 | GROUP BY 只含 n_nationkey，SELECT n_name | ONLY_FULL_GROUP_BY 下报 1055（OB 不识别主键函数依赖） | GROUP BY 两列 | `q18_err.log` |
| 19 | Q19 | 派生表无别名；`> 2`、`> 20` | MySQL 报 1248（**OB 4.2.1.7 不报错**，自动命名 VIEW1）；"以上"应含本数 | 加别名；≥ 口径为主，> 口径对照 | `q19b_noalias_probe.log`、`q19_from_subquery.log` |
| 20 | Q21 | 每个供应商取 MAX(availqty) 后全列出 | 没有求"最多"；MAX 也不是供应总量 | SUM 后 `= MAX`；因 A5 全员并列 | `q21_with_max.log` ①④ |
| 21 | Q22 | GROUP BY … HAVING COUNT(*) > 1 | 有主键时被优化器短路（0 s），需要强制计算才算真正核验；未讨论候选键 | 补 `+0` 核验与极小性讨论 | `q22_superkey.log` ③④⑥ |
| 22 | Q23 | 列出全部违例元组 | 120 万行 | COUNT + 样例；补 partkey → 单价的成立性 | `q23_fd.log` |
| 23 | Q24 | 字符串写整数、无列清单 | 依赖隐式转换 | 数值字面量 + 列清单 | `q24_insert.log` |
| 24 | Q25 | NOT IN、照抄备注 | NOT IN 遇 NULL 失效；备注语义不对 | NOT EXISTS、备注写明来源 | `q25_insert_select.log` |
| 25 | Q27 | 题目"2019 年之后"，答案 `>= 2020-01-01` | 与其 Q15-2 的读法矛盾；三种口径相差可达 21 万行 | 口径 A：o_orderdate ≥ 2019-01-01 | `q27_update_join.log` |
| 26 | Q28 | `= '3-MEDIUM'` → +2 | "低于 medium"应为 4、5 两档；会让 237901 行被错误 +2 | `IN ('4-NOT SPECIFIED','5-LOW')` | `q28_update_case.log` |
| 27 | Q29 | `as ‘Rank’`（中文弯引号） | **不是语法错误**：弯引号成了标识符的一部分，列名为 ‘Rank’，后续无法用 Rank 引用 | `AS rnk` | `q29b_curly_quote_probe.log`、`q29_err.log` |
| 28 | §2.2 实验内容 4 | "unique 的嵌套查询" | OB/MySQL 不支持 UNIQUE 谓词（1064） | NOT EXISTS + GROUP BY HAVING 等价改写 | `q22_err.log` |
| 29 | Q24～Q28 | 直接改金表 | 破坏实验数据 | 在 e03_ 副本上做并与金表核对 | `dml_00_copies.log` |

## 附 B 截图清单
见 `evidence/SCREENSHOTS_TODO.md` 第 3 章：S3-1（Q3 两种写法与根因）、S3-2（Q6 四法校验和 + 计时）、S3-3（Q8 NATURAL JOIN 退化与 7.2×10¹⁴ 行计划）、S3-4（Q11 LIMIT 1 不确定性）、S3-5（Q17-2 小零件全集上结论相反 + 41 s vs 0.27 s）、S3-6（Q21 全员并列）、S3-7（Q22 主键短路计划 vs 强制核验）、S3-8（Q28 优先级 × 推后天数核对）、S3-9（Q26 删除前后分布与核对）、S3-10（Q29 排名与并列）。
