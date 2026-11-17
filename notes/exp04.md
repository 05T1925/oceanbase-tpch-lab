# 第4章 完整性约束（对应指导书 04《OceanBase 完整性约束》v1.1）

> 素材来源：`sql/exp04/*.sql` → `logs/exp04/*.log`（同名）。文件名前缀与任务对应：t1 建立约束、t2 实体完整性验证、t3 参照完整性、t4 函数依赖、t5 触发器、t9 收尾。名字带 `_err` 的文件含故意违规的语句，用 `run_sql.sh -f` 运行，以日志中的 ERROR 行为准。

## 1 实验目的
1. 掌握用 CREATE TABLE / ALTER TABLE 定义主键、候选键（UNIQUE）、非空、CHECK、默认值和外键约束。
2. 观察插入、删除、修改违反约束时 DBMS 的反应（错误码、语句级回滚），理解实体完整性与参照完整性。
3. 比较非级联（RESTRICT）、级联（CASCADE）、置空（SET NULL）三种外键动作。
4. 能用 SQL 判定函数依赖是否成立，并找出违例元组；理解键、函数依赖与 DBMS 的关系。
5. 用触发器实现声明式约束表达不了的规则，理解触发器与 CHECK、外键各自的适用范围。

## 2 实验环境
OceanBase CE 4.2.1.7（Docker 单机 mini 模式），业务租户 `test`，库 `tpch_2024212936`，客户端 obclient（`run_sql.sh`：`-c -vvv -t --unbuffered --default-character-set=utf8mb4`），`sql_mode = STRICT_ALL_TABLES,NO_ZERO_IN_DATE,NO_AUTO_CREATE_USER`。详见 `ENV.md` §1～§4。所有写操作都在 `e04_` 副本上进行，金表只读；副本的外键只指向副本。

## 3 实验内容与要求
指导书 04 §1.2 列了 5 项内容，§1.3 允许"选做有代表性的"，并要求"选择电商数据库中**不同的**关系表"。示例用的是 LINEITEM（建约束、主键、空值、触发器）、ORDERS→CUSTOMER（外键）、PART（函数依赖）。本章的取舍：

| 实验 | 本章用表 | 理由 |
|---|---|---|
| 建约束、实体完整性、CHECK / DEFAULT / NULL | SUPPLIER（`e04_supplier1`、`e04_supplier2`，父表 `e04_nation1`） | 与示例不同；有候选键 s_name（2000/2000 唯一）；有负余额（最小 −990.13），可以设计 CHECK；有外键 s_nationkey |
| 参照完整性、级联 / 非级联 / 置空 | SUPPLIER → NATION（`e04_supplier` → `e04_nation`） | 示例用 ORDERS→CUSTOMER；本数据客户全在 nation 0（A4），不适合演示级联。每国有 60～96 家供应商，级联效果看得清 |
| 函数依赖 | PART（指导书指定 P_BRAND→P_MFGR）+ LINEITEM / SUPPLIER / CUSTOMER | 成立、不成立、平凡成立各至少一例 |
| 触发器 | 查重：`e04_part`；日期校验：`e04_lineitem`（题目指定 LINEITEM）；余额 < 50：`e04_orders` + 金表 customer（只读） | 三个实验都做 |

- **两个父表**：T1 的两张表外键指向 `e04_nation1`，T3 用 `e04_nation`。如果共用一个父表，T1 两张表上的 RESTRICT 外键会挡住 T3 的级联删除。
- **超出"选做"下限的部分**：主键和候选键都验证了；非级联、级联、SET NULL 三种都做了；三个触发器都做了；另做了断言探针。理由是成本低，而且对比本身就是结论。

## 4 实验步骤与结果

### 4.1 约束分析（SUPPLIER）
- 需求理解：建约束之前，先逐列分析每列应有的完整性约束，并用数据确认哪些约束成立、能不能加上。
- SQL：`sql/exp04/t1a_analysis.sql`（只读金表）。
- 结果（`logs/exp04/t1a_analysis.log`）：

  | 列 | 类型 | 约束设计 | 数据依据 |
  |---|---|---|---|
  | s_suppkey | INT | 主键（隐含 NOT NULL） | 2000 个不同值 |
  | s_name | CHAR(25) | 候选键：UNIQUE + NOT NULL | 2000/2000 唯一 |
  | s_address | VARCHAR(40) | NOT NULL | **全表只有 1 个取值 `0000000000`**（新发现，见分析） |
  | s_nationkey | INT | NOT NULL，外键 → nation | 0 行找不到对应国家 |
  | s_phone | CHAR(15) | NOT NULL；CHECK：国家码 = s_nationkey + 10 | 2000/2000 符合；数据上也唯一，但不声明为键 |
  | s_acctbal | DECIMAL(15,2) | NOT NULL；CHECK `>= -1000`；DEFAULT 0.00 | 最小 −990.13；< 0 的 198 行，< −900 的 21 行 |
  | s_comment | VARCHAR(101) | NOT NULL；DEFAULT `''` | 无 NULL，最长 100 |
- 分析：
  - s_phone 虽然在数据上唯一，但不声明为候选键：电话号码可能共用或换号，"数据上唯一"不等于"业务上应唯一"。
  - CHECK 的阈值 −1000 留有余量（数据最小值 −990.13），并且 −900～−1000 之间有 21 行，T2 正好能借它们演示"多行语句里只有部分行越界"的情形。
  - 电话国家码这条 CHECK 是**跨列**约束，比单列取值范围更有代表性。
  - **s_address 全表只有一个值**，与 p_name、p_type、l_shipinstruct 同属单值列。这是基线 A1～A10 之外的新偏离，原始 txt 里也是如此，已记入 ENV §11。
- 与指导书差异：指导书分析的是 LINEITEM，本章按 §1.3 换成了 SUPPLIER。另外，指导书的属性表把 l_partkey、l_suppkey 各自标为外键（分别指向 PART、SUPPLIER）；实际上金表是一个复合外键 (l_partkey, l_suppkey) → PARTSUPP（见附 A）。

### 4.2 方式一：CREATE TABLE 时声明约束
- 需求理解：建表语句里一次性声明全部约束，再导入数据。
- SQL：`sql/exp04/t1b_create_with_constraints.sql`。先 `CREATE TABLE e04_nation1 LIKE nation` 并导入 25 行，再：
  ```sql
  CREATE TABLE e04_supplier1 (
    s_suppkey INTEGER NOT NULL, s_name CHAR(25), s_address VARCHAR(40) NOT NULL, s_nationkey INTEGER NOT NULL,
    s_phone CHAR(15) NOT NULL, s_acctbal DECIMAL(15,2) NOT NULL DEFAULT 0.00, s_comment VARCHAR(101) NOT NULL DEFAULT '',
    CONSTRAINT pk_e04_supplier1 PRIMARY KEY (s_suppkey),
    CONSTRAINT uk_e04_supplier1_name UNIQUE (s_name),
    CONSTRAINT ck_e04_supplier1_acctbal CHECK (s_acctbal >= -1000),
    CONSTRAINT ck_e04_supplier1_phone_cc CHECK (CAST(LEFT(s_phone, 2) AS UNSIGNED) = s_nationkey + 10),
    CONSTRAINT fk_e04_supplier1_nation FOREIGN KEY (s_nationkey) REFERENCES e04_nation1 (n_nationkey));
  INSERT INTO e04_supplier1 SELECT * FROM supplier;
  ```
  导入方式选 `INSERT … SELECT`：数据在 P1 已校验过，LOAD DATA 的 CRLF 问题第 2 章已演示过。
- 结果：
  - 2000 行全部导入（0.297 s），每一行都要通过 PK、UK、两条 CHECK、FK 的检查；整表校验和与金表一致（4264789146345）。
  - `SHOW CREATE TABLE` 中五类约束都在。主键起的名字 `pk_e04_supplier1` 被忽略，统一叫 `PRIMARY`；外键显示为 `ON UPDATE RESTRICT ON DELETE RESTRICT`。
  - 日志：`logs/exp04/t1b_create_with_constraints.log`。
- 分析：
  - s_name 此时**只声明了 UNIQUE、没有 NOT NULL**，是有意为之：T2 要借它观察 UNIQUE 对 NULL 的语义，T2 末尾再补上 NOT NULL，成为完整的候选键（4.7）。
  - 带约束导入用了 0.297 s，无约束导入（方式二）只要 0.105 s，差额就是逐行检查约束的开销。
- 与指导书差异：指导书示例的外键直接指向金表（`REFERENCES PART`、`SUPPLIER`），本章要求副本只引用副本，否则会挡住 `reset_tpch.sh` 重建金表。

### 4.3 方式二：先建无约束表，再用 ALTER TABLE 加约束
- 需求理解：建一张没有任何约束的表并导入数据，**在加约束之前**用数据验证约束成立，再逐个加上约束。
- SQL：`sql/exp04/t1c_alter_add_constraints.sql`；PostgreSQL 语法的报错演示在 `t1_err.sql`。
- 结果（`logs/exp04/t1c_alter_add_constraints.log`）：
  - 加约束之前的验证都通过了：
    - 按 s_suppkey、s_name 分组查重都是 Empty set，计划是真正的 `HASH GROUP BY`；
    - 7 列都没有 NULL；
    - 两条 CHECK 的违例数都是 0；
    - 在 e04_nation1 中找不到国家的行为 0，计划是真正的 `HASH RIGHT ANTI JOIN`。
  - 逐个加约束的耗时：

    | ALTER | 耗时 |
    |---|---|
    | `MODIFY … NOT NULL`（6 列，逐列执行） | 每列 0.516～0.721 s |
    | `ADD CONSTRAINT … PRIMARY KEY` | **2.516 s** |
    | `ADD CONSTRAINT … UNIQUE` | 1.389 s |
    | `ADD CONSTRAINT … CHECK`（两条） | 0.407 / 0.380 s |
    | `ADD CONSTRAINT … FOREIGN KEY` | 0.517 s |
    | `ALTER COLUMN … SET DEFAULT`（两列） | 0.093 / 0.107 s |
  - 指导书的 `ALTER TABLE … ALTER COLUMN s_address SET NOT NULL` 报 `ERROR 1064 (42000)` 语法错误；而 MySQL 的 `ALTER COLUMN … DROP / SET DEFAULT` 都能用（`logs/exp04/t1_err.log`）。
- 分析：
  - **为什么必须在加约束之前验证**：加约束之后，同样的验证语句会被优化器"短路"（4.4）。所以"先验证、再加约束"才是真正的核验。
  - 加主键最慢（2.5 s）：OB 的表按主键组织存储，没有主键的表加主键要重组数据（基线 D5 所说的离线 DDL）。只改默认值最快（约 0.1 s），因为只改元数据。
  - 加约束时 OB 会校验存量数据，不满足就拒绝（4.8 的 5785、4.18 的 3819）。所以先验证也是为了预先知道约束能不能加上。
- 与指导书差异：
  - 非空约束的语法 `alter column … set not null` 来自 PostgreSQL / openGauss，MySQL 模式要用 `MODIFY 列 类型 NOT NULL`（指导书紧接着的例子用的就是 MODIFY，前后矛盾）；
  - 指导书的候选键示例 `UNIQUE (L_ORDERKEY, L_LINENUMBER, L_PARTKEY)` 包含了主键，是超键而不是候选键（不满足极小性）。

### 4.4 两种方式的结构对比，以及约束如何影响查询
- 需求理解：确认两种方式建出的结构等价；同时观察"加了约束之后，验证语句的执行计划有什么变化"。
- SQL：`sql/exp04/t1d_compare.sql`；`t1c_alter_add_constraints.sql` 的 ⑤；对照探针 `t1e_fk_elimination_probe.sql`。
- 结果：
  - **结构等价**（`logs/exp04/t1d_compare.log`）：
    - 7 列的类型、可空性、默认值逐列相同；
    - 约束都是 PRIMARY KEY 1、UNIQUE 1、CHECK 2、FOREIGN KEY 1；
    - `information_schema.CHECK_CONSTRAINTS` 中两表的 CHECK 子句完全一致；外键规则都是 RESTRICT / RESTRICT；
    - 两表数据校验和相同。
  - **加约束后的计划**（t1c ⑤）：

    | 验证语句 | 加约束前 | 加约束后 |
    |---|---|---|
    | 按 s_suppkey 分组查重（主键） | HASH GROUP BY | 只剩 `startup_filter([0])`，不读数据就判空（E10） |
    | 按 s_name 分组查重（UNIQUE，**可空**） | HASH GROUP BY | 走唯一索引做 MERGE GROUP BY，**仍真正分组** |
    | NOT EXISTS 查外键违例 | HASH RIGHT ANTI JOIN | **仍是 HASH RIGHT ANTI JOIN**（外键消除没有发生） |
  - **外键消除为什么没有发生**（对照探针，`logs/exp04/t1e_fk_elimination_probe.log`）：建 6 张只有几列的空表，外键都指向 e04_nation1，只改 CHECK：

    | 探针 | 子表上的 CHECK | 反连接是否被消除 |
    |---|---|---|
    | P0 | 无 | 是（startup_filter） |
    | P1 | `bal >= -1000` | 是 |
    | P2 | `ph = nk + 10`（引用外键列，无函数） | 是 |
    | P3 | `CAST(LEFT(ph,2) AS UNSIGNED) >= 10`（含函数，不引用外键列） | **否**（HASH ANTI JOIN） |
    | P4 | `CAST(LEFT(ph,2) AS UNSIGNED) = nk + 10`（与 e04_supplier1/2 相同） | **否** |
    | P5 | `CAST(ph AS UNSIGNED) = nk + 10` | **否** |

    五张表的外键内部标志（`oceanbase.__all_foreign_key` 的 enable / validate / rely）完全相同；金表 supplier（没有 CHECK）照样被消除。
- 分析：
  - 两种方式殊途同归。区别在于：方式一导入时逐行检查；方式二导入后一次性校验存量，且每加一个约束都要扫一遍数据。
  - **约束不仅是数据的规则，也是优化器的"已知事实"**：有了主键，优化器就知道"按主键分组每组只有一行"；有了外键（并且 E3 生效时），就知道"子表的每个外键值在父表中都存在"。这时再用 GROUP BY 或 NOT EXISTS 去"验证"约束，只会得到优化器推出来的答案，并没有读数据。
  - **可空的 UNIQUE 不被当作唯一性事实**：多个 NULL 会落进同一个分组，优化器不能断定"每组 1 行"。T2 给 s_name 补上 NOT NULL 后，同一条查重语句就被短路了（4.7），正好印证了"候选键 = UNIQUE + NOT NULL"。
  - **新发现的 OB 行为**：子表上只要有一条含函数或 CAST 的 CHECK（哪怕不涉及外键列），外键消除反连接就不再发生；只含比较运算的 CHECK 不影响。这是实测规律，内部原因未查明，已记入 ENV §11。它说明 E3 不是无条件成立的，第 8 章讨论"冗余连接消除"时要注意。
- 与指导书差异：指导书没有对比两种方式的结果，也没有意识到"用查询验证约束"会被优化器短路。

### 4.5 主键、候选键、空值、CHECK、默认值、外键：逐条违规验证
- 需求理解：在 e04_supplier1 上设计一组插入和更新，**每条只违反一种约束**，记录 DBMS 的反应和数据是否改变（指导书 §2.2 允许合成一个实验）。
- SQL：`sql/exp04/t2_violations_err.sql`（`-f` 运行；每条用例前有 `SELECT 'Cnn …'` 标记）。新行模板为 `(20xx, 'Supplier#…', 'addr', 3, '13-111-222-3333', 100.00, …)`，国家 3 对应电话前缀 13。
- 结果（`logs/exp04/t2_violations_err.log`）：

  | # | 操作 | 违反的约束 | 错误码与信息 | 数据变化 |
  |---|---|---|---|---|
  | C01 | INSERT 主键为 NULL | 主键（非空） | `1048 (23000) Column 's_suppkey' cannot be null` | 无 |
  | C02 | INSERT 主键 1 重复 | 主键（唯一） | `1062 (23000) Duplicate entry '1' for key 'PRIMARY'` | 无 |
  | C03 | UPDATE 主键 1 → 2 | 主键（唯一） | `1062 Duplicate entry '2' for key 'PRIMARY'` | 无 |
  | C04 | UPDATE 主键改为 NULL | 主键（非空） | `1048 Column 's_suppkey' cannot be null` | 无 |
  | C05 | INSERT s_name 重复 | 候选键 | `1062 Duplicate entry 'Supplier#000000001' for key 'uk_e04_supplier1_name'` | 无 |
  | C06 | UPDATE s_name 改成已有值 | 候选键 | `1062 … for key 'uk_e04_supplier1_name'` | 无 |
  | C07 | INSERT 两行 s_name = NULL | 无（UNIQUE 允许多个 NULL） | 两条都成功 | +2 行 |
  | C08 | INSERT s_address = NULL | NOT NULL | `1048 Column 's_address' cannot be null` | 无 |
  | C09 | UPDATE s_address 改为 NULL | NOT NULL | `1048 Column 's_address' cannot be null` | 无 |
  | C18 | INSERT 省略无默认值的 NOT NULL 列 s_phone | NOT NULL（无默认值） | `1364 (HY000) Field 's_phone' doesn't have a default value` | 无 |
  | C10 | INSERT 余额 −1000.01 | CHECK 余额 | `3819 (HY000) check constraint violated` | 无 |
  | C11 | UPDATE 单行余额改为 −1500 | CHECK 余额 | `3819 check constraint violated` | 无 |
  | C12 | INSERT 国家 3、电话前缀 99 | CHECK 电话国家码 | `3819 check constraint violated` | 无 |
  | C13 | UPDATE 只改国家（外键合法、前缀不符） | CHECK 电话国家码 | `3819 check constraint violated` | 无 |
  | C14 | INSERT 国家 25（不存在），前缀 35 | 外键 | `1452 (23000) Cannot add or update a child row: a foreign key constraint fails` | 无 |
  | C15 | UPDATE 国家改为 25、前缀改为 35 | 外键 | `1452 …` | 无 |
  | C16 | INSERT 省略 s_acctbal / s_comment，以及写 `DEFAULT` 关键字 | 无（默认值生效） | 成功；两行都是余额 0.00、备注 `''` | +2 行 |
  | C17 | 完全合法的 INSERT | 无 | 成功 | +1 行 |
  | C19 | 指导书的写法：主键重复 + NOT NULL 列为 NULL | 两种 | 只报 `1048 Column 's_address' cannot be null` | 无 |

  用例前 2000 行、余额合计 8690331.21；用例后 2005 行（C07 两行、C16 两行、C17 一行）、合计 8690631.21。与金表按主键对照，原有 2000 行 0 行被改动。
- 分析：
  - 主键 = 非空 + 唯一，所以违反方式有两种（1048 / 1062）。
  - 候选键用 UNIQUE 声明时允许多个 NULL（SQL 标准语义：NULL 与任何值都不"相等"），因此只有 UNIQUE + NOT NULL 才是严格意义上的候选键（4.7）。
  - **OB 的报错有时不够具体**：
    - 3819 不带约束名，表上有两条 CHECK 时看不出违反的是哪一条（MySQL 8.0 会写出约束名）；
    - 1452 只有一句笼统的 "a foreign key constraint fails"，不带约束名和键值。
    - 写应用时要靠约束设计和日志来定位。
  - **一条语句违反多种约束时，只报最先检查到的那一种**（C19 报 NOT NULL，没报主键重复）。所以实验用例要每条只违反一种，否则结论不清。指导书 §2.2.2 的例子正是这种情况。
  - 指导书 §2.2.1(1) 用分组聚集判断主键是否满足：在已有主键的表上，这条语句被短路成 `startup_filter([0])`；`WHERE s_suppkey IS NULL` 也同样被直接判空。要真正核验，必须写成 `s_suppkey + 0`（计划变为 HASH GROUP BY，结果为空）。
- 与指导书差异：
  - 判断"主键为空"写成 `l_orderkey is null and l_linenumber is null`，应为 OR（任一主属性为空即违反）；
  - §2.2.2 的插入例同时违反主键与非空两种约束；
  - 用分组聚集验证主键时没有意识到会被短路。

### 4.6 多行语句的原子性
- 需求理解：一条 UPDATE 修改多行时，如果其中部分行违反约束，DBMS 是"改成功的那部分"，还是"整条都不改"？
- SQL：`t2_violations_err.sql` 的 C20：`UPDATE e04_supplier1 SET s_acctbal = s_acctbal - 100 WHERE s_acctbal < 0`。198 行符合条件，其中 21 行（< −900）减去 100 后会低于 −1000。
- 结果：
  - 报 `3819`；执行前后都是 2005 行、负余额 198 行、合计 **8690631.21**，**0 行被改**。
  - 对照：在事务中只改不会越界的 177 行（`AND s_acctbal >= -900`），回显 `Rows matched: 177 Changed: 177`，合计变为 8672931.21（少 17700 = 177 × 100）；ROLLBACK 后恢复 8690631.21。
  - 日志：`logs/exp04/t2_violations_err.log`。
- 分析：约束在**语句级**生效：只要有一行违规，整条语句的效果全部撤销，而不是"改了前面若干行就停下"。这与基线 D1 的文档结论"条件为 false 时回滚该语句"一致。第 9 章会在显式事务里再看：语句失败后，同一事务里之前成功的语句是否还在。
- 与指导书差异：指导书没有设计多行语句的情形。

### 4.7 候选键 = UNIQUE + NOT NULL
- 需求理解：把 s_name 从"可空的 UNIQUE"补成完整的候选键，观察 DBMS 如何处理已有的 NULL。
- SQL：`t2_violations_err.sql` 的 C21、C22，以及之后的 EXPLAIN。
- 结果：
  - 存在 2 行 NULL 时，`ALTER TABLE e04_supplier1 MODIFY s_name CHAR(25) NOT NULL` 报 `ERROR 1138 (22004): Invalid use of NULL value`，列定义不变。
  - 删除这 2 行后 MODIFY 成功；再插入 s_name 为 NULL 的行，报 `1048 Column 's_name' cannot be null`。
  - 补上 NOT NULL 后，`GROUP BY s_name HAVING COUNT(*) > 1` 的计划也变成了 `startup_filter([0])`。
  - 最终 2003 行、合计 8690431.21。
- 分析：DBMS 改约束时同样要校验存量数据，这与加 PK / FK / CHECK 的行为一致。UNIQUE 加上 NOT NULL 后，优化器才把 s_name 当作"每个值至多一行"的键使用（对比 4.4 中可空时不短路）。从优化器的角度看，"候选键必须非空"有实际意义。
- 与指导书差异：指导书说"候选键约束与上述类似"，没有区分 UNIQUE 与候选键在 NULL 上的差别。

### 4.8 参照完整性：加外键之前查违例，以及 5785
- 需求理解：按指导书 §2.3.1 的三步：判断参照完整性是否满足 → 删除违例元组 → 建立非级联外键。另外故意制造违例，观察带着违例数据加外键会怎样。
- SQL：`sql/exp04/t3a_setup_detect.sql`、`t3b_add_fk_err.sql`、`t3c_fix_add_fk.sql`。
- 结果：
  - `e04_supplier` 由 LIKE 建成（只有主键、没有外键，E14），插入 2 行悬空数据（国家 99、30）。NOT EXISTS、LEFT JOIN … IS NULL、指导书的 NOT IN 三种写法都查出这 2 行；计划是真正的 `HASH RIGHT ANTI JOIN`。
  - 带着违例数据加外键：`ERROR 5785 (HY000): cannot validate (tpch_2024212936.fk_e04_supplier_nation) - parent keys not found`，外键数为 0。
  - 删除 2 行违例后加外键成功，`update_rule` / `delete_rule` 都是 RESTRICT。
  - 有了外键之后，**同一条 NOT EXISTS 检测语句被消除**，只剩 `startup_filter([0])`。这张表没有含函数的 CHECK，所以 E3 生效，正好与 4.4 形成对照。
- 分析：违例检测必须在加外键之前做：加了外键之后，检测语句根本不读父表，只会得到优化器推出的"0 行"。加外键时 OB 会全量校验存量数据（5785），所以"先清洗、再加外键"是必经步骤。
- 与指导书差异：
  - 指导书的 orderscopy1 在 CREATE TABLE 时**已经声明了外键**，之后再用 NOT IN 检查违例，并再次 `add constraint` 外键：检查毫无意义（外键已保证），重复加外键也多余；
  - "判断 ORDERS 在属性 O_CUSTKEY 上的取值是否都出现在 **ORDERS** 表的 C_CUSTKEY 列中"应为 CUSTOMER 表；
  - customercopy1 的外键指向金表 nation。

### 4.9 非级联（RESTRICT）外键下的增删改
- 需求理解：分别在子表（参照关系）和父表（被参照关系）上做 INSERT / UPDATE / DELETE，分"违反 / 不违反"两种，记录 DBMS 的反应与另一张表的变化。
- SQL：`sql/exp04/t3d_restrict_err.sql`。
- 结果（`logs/exp04/t3d_restrict_err.log`）：

  | # | 表 | 操作 | 是否违反 | 反应 | 另一表的变化 |
  |---|---|---|---|---|---|
  | R01 | 子 | INSERT，国家 5 存在 | 否 | 成功 | 无 |
  | R02 | 子 | INSERT，国家 99 不存在 | 是 | `1452 Cannot add or update a child row` | 无 |
  | R03 | 子 | UPDATE 外键列 5 → 6 | 否 | 成功 | 无 |
  | R04 | 子 | UPDATE 外键列 6 → 99 | 是 | `1452` | 无 |
  | R05 | 子 | DELETE | 否（删子行永不违反） | 成功 | 无 |
  | R06 | 父 | INSERT 新国家 25 | 否 | 成功 | 无 |
  | R07 | 父 | UPDATE 主键 25 → 26（无子行引用） | 否 | 成功 | 无 |
  | R08 | 父 | UPDATE 主键 1 → 31（72 家供应商引用） | 是 | `1451 Cannot delete or update a parent row` | 无（72 行不变） |
  | R09 | 父 | UPDATE 国家 1 的非键列 n_comment | 否 | 成功 | 无 |
  | R10 | 父 | DELETE 国家 26（无子行） | 否 | 成功 | 无 |
  | R11 | 父 | DELETE 国家 1（72 个子行） | 是 | `1451` | 无 |

  开始与结束时都是：子表 2000 行、父表 25 行、国家 1 下 72 家供应商。
- 分析：
  - RESTRICT 外键从两个方向把关：子表不能引用不存在的父行（1452）；父表不能删除或修改仍被引用的主键（1451）。
  - 不涉及引用关系的操作不受影响：删子行、改父表非键列、改或删没有子行的父行。
  - 任何违规都不会改变另一张表。
- 与指导书差异：指导书用 orderscopy1 / customercopy1 演示，部分语句有语法错误：`whereO_CUSTKEY` 缺空格、`INSERT INTO customercopy1 values(…` 缺右括号、值里用了中文弯引号 `’O’`。

### 4.10 删除外键的两种语法，以及级联（CASCADE）
- 需求理解：删除非级联外键，改建 `ON DELETE CASCADE ON UPDATE CASCADE`。写出预期行数后，再做"更新被参照主键"和"删除被参照行"，用前后计数证明子表被连带修改或删除。
- SQL：`sql/exp04/t3e_cascade_err.sql`。选 nation 19：金表中恰好 60 家供应商，是各国中最少的，便于核对。
- 结果（`logs/exp04/t3e_cascade_err.log`）：
  - 两种删外键语法**都成功**：指导书的 `ALTER TABLE … DROP CONSTRAINT fk`（MySQL 8.0.19 起支持）和 MySQL 传统的 `DROP FOREIGN KEY fk`。
  - 级联外键建成，`update_rule` / `delete_rule` 都是 CASCADE。
  - **级联更新** `UPDATE e04_nation SET n_nationkey = 119 WHERE n_nationkey = 19`：子表 nation 19 由 60 行变 0 行，nation 119 由 0 行变 **60** 行，子表总数 2000 不变；这 60 行在金表中都属于 nation 19，除外键列外其余列 0 行变化。
  - **级联删除** `DELETE FROM e04_nation WHERE n_nationkey = 119`：子表 2000 → **1940**（−60），父表 25 → 24；被删的正是金表 nation 19 的 60 家。
  - 两条语句的回显都是 **`1 row affected`**：只统计父表的行，被连带修改或删除的 60 行不计入。
  - 级联外键下，子表插入不存在的国家 99 仍报 1452。
- 分析：
  - 级联的语义是"父变子随"：父表主键改了，子表外键跟着改；父行删了，子行跟着删。约束始终被**维持**，而不是"虽然违反但执行成功"。
  - 级联只放宽父表一侧的操作，不放宽子表一侧的检查。
  - 回显行数不含级联部分，所以级联删除是"静默"的：误删一个国家会连带删掉几十家供应商，回显却只显示 1 行。生产中要慎用 ON DELETE CASCADE。
- 与指导书差异：
  - 指导书说级联下"虽然违反了外键约束，但执行成功"，表述错误：级联动作保证执行后约束仍然成立，根本没有违反；
  - "N_SECTOR_ID 的值会跟着改成 30005"是旧版 TD-LTE 指导书的遗留，应为 O_CUSTKEY；
  - 指导书先定义级联、后定义非级联，与正文"先非级联、再删除并改建级联"的顺序相反。

### 4.11 置空（SET NULL）
- 需求理解：任务卡要求两种外键动作都做；SET NULL 要求子表外键列允许 NULL。
- SQL：`sql/exp04/t3f_set_null_err.sql`。
- 结果（`logs/exp04/t3f_set_null_err.log`）：
  - 外键列仍是 NOT NULL 时建 SET NULL 外键：`ERROR 1830 (HY000): Column 's_nationkey' cannot be NOT NULL: needed in a foreign key constraint 'fk_e04_supplier_nation_setnull' SET NULL`，外键没有建立。
  - 随后在事务中删除 nation 13：因为此时**表上没有任何外键**，删除成功，子表里留下 67 行孤儿（nation 13 已不存在，67 行仍引用它）。随后 ROLLBACK，nation 13 与 67 行恢复（N03 执行前计数为 67，可证）。这一步原本是为"外键建成"的情形准备的，实际演示了"没有外键约束时删除父行会怎样"。
  - 改为可空后建 SET NULL 外键成功（规则显示 SET_NULL）：
    - 删除 nation 13：s_nationkey 为 NULL 的行 0 → **67**，子表总数 1940 不变；
    - 把 nation 1 的主键改为 101：NULL 再增加 **72** 行，共 139 行；
    - 与金表对照，变成 NULL 的正好是 nation 1 的 72 家和 nation 13 的 67 家。
- 分析：SET NULL 是"父变子断"，保留子行、切断引用，适合"子行可以独立存在"的场景。它要求外键列可空，OB 在**建外键时**就检查这一点（1830，与 MySQL 8.0 相同）。
  - 三种动作对比：RESTRICT 拒绝父表操作；CASCADE 让子表跟着改或删；SET NULL 让子表的引用变为空。
- 与指导书差异：指导书没有涉及 SET NULL（属于本章扩展）。

### 4.12 函数依赖 P_BRAND → P_MFGR
- 需求理解：(1) 用 SQL 判断 P_BRAND 与 P_MFGR 之间是否存在函数依赖；(2) 若不存在，找出导致依赖不成立的元组。
- SQL：`sql/exp04/t4_fd.sql` 的 ①；指导书 E.g. 原句的报错在 `t4_err.sql`。
- 结果（`logs/exp04/t4_fd.log`）：
  - 分组判定 `GROUP BY p_brand HAVING COUNT(DISTINCT p_mfgr) > 1` 返回 Empty set（25 个品牌、5 个厂商）；计划是真正的 `MERGE GROUP BY`（p_brand 不是键，不会被短路）。
  - 指导书的 `max(a)` 写法：加别名后结果为 1；**不加别名的原句在 OB 上也能执行**，结果同为 1（MySQL 报 1248，E11）。
  - 自连接判定 `T1.p_brand = T2.p_brand AND T1.p_mfgr <> T2.p_mfgr`：违例元组对 **0**，耗时 **12.233 s**；先对 (brand, mfgr) 去重再自连接，同样是 0，只要 **0.045 s**。
  - 指导书 E.g. 原句的 SELECT 列表里 `P_BRAND` 没有指明表别名：`ERROR 1052 (23000): Column 'P_BRAND' in field list is ambiguous`。
  - 依赖成立的原因：品牌编码 Brand#MN 的 M 就是厂商号，4 万行中 0 行例外。
- 分析：
  - 依赖**成立**，所以没有违例元组可找；
  - 自连接法能直接列出违例元组对，但每个品牌约 1600 件，两两配对约 6400 万对，代价很高；先去重把问题规模降到 25 个组合，结论相同、快近 300 倍；
  - 分组法只回答"是否成立"，自连接法还能回答"哪些元组违例"，两者互补。
- 与指导书差异：
  - E.g. 的 SELECT 列有歧义（1052）；
  - `max(a)` 的派生表缺别名（MySQL 下报错，OB 放行）；
  - "主键、候选键、外键约束都属于函数依赖"不准确：外键是**包含依赖**（子表的值包含于父表的键值），不是函数依赖。

### 4.13 成立与不成立的函数依赖，以及"数据上成立"的陷阱
- 需求理解：再各找一个成立的、不成立的非平凡函数依赖，并说明"数据上成立"不等于"有意义的业务规则"。
- SQL：`sql/exp04/t4_fd.sql` 的 ②～⑤。
- 结果（`logs/exp04/t4_fd.log`）：
  - **成立**：`l_partkey → ROUND(l_extendedprice / l_quantity, 2)`（单价）。有多个单价的零件 0 个；1199969 行中单价都等于 part.p_retailprice（0 行不等）。
  - **不成立**：
    - `l_partkey → l_extendedprice`：**40000 / 40000** 个零件违例，例如零件 1 有 38 行、24 种金额。以零件 1 为例自连接列出的违例元组对：(737060,4) 数量 1、金额 901.00 对 (20480,3) 数量 4、金额 3604.00，等等。
    - `s_nationkey → s_acctbal`：25 / 25 个国家违例。
  - **平凡成立、没有意义**：`c_mktsegment → c_nationkey` 0 违例。原因是 c_nationkey 全表只有 1 个值（A4），右侧是常数，任何 X → c_nationkey 都"成立"。同理 s_address 全表只有 `0000000000` 一个值。
  - 候选键素材：s_name、s_phone 各 2000/2000 唯一；c_name、c_phone 各 30000/30000 唯一；p_name 1/40000，不能作键。
- 分析：
  - l_extendedprice = 数量 × 单价，所以 partkey 只决定单价、不决定金额。这说明 l_extendedprice 是**派生属性**：它可由 l_quantity 与 part.p_retailprice 推出，存在冗余。
  - 判定 FD 只能说明"在这份数据上成立"。右侧为常数时成立是平凡的，不能当作业务规则；真正的函数依赖来自业务语义（如"品牌由厂商命名"），数据只能证伪、不能证实。
- 与指导书差异：指导书只给了一个例子，没有给不成立的例子。

### 4.14 DBMS 如何对待"依赖"
- 需求理解：讨论主键、候选键、外键与函数依赖的关系，以及 DBMS 能否声明和利用一般的函数依赖。
- SQL：`sql/exp04/t4_fd.sql` 的 ⑥；引用 `logs/exp03/q18_err.log`（E12）。
- 结果：
  - 按主键 s_suppkey 分组检查 `s_suppkey → s_name` 时，优化器把分组整个消掉，`COUNT(DISTINCT s_name)` 被改写成逐行的 `CASE WHEN s_name IS NOT NULL THEN 1 ELSE 0 END > 1`，因为每个主键值只有一行；
  - 按 s_name（金表上无唯一约束）分组则是真正的 `HASH GROUP BY`，结果 0 违例；
  - 第 3 章 Q18 中，会话开启 `ONLY_FULL_GROUP_BY` 后，`GROUP BY n_nationkey` 却 SELECT n_name，仍报 1055（E12）。
- 分析：
  - 键就是"决定全部属性"的函数依赖：主键、候选键声明的是"键 → 所有列"，这是 DBMS 唯一能直接声明的一类函数依赖。
  - 一般的函数依赖（如 P_BRAND → P_MFGR）**无法声明**，只能通过规范化（把它变成某张表的键）、CHECK 或触发器间接保证。
  - 依赖在 DBMS 中扮演两种角色：
    1. 作为**约束**：保证数据正确；
    2. 作为**优化器的已知事实**：主键短路分组（E10）、外键消除反连接（E3）、主键 → 其余列的聚集化简（本节）。
  - OB 在优化时会利用"主键 → 其余列"，但在 `ONLY_FULL_GROUP_BY` 的合法性检查里不认这条依赖（E12），两处的处理并不一致。
- 与指导书差异：指导书 §2.4.1.1 说"主键、候选键、外键约束都属于函数依赖"，其中外键不是函数依赖（见 4.12）。

### 4.15 触发器 1：插入查重（1442 与暂存表方案）
- 需求理解：插入时若主键已存在，就用新值覆盖已有元组（或先删后插），否则直接插入。
- SQL：`sql/exp04/t5a_dedup_naive_err.sql`（直觉写法）、`t5b_dedup_stage.sql`（可行方案）。表 `e04_part`（part 的副本，4 万行）。
- 结果：
  - **直觉写法**：在 `BEFORE INSERT ON e04_part` 里 `DELETE FROM e04_part WHERE p_partkey = NEW.p_partkey`。
    - 插入重复主键 1 报 `ERROR 1442 (HY000): Can't update table 'e04_part' in stored function/trigger because it is already used by statement which invoked this stored function/trigger.`；
    - **插入全新主键 40001 也报 1442**；
    - 改成 UPDATE 本表的写法同样报 1442；
    - 表仍是 40000 行，数据不变。不加触发器时，重复主键直接报 1062。
    - 日志：`logs/exp04/t5a_dedup_naive_err.log`。
  - **暂存表方案**：应用向 `e04_part_stage`（自增代理主键，可接收重复的 p_partkey）插入，`AFTER INSERT` 触发器对 e04_part 执行 `INSERT … ON DUPLICATE KEY UPDATE`（`logs/exp04/t5b_dedup_stage.log`）：
    - S1 新主键 40001：e04_part 40000 → 40001 行；
    - S2 重复主键 1：仍是 40001 行，零件 1 被覆盖（名称、品牌、价格 999.99、备注 `s2 overwrite`）；
    - S3 一条语句插两行（新 40002 + 重复 2）：40002 行，零件 2 被覆盖，触发器逐行执行；
    - 与金表按主键对照：只多出 40001、40002，只有 1、2 两行被改。
  - `SHOW TRIGGERS` 与 `information_schema.TRIGGERS` 留证：`AFTER INSERT`、`ROW`，`character_set_client = utf8mb4`（用 run_sql.sh 创建）。
- 分析：
  - MySQL/OB 的限制是：**触发器不能修改触发它的那张表**。违反时整条语句失败，与是否真有重复无关，所以"在触发器里自己查重自己"的思路行不通。
  - 绕开的办法是让触发器改**另一张表**：写入暂存表，由触发器维护目标表。代价是多一张表，应用的写入目标也要改。
  - 实际应用中，同样的需求直接用原生语句更简单（4.16）。
- 与指导书差异：指导书只给了实验 2 的示例。它说"由于触发器中禁止增删改操作的嵌套使用"，不准确：禁止的只是修改触发表本身，修改其他表是允许的（暂存表方案、指导书自己的实验 2 都在改其他表）。

### 4.16 原生查重语句对照：INSERT … ON DUPLICATE KEY UPDATE 与 REPLACE
- 需求理解：比较两条原生"插入查重"语句的语义差异，看它们与触发器、外键的交互。
- SQL：`sql/exp04/t5c_odku_vs_replace_err.sql`。在 e04_part 上建 3 个审计触发器（AFTER INSERT / UPDATE / DELETE 写入 e04_part_audit），以及引用 e04_part 的两张子表：`e04_part_child_r`（RESTRICT，引用零件 5）、`e04_part_child_c`（ON DELETE CASCADE，2 行引用零件 6）。
- 结果（`logs/exp04/t5c_odku_vs_replace_err.log`）：

  | 用例 | 语句 | 回显 | 审计记录 | 外键 |
  |---|---|---|---|---|
  | O01 | ODKU，已有主键 3 | 2 rows affected | U | — |
  | O02 | ODKU，新主键 40003 | 1 row affected | I | — |
  | O03 | ODKU，已有主键 3，值相同 | 0 rows affected | 无 | — |
  | O04 | ODKU，主键 5（被 RESTRICT 子表引用） | 2 rows affected | U | 允许 |
  | R01 | REPLACE，已有主键 4 | 2 rows affected | **D 然后 I** | — |
  | R02 | REPLACE，新主键 40004 | 1 row affected | I | — |
  | R03 | REPLACE，主键 5（被 RESTRICT 子表引用） | `1451 Cannot delete or update a parent row` | 无 | 删除被拦住 |
  | R04 | REPLACE，主键 6（被 CASCADE 子表引用） | 2 rows affected | D 然后 I | **子表 2 行被连带删除**（2 → 0） |
- 分析：
  - ODKU 是"原地更新"，对应指导书的第一种语义（修改已有元组）。REPLACE 是"先删后插"，对应第二种语义。
  - REPLACE 的副作用：
    1. 会触发 DELETE 触发器；
    2. 被 RESTRICT 外键引用的行无法 REPLACE；
    3. 被 CASCADE 外键引用时，子表记录会被**静默删除**，回显只有 2 rows affected。
  - 所以有外键的表做"存在则更新"，应优先用 ODKU。
- 与指导书差异：指导书没有提原生语句（属于本章扩展）。

### 4.17 触发器 2：发货日期校验
- 需求理解：向 LINEITEM 插入一行，或修改现有行的日期时，要求发货日期不晚于预计到达日期和实际到达日期，否则拒绝（"回滚"）。
- SQL：`sql/exp04/t5d_lineitem_setup.sql`（存量统计、建子集副本、建两个触发器）、`t5d_lineitem_err.sql`（用例）。触发器核心：
  ```sql
  CREATE TRIGGER trg_e04_lineitem_bi_dates BEFORE INSERT ON e04_lineitem FOR EACH ROW
  BEGIN
    DECLARE msg VARCHAR(200);
    IF NOT (NEW.l_shipdate <= NEW.l_commitdate AND NEW.l_shipdate <= NEW.l_receiptdate) THEN
      SET msg = CONCAT('insert rejected (key ', NEW.l_orderkey, ',', NEW.l_linenumber, '): need ship<=commit and ship<=receipt, got ship=', …);
      SIGNAL SQLSTATE '45000' SET MESSAGE_TEXT = msg;
    END IF;
  END
  ```
  BEFORE UPDATE 触发器同理，但只在三个日期之一**被修改**时才检查（用 `<=>` 比较 NEW 与 OLD）。
- 结果：
  - 存量（读金表）：l_shipdate > l_commitdate **903703 行（75.31%）**，l_shipdate > l_receiptdate 0 行（与基线 A8 / A9 一致）。副本只取 `l_orderkey <= 3000` 的 3030 行，其中 2278 行违反规则，**两个触发器照样建成**。
  - 用例（`logs/exp04/t5d_lineitem_err.log`）：

    | # | 操作 | 结果 |
    |---|---|---|
    | L01 | 合法 INSERT (3001,1)：发货 01-02、预计 01-03、实际 01-04 | 成功 |
    | L02 | 非法 INSERT（指导书的例子：发货 01-02，预计、实际都是 01-01） | `ERROR 1644 (45000): insert rejected (key 3001,2): need ship<=commit and ship<=receipt, got ship=2020-01-02 commit=2020-01-01 receipt=2020-01-01` |
    | L03 | 非法 INSERT：只违反"不晚于实际到达" | 1644 |
    | L04 | 一条语句插两行（一行合法、一行非法） | 1644，**两行都没有插入** |
    | L05 / L06 | 合法 / 非法 UPDATE 发货日期 | 成功 / 1644（原值 2019-12-30 不变） |
    | L07 | 存量违规行 (1,1) 只改备注 | 成功（日期未动，不检查） |
    | L08 | 存量违规行 (1,1) 发货日期 +1 天，仍然非法 | 1644 |
    | L09 | 存量违规行 (1,1) 发货日期改为预计到达日期 | 成功（修复成合法行） |
    | L10 | 订单 3 共 6 行：第 1 行改成非法，其余 5 行改成合法 | 1644，**6 行都不变** |

    最终 3031 行（只多出 L01 一行）。
- 分析：
  - SIGNAL 让触发器能像约束一样拒绝操作，并给出自定义消息（可以带主键和实际值，比 3819 的"check constraint violated"好定位）。
  - 拒绝是**语句级**的：多行语句里只要一行违规，整条都不生效（L04、L10），与 CHECK 一致。
  - BEFORE UPDATE 触发器的设计取舍：如果每次更新都检查，存量违规行（占 75%）的任何列都改不了，例如改备注也会被拒；只在日期被修改时检查，既符合题意"修改发货日期时"，又不会挡住无关的维护。
  - 只靠 BEFORE INSERT/UPDATE 两个触发器就够了，不需要额外的副本表。
- 与指导书差异：
  - 指导书的实现不是"拒绝"：它在 lineitemcopy1_new 上定义触发器，满足条件时才**复制到另一张表** lineitemcopy1，不满足时什么也不做。结果非法数据照样写入了 _new 表（指导书自己也写了"发现数据插入到了 lineitemcopy_new 表中"），与题目"如果不合法，回滚"不符。正确做法是 SIGNAL 拒绝。
  - 触发器名 `updata_trig_before` 有拼写错误；"PCI 新值为 2020-02-01"是 TD-LTE 遗留；`select * from lineitemcopy1_new(lineitemcopy1)` 是伪语法。

### 4.18 CHECK 与触发器：同一条规则为什么只能用触发器
- 需求理解：把日期规则声明成表级 CHECK，与触发器对比。
- SQL：`sql/exp04/t5e_check_vs_trigger_err.sql`。
- 结果（`logs/exp04/t5e_check_vs_trigger_err.log`）：
  - 在 e04_lineitem 上 `ADD CONSTRAINT ck_e04_lineitem_dates CHECK (l_shipdate <= l_commitdate AND l_shipdate <= l_receiptdate)`：报 **`ERROR 3819 (HY000): check constraint violated`**（存量 2277 行违规，L09 修好了 1 行），约束没有建立；两个触发器仍在。
  - 只取合法行建 `e04_lineitem_clean`（754 行）后，同样的 CHECK 加上了。之后非法插入报 `3819`（不是触发器的 1644），合法插入成功。
  - `CREATE TABLE … LIKE` 不复制触发器（新表上 0 个）。
- 分析（本章最重要的结论）：
  1. **触发器只约束增量**：它在 INSERT / UPDATE 发生时检查，不回溯存量，所以存量里 75% 的违规数据不妨碍它建立。
  2. **CHECK 是声明式的**：它断言表里每一行都满足条件，所以加约束时要全量校验，存量违规就加不上（3819）。
  3. **要用 CHECK，必须先清洗存量**。本数据的发货、预计到达日期是独立随机生成的（A8），这条业务规则在存量上大面积不成立，只能用触发器管住新数据。
  - 选型原则：规则对全部数据都应成立、且能在单行内判断的，用 CHECK（声明式、优化器可见、不会被绕过）；只对新数据生效、需要查其他表、或需要自定义报错的，用触发器。
- 与指导书差异：指导书没有讨论 CHECK 与触发器的取舍。

### 4.19 触发器 3：余额 < 50 的客户不能下单
- 需求理解：向订单表插入新订单时，若该客户账户余额 < 50，则拒绝。
- SQL：`sql/exp04/t5f_orders_balance_err.sql`。e04_orders 由 LIKE 建成（空表、只有主键、没有外键）。触发器用 `SELECT c_acctbal INTO v_bal FROM customer WHERE c_custkey = NEW.o_custkey`（只读金表 customer）。数据中余额 < 50 的客户有 2924 个，恰好等于 50 的没有。
- 结果（`logs/exp04/t5f_orders_balance_err.log`）：

  | # | 版本 | 客户 | 结果 |
  |---|---|---|---|
  | B01 | v1 | 11（余额 −272.60） | `1644 order rejected: customer 11 balance -272.60 < 50` |
  | B02 | v1 | 29181（50.28，≥ 50 中最接近 50 的） | 成功 |
  | B03 | v1 | **99999（不存在）** | **成功**，孤儿订单进入 e04_orders；`SHOW WARNINGS` 为空 |
  | B04 | v2 | 99998（不存在） | `1644 order rejected: customer 99998 not found` |
  | B05 | v2 | 11 | 1644 |
  | B06 | v2 | 29181 | 成功 |
  | B07 | — | UPDATE 已有订单的 o_custkey 为 11 | **成功**（没有 UPDATE 触发器） |
- 分析：
  - v1 的漏洞：查不到客户时 `v_bal` 保持 NULL，`NULL < 50` 的结果是 UNKNOWN，不为真，于是放行。e04_orders 又没有外键，孤儿订单就进来了。v2 显式处理 `v_bal IS NULL`，补上了"客户必须存在"。
  - 这说明触发器与外键要分工：引用完整性应交给外键，触发器只管外键表达不了的业务规则。没有外键时，触发器必须自己处理"查不到"的情况。
  - B07 说明触发器只管它声明的那类事件：只写了 BEFORE INSERT，就挡不住通过 UPDATE 把订单改到余额不足的客户名下。完整的方案还需要 BEFORE UPDATE 触发器。还有一个更根本的问题：客户余额变化后，已有订单不会被重新检查。这类跨表、随时间变化的规则，本质上更接近"断言"。
- 与指导书差异：指导书只给了实验 2 的示例，实验 3 没有示例。

### 4.20 断言（ASSERTION）
- 需求理解：指导书 §1.1 的实验目的提到"断言"。SQL 标准用 `CREATE ASSERTION` 声明跨表约束。
- SQL：`t5f_orders_balance_err.sql` 的 A01：`CREATE ASSERTION ck_customer_balance CHECK (NOT EXISTS (SELECT * FROM customer WHERE c_acctbal < -1000))`。
- 结果：`ERROR 1064 (42000)` 语法错误，出错位置在 `ASSERTION ck_customer_balance …`。
- 分析：OB（与 MySQL 一样）不支持断言。替代方案：单表、单行可判断的规则用 CHECK；跨表或依赖其他行的规则用触发器（如 4.19），要覆盖所有会破坏规则的 DML 路径；也可以在应用层或定期核查 SQL 中检测。
- 与指导书差异：指导书目的里提到断言，但正文没有任何断言实验。

### 4.21 收尾：触发器与副本的清理
- 需求理解：本章建立的触发器和副本，在阶段结束前必须显式清理（通用约定 D5），金表必须完好。
- SQL：`sql/exp04/t9_cleanup_triggers.sql`；随后执行 `bash scripts/clean_copies.sh` 和 `bash scripts/check_gold.sh`。
- 结果：
  - 清理前有 7 个触发器（part_stage 1 个、part 审计 3 个、lineitem 2 个、orders 1 个），逐个 `DROP TRIGGER` 后，`SHOW TRIGGERS` 返回 Empty set，`information_schema.TRIGGERS` 计数为 0（`logs/exp04/t9_cleanup_triggers.log`）；
  - `clean_copies.sh` 按外键依赖逆序删除了 13 张 e04_ 表（`logs/misc/clean_copies.log`）；
  - `check_gold.sh` → **PASS**（47 项，12:00:12）；库内剩 8 张金表、0 个视图、0 个触发器；全局参数 `ob_query_timeout`、`sql_mode`、`foreign_key_checks` 未改。
- 分析：先删触发器、再删表，触发器清理就有了明确的留证。若残留日期校验触发器，后续阶段往 lineitem 副本插入数据时可能被意外拒绝。金表基线本身就包含"触发器 0"这一项，也会兜底发现残留。
- 与指导书差异：指导书建议"完成每项实验后将改动的表清空再重新导入"；本章一律在副本上操作，用完删除，金表始终不动。

## 5 问题与处理
1. **外键消除在 e04 表上没有发生**（4.4）：起初以为与 E3 矛盾，于是做了 6 张探针表逐一对照。查明原因是子表上含函数或 CAST 的 CHECK；外键的内部标志完全相同。这是新的 OB 行为，已记入 ENV §11。
2. **触发器用例的列顺序写错**：第一次运行 t5d 时，INSERT 按 (orderkey, linenumber, …) 写了值，而 lineitem 的列序是 (orderkey, partkey, suppkey, linenumber, …)。结果几条用例同时撞了主键，不符合"每条只违反一种约束"。改为显式列清单后重跑，日志是重跑后的版本。SIGNAL 消息的措辞也同时改清楚了（规则是"两个条件都要满足"）。
3. **SET NULL 用例 N02 的含义变了**（4.11）：N01 建外键失败后表上没有外键，N02 实际演示的是"无外键时删除父行留下孤儿"，事务已回滚。如实记录，没有删改日志。
4. **新发现数据偏离**：s_address 全表只有一个值 `0000000000`（4.1），建议补进基线 §2。
5. 没有修改任何全局参数；sql_mode 等只在会话里看，没有改。

## 6 小结要点【待本人改写】（对应指导书 §1.4：重要问题 / 如何处理 / 收获 / 建议）
- **重要问题**：
  - 发货日期规则在存量上 75% 不成立，CHECK 加不上（3819），只能用触发器管增量；
  - 触发器不能改触发它的表（1442），查重触发器只能借助暂存表；
  - 用查询验证约束时会被优化器短路，必须在加约束之前验证，或用 `+0` 并看执行计划。
- **如何处理**：
  - 每个实验先写出预期（错误码、受影响行数），再执行、再与金表按主键对照；
  - 遇到与预期不符的现象（外键消除失效）就做最小化对照实验，定位原因。
- **收获**：
  - 约束是"声明式"的，管全部数据，在语句级生效；触发器是"过程式"的，只管它声明的事件和新数据；
  - 外键的三种动作分别是拒绝、跟随、置空；回显行数不包含级联部分；
  - 候选键 = UNIQUE + NOT NULL；
  - 函数依赖只能被数据证伪，右侧为常数时"成立"毫无意义；
  - 约束同时是优化器的已知事实。
- **建议**：
  - 指导书应修正：PostgreSQL 语法、级联"虽然违反但成功"的说法、日期触发器"复制而非拒绝"的实现、TD-LTE 遗留字段名；
  - 可以增加"CHECK 与触发器对比""REPLACE 与外键"这类对照实验，比单纯验证报错更能说明问题。

## 附 A 指导书 04 勘误表

| # | 位置 | 指导书原写法 | 问题 | 本报告的做法 | 实测依据 |
|---|---|---|---|---|---|
| 1 | §2.1.1.1 属性表 | L_PARTKEY、L_SUPPKEY 各自标"外键" | 实际是复合外键 (l_partkey, l_suppkey) → PARTSUPP（第 2 章 P1 所建） | 在 SUPPLIER 上做约束分析 | `logs/exp02/03_constraints.log` |
| 2 | §2.1.1.2 步骤 1 | 副本外键 `REFERENCES PART / SUPPLIER`（指向原表） | 副本引用金表会挡住重建；且与复合外键不符 | 副本只引用副本（e04_nation1） | `t1b` |
| 3 | §2.1.1.2 步骤 2 | `alter table … alter column … set not null` | PostgreSQL/openGauss 语法，OB 报 1064；紧接着的例子又用 MODIFY | `MODIFY 列 类型 NOT NULL` | `t1_err.log` |
| 4 | §2.1.1.2 候选键示例 | `unique (L_ORDERKEY, L_LINENUMBER, L_PARTKEY)` | 包含主键，是超键而非候选键（不极小） | 候选键取 s_name | `t1a`、`t1c` |
| 5 | §2.2.1.2 | `Group by l_orderkey, l_linenumber Having count(*)>1` 验证主键 | 表已有主键时被优化器短路（0 s，不读数据），不是真正的验证 | 加约束前验证，或 `+0` 并 EXPLAIN | `t1c` ⑤、`t2` 0 |
| 6 | §2.2.1.2 | `where l_orderkey is null and l_linenumber is null` | 任一主属性为空即违反，应为 OR | 用插入 / 更新为 NULL 验证（1048） | `t2` C01/C04 |
| 7 | §2.2.2.2 | 插入 (1,…,2,…,null,…) | 同时违反主键重复与非空，只报 1048，结论不清 | 每条用例只违反一种约束 | `t2` C19 |
| 8 | §2.3.1.1 | "取值是否都出现在 ORDERS 表的 C_CUSTKEY 列中" | 应为 CUSTOMER 表 | — | — |
| 9 | §2.3.1.2 | orderscopy1 建表时已声明外键，之后再用 NOT IN 查违例、再 add 外键 | 检查毫无意义（外键已保证）；重复建外键；customercopy1 外键指向金表 nation | 先建无外键副本 → 查违例 → 5785 → 修复 → 加外键 | `t3a`～`t3c` |
| 10 | §2.3.1.3 | 先给出级联定义，再给非级联 | 顺序与"先非级联、再删除并改建级联"相反 | 先 RESTRICT 矩阵，再 CASCADE | `t3d`、`t3e` |
| 11 | §2.3.1.4 | `whereO_CUSTKEY`、`values(… 'x'`（缺右括号）、`’O’`、`’ 5-LOW’`（弯引号且带前导空格） | 语法错误或数据有误 | — | — |
| 12 | §2.3.1.4 | 级联下"虽然违反了外键约束，但执行成功" | 级联动作使约束仍然成立，并未违反 | 用前后计数证明子表跟随 | `t3e` K03/K04 |
| 13 | §2.3.1.4 | "N_SECTOR_ID 的值会跟着改成 30005" | TD-LTE 遗留，应为 O_CUSTKEY | — | — |
| 14 | §2.3.2 | `drop constraint FK_O_CUSTKEY` | 属于 MySQL 8.0.19+ 语法；OB 4.2.1 两种语法都可用 | 两种都测 | `t3e` K01/K02 |
| 15 | §2.4.1.1 | "主键、候选键、外键约束都属于函数依赖" | 外键是包含依赖，不是函数依赖 | — | — |
| 16 | §2.4.1.1 E.g. | `select P_BRAND, T1.P_MFGR, …` | P_BRAND 有歧义：`ERROR 1052` | `T1.p_brand` | `t4_err.log` |
| 17 | §2.4.1.2 | `select max(a) … from( … )` 缺派生表别名 | MySQL 报 1248，**OB 放行**（E11） | 加别名并注明差异 | `t4_fd.log` ①-d |
| 18 | §2.5.1.2 | "由于触发器中禁止增删改操作的嵌套使用" | 只禁止修改触发表本身（1442），修改其他表可以 | 暂存表方案 | `t5a`、`t5b` |
| 19 | §2.5.1.2 实验 2 | 触发器满足条件时才复制到另一张表 | 非法数据仍写入原表，不是"回滚"；题目要求拒绝 | BEFORE 触发器 + SIGNAL（1644） | `t5d_lineitem_err.log` |
| 20 | §2.5.1.2 | `updata_trig_before`、"PCI 新值"、`select * from lineitemcopy1_new(lineitemcopy1)` | 拼写错误、TD-LTE 遗留、伪语法 | — | — |
| 21 | §1.1 | 实验目的提到"断言" | OB 不支持 `CREATE ASSERTION`（1064），正文也无断言实验 | 记录报错并给替代方案 | `t5f` A01 |
| 22 | §2.4（总体规划 §5 已登记） | 派生表无别名 | 同 #17 | 同 #17 | 同 #17 |

## 附 B 截图清单
见 `evidence/SCREENSHOTS_TODO.md` 第 4 章：
- S4-1：两种建约束方式的结构对比；
- S4-2：T2 违规用例的报错汇总；
- S4-3：5785 与加外键前后的检测计划；
- S4-4：级联前后计数；
- S4-5：外键消除与 CHECK 的对照探针；
- S4-6：函数依赖判定；
- S4-7：1442；
- S4-8：1644 与多行语句；
- S4-9：CHECK 3819 与触发器建成的对照；
- S4-10：余额触发器与不存在客户的漏洞。
