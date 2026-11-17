# 第9章 事务管理（对应指导书 08《OceanBase 事务管理》v1.0）

> 素材来源：单会话实验 `sql/exp09/t*_*.sql` → `logs/exp09/` 同名 `.log`（run_sql.sh）；多会话实验由编排器 `scripts/txn_harness.py` 执行 `scripts/txn_scenarios.py` 中的步骤表，每个场景输出 `logs/exp09/<场景>.md`（时序表 + 人工复现步骤）、`logs/exp09/<场景>.log`（原始结果）和 `sql/exp09/<场景>_session1.sql / _session2.sql / _monitor.sql`（两三个终端人工复现用）。本章所有数字都能在这些文件里找到；多会话场景最终一轮统一由 harness 1.1 于 13:01～13:04 重跑生成（`t2_commit_rollback` 13:04 补跑，见 §5）。

## 1 实验目的
1. 掌握 OceanBase 的两种事务运行模式（自动提交 / 显式事务）与事务控制语句（START TRANSACTION、COMMIT、ROLLBACK、SAVEPOINT），理解单事务与串行事务的原子性。
2. 弄清"语句失败"对事务的影响范围：哪些错误只回滚该语句、哪些错误使整个事务失效；DDL 与事务的关系（隐式提交）。
3. 通过并发事务实验观察 RC / RR / SERIALIZABLE 下的脏读、不可重复读、幻读、丢失修改与写偏斜，理解 OB 基于多版本快照的隔离实现。
4. 观察 OB 的加锁信息（GV$OB_LOCKS）、锁粒度与锁模式，区分锁等待超时与死锁，验证死锁检测的牺牲者选择规则。
5. 了解 OB 的物理备份（数据备份 + 日志归档）与恢复架构，完成一次租户全量备份。

## 2 实验环境
OceanBase CE 4.2.1.7（Docker 单机 mini 模式，容器 `oblab`），业务租户 `test`（MySQL 模式，默认隔离级别 READ-COMMITTED），库 `tpch_2024212936`；单会话实验用容器内 obclient（`-c -vvv -t --unbuffered`）；多会话实验用宿主机 Python 3.13 + **PyMySQL 1.2.4**（`lab/.venv`，`requirements.txt`），连接一律 `autocommit=True`、事务一律显式 `START TRANSACTION`。会话默认超时：`ob_query_timeout=10 s`、`ob_trx_lock_timeout=-1`、`ob_trx_timeout=ob_trx_idle_timeout=86400 s`（`logs/exp09/t12_lock_params.log`）。详见 `ENV.md` §1～§4、§12。

## 3 实验内容与要求
指导书 §1.3："完成全部实验内容（1～7）"，"选择 TPC-H 中不同的关系表"。本章逐项完成，并加做 §2.4 备份（恢复做可行性评估）。取舍与约定：
- **换表**：指导书示例全用 partsupp，而本数据 `ps_availqty` 全为 1（基线 A5），示例在 partsupp 上整体退化。本章主用 `e09_supplier.s_acctbal`（T1、T7、T9～T11）与 `e09_customer.c_acctbal`（T2、T4、T8），保存点与语句失败用 `e09_part`（指导书 §2.1.5/2.1.6 点名 part），DDL 实验用小表 `e09_nation`（25 行，DDL 快）。四张副本由 `sql/exp09/t0_setup.sql` 以 `CREATE TABLE … LIKE` + `INSERT … SELECT` 建立，行数与整行校验和与金表一致（supplier 4264789146345、customer 64659130927079、part 85862315996157、nation 54858902867），只有主键、没有外键与触发器（`logs/exp09/t0_setup.log` ①②）。阶段末已用 `bash scripts/clean_copies.sh` 全部删除（`logs/misc/clean_copies.log`），之后 `check_gold.sh` 47 项 PASS；本章没有建触发器与视图。截图需要时按 SCREENSHOTS_TODO 第 9 章的说明临时重建。
- **多会话编排**：每个并发场景由 harness 驱动 2～3 个连接（s1=窗口1、s2=窗口2、mon=窗口3 监控），预期阻塞的语句放在线程里，主线程等待指定秒数后记录"仍阻塞"再驱动另一会话；每步记录客户端时间、服务端 `NOW(6)`（语句前后各一次，由旁路连接取，不进入被测事务）、结果与阻塞时长；每个会话开头记录 `CONNECTION_ID / @@autocommit / @@transaction_isolation`。每个场景开头把用到的 e09_ 行按金表重置，结束时所有会话 ROLLBACK 并断开。
- **隔离级别取证**：除了会话变量，还用 `oceanbase.GV$OB_TRANSACTION_SCHEDULERS`（test 租户可查）读服务端为**当前事务**登记的 `isolation_level` 与 `snapshot_version`——这比变量更直接（见 4.7）。
- **超时规则**：持锁方一律先 `SET ob_query_timeout = 120000000`（任务卡预探结论 5）；等待方按实验目的单独设。
- **备份**放在本阶段最后、其余内容提交之后执行（4.19）。

## 4 实验步骤与结果

### 4.0 公共说明
- 单会话 `*_err.sql` 用 `run_sql.sh -f` 运行，以日志中的 ERROR 行为准；obclient 的 ERROR 行出现在出错语句回显的紧上方。
- 多会话时序表的读法：`#` 列中 `12` 表示步骤 12 发出，`12…` 表示主线程探测到它仍阻塞，`12↩` 表示它返回；"NOW(6) 前/后"是服务器时钟；阻塞时长同时给出客户端 `perf_counter` 与服务端 NOW(6) 差。
- harness 的"预期"列来自指导书 §1.2.3 的预测或任务卡预测，实测不符标 ✘；最终一轮 44 个场景全部 0 ✘（每份 `.log` 末行 `-- checks`）。
- 余额基准（金表）：supplier 1 = 5755.94、2 = 4032.68、3 = 4192.40、4 = 4641.08；customer 100 = 9889.89。

### 4.1 T1 违反 CHECK 的 UPDATE（指导书 §2.1.1）
- 需求理解：`e09_supplier` 加 `CHECK (s_acctbal >= -1000)`；Step1 查负余额行 → Step2 这些行减 100（部分越界）→ Step3 再查。分别以自动提交和显式事务执行。P3 已证明 CHECK 违例是**语句级**回滚（`notes/exp04.md` 4.6），本节重点是显式事务：失败语句之前的修改是否保留、事务是否存活、COMMIT / ROLLBACK 各留下什么。
- SQL：`sql/exp09/t1_check_update_err.sql`（单会话，`-f`）。
- 结果（`logs/exp09/t1_check_update_err.log`）：
  - 负余额 **198** 行，合计 −101701.13，行级校验和 429359251554；减 100 后越界的 **21** 行（−990.13～−905.25）。与基线 §3"198 行中 21 行越界"一致。
  - (1) 自动提交：UPDATE 报 `ERROR 3819 (HY000): check constraint violated`；Step3 计数、合计、校验和与 Step1 完全相同，**0 行被改**。对照：只改不越界的 177 行，合计变为 −119401.13（少 17700 = 177×100），回滚后复原。
  - (2a) 显式事务 + COMMIT：B1 先把 1 号 +1（5756.94）→ 越界 UPDATE 报 3819 → B3：负余额行不变、1 号仍是 5756.94 → B4：本会话的 `tx_id = 1040011`、`state = EXPLICIT_ACTIVE`，与失败前**同一个事务** → 继续把 2 号 +2 → COMMIT。提交后（已无事务）1 号 5756.94、2 号 4034.68，负余额行 198 / −101701.13 / 429359251554 不变。
  - (2b) 显式事务 + ROLLBACK：1 号 +10、越界 UPDATE（3819）、2 号 +20 → ROLLBACK 前 5766.94 / 4054.68 → ROLLBACK 后回到 5756.94 / 4034.68。
  - (2c) 指导书写法 `start transaction; … end;`：`END` 报 `ERROR 1064`；之后本会话仍有活动事务（scheduler 1 行）、自己看得到未提交的 5856.94；需显式 ROLLBACK 才结束（回到 5756.94）。
  - 最后按金表复原 1、2 号，e09_supplier 整表校验和 = 金表 4264789146345。
- 分析：
  - CHECK 违例只撤销**这一条语句**的全部效果（多行语句里只要一行越界，整条语句一行都不改），事务本身不受影响：之前成功的语句仍在，之后还能继续执行，最后由 COMMIT / ROLLBACK 决定全部成功语句的去留。
  - 所以"原子性"有两个层次：**语句的原子性**由 DBMS 自动保证；**事务的原子性**要靠应用在出错后主动 ROLLBACK——如果出错后照样 COMMIT（如 2a），落库的是"部分成功"的结果。
  - 这回答了指导书自相矛盾的两处：§2.1.1 分析称"事务执行的话，则是整个事务回滚"，§2.1.6 称"只会让执行失败的语句无效"——**§2.1.6 对**。指导书 §2.1.1 的现象（ROLLBACK 后数据没变）是因为它最后执行了 ROLLBACK，而不是因为错误导致整个事务回滚。
- 与指导书差异：
  - §2.1.1 用 `end;` 结束事务——`END` 不是 MySQL/OB 的事务语句（1064），事务并未结束；
  - §2.1.1 分析"整个事务回滚"错误（见上，勘误 #3）；
  - 指导书在 partsupp 上做，本数据 availqty 全为 1，条件 `< 10` 会命中全部 160000 行且全部越界，无法体现"部分行越界"；换到 supplier。

### 4.2 T2 两种模式下的 COMMIT / ROLLBACK（指导书 §2.1.2）
- 需求理解：对一个键区间"查询 → 更新 → 查询"组成事务 T1，分别以 COMMIT、ROLLBACK 结束，再以独立会话查询验证；对比自动提交模式；另演示 `SET autocommit = 0` 后不提交就断开。区间自选 `c_custkey ∈ [100, 109]`（10 个客户，余额各 +100，合计便于核对）。
- SQL：场景 `t2_commit_rollback`（`scripts/txn_scenarios.py`；人工复现 `sql/exp09/t2_commit_rollback_session1.sql` / `_session2.sql`）。
- 结果（`logs/exp09/t2_commit_rollback.md`）：
  | 阶段 | s1（T1）看到的合计 | s2（独立会话）看到的合计 |
  |---|---|---|
  | 基准 | 44429.76 | — |
  | (a) UPDATE 后、COMMIT 前 | 45429.76 | 44429.76（看不到） |
  | (a) COMMIT 后 | — | **45429.76** |
  | (b) UPDATE 后 | 46429.76 | — |
  | (b) ROLLBACK 后 | 45429.76 | **45429.76**（仍是 (a) 的结果） |
  | (c) 自动提交 UPDATE 后 | — | **46429.76**（立即可见） |
  | (c) 再执行 ROLLBACK | — | 46429.76（无效果） |
  | (d) `SET autocommit = 0`（`@@autocommit` = 0）后 UPDATE | 47429.76 | 46429.76；服务端：s1 的事务 `IMPLICIT_ACTIVE` |
  | (d) s1 断开连接（未提交） | — | 46429.76；1 s 后 s1 的事务条目消失 |
- 分析：
  - COMMIT 使事务内的修改对其他会话可见并持久化；ROLLBACK 撤销本事务的全部修改；自动提交模式下每条语句结束即提交，之后的 ROLLBACK 无事可做。
  - `SET autocommit = 0` 在 OB 4.2.1.7 上**可以设置成功**：之后的第一条 DML 隐式开启事务（服务端状态 `IMPLICIT_ACTIVE`，区别于 START TRANSACTION 的 `EXPLICIT_ACTIVE`），不提交就断开连接，事务被回滚、修改丢失。
  - 断开后立刻（6 ms 内）查服务端事务表，s1 的条目仍在，1 s 后消失：服务端对断开连接的清理是异步的（第一轮恰好查到 0，最终一轮查到 1，见 §5）。
- 与指导书差异：
  - §1.2.1 称"现版本的 OceanBase 暂时不提供关闭自动提交的功能……set autocommit=0 关闭失败"——实测可以关闭（勘误 #1）；
  - §2.1.2 结果描述混入"将 EARFCN 更新为 38950"（TD-LTE 实验遗留文字）。

### 4.3 T3 DDL 与事务（指导书 §2.1.3）
- 需求理解：显式事务中执行 `ALTER TABLE … DROP / ADD COLUMN`、`CREATE TABLE`、`DROP TABLE`，以 COMMIT / ROLLBACK 结束，看 DDL 是否受影响；关键对照：`START TRANSACTION; UPDATE …; ALTER TABLE …; ROLLBACK;` 中的 UPDATE 是否被 DDL 隐式提交。
- SQL：场景 `t3_ddl_commit`、`t3_ddl_rollback`、`t3_create_drop_table`、`t3_ddl_implicit_commit`（e09_nation，每个场景开头重建）。
- 结果：
  - DROP + ADD COLUMN（`logs/exp09/t3_ddl_commit.md`、`t3_ddl_rollback.md`）：DROP COLUMN 执行后另一会话立刻查不到该列（`information_schema` 计数 0，查该列报 `ERROR 1054`）；以 COMMIT 或 ROLLBACK 结束，结果**完全相同**：同名列存在，但 25 行的 `n_comment` **全部为 NULL**——原数据随 DROP 丢失。DROP COLUMN 耗时约 1.17 s，ADD COLUMN 约 0.08～0.16 s。
  - CREATE / DROP TABLE（`t3_create_drop_table.md`）：`START TRANSACTION; CREATE TABLE e09_t3_tmp …; INSERT …; ROLLBACK;` 之后表**和那一行**都在；`START TRANSACTION; DROP TABLE e09_t3_tmp; ROLLBACK;` 之后表已不存在（recyclebin=0，彻底删除）。
  - 隐式提交（`t3_ddl_implicit_commit.md`）：
    | 时刻 | s2 读 n_comment | s1 在服务端的事务 |
    |---|---|---|
    | UPDATE 之后、ALTER 之前 | 原值 | 1 个（EXPLICIT_ACTIVE） |
    | ALTER TABLE ADD COLUMN 之后 | **'T3 uncommitted update'** | **0 个** |
    | s1 ROLLBACK 之后 | 'T3 uncommitted update' | 0 个 |
- 分析：
  - DDL 在 OB 中先**隐式提交**当前事务，再以自己的事务执行并立即生效，所以 DDL 不能被回滚，DDL 之前的 DML 也随之被提交——之后的 ROLLBACK 对它们无效。
  - 隐式提交同时**结束了显式事务**：CREATE TABLE 之后的 INSERT 已在自动提交模式下执行，所以 ROLLBACK 连这条 INSERT 也撤不掉。
  - DROP 再 ADD 同名列不等于"撤销"：表结构看似复原，数据已经没了。生产中 DDL 前要备份，不要指望事务兜底。
  - DROP COLUMN 比 ADD COLUMN 慢一个数量级，与基线 D5"有的 DDL 是离线 DDL（要重组数据）"一致；4.13 会看到二者在并发下的不同表现。
- 与指导书差异：结论"DDL 不受 rollback、commit 影响"正确，但没有指出**DDL 会把事务里之前的 DML 一并提交**，也没有指出 DROP 掉的列数据不可恢复。

### 4.4 T4 多条 insert/delete（指导书 §2.1.4）
- 需求理解："查询 → 插入 → 删除插入的行 → 查询"分别以自动提交和显式事务执行，并观察插入后、删除前另一会话能否看到这行。条件自选 `c_acctbal < -990`（23 个客户），插入余额 −995.00 的新客户 30001。
- SQL：场景 `t4_insert_delete`。
- 结果（`logs/exp09/t4_insert_delete.md`）：两种方式 Step1、Step4 都是 **23 行 / −22866.19**。区别在中间状态：自动提交时插入立即提交，s2 在删除前看到 **24 行 / −23861.19**；显式事务中 s1 自己看到 24 行，s2 始终只看到 23 行，提交后仍是 23 行。
- 分析：指导书的结论"两次执行结果没有不同"只看了首尾。真正的差别是**隔离性**：自动提交下，"插入又删除"的过渡状态曾对其他会话可见（别人可能据此做出决定）；放进一个事务后，这组操作对外表现为一个整体，中间状态从未暴露。
- 与指导书差异：分析只比较了最终结果，没有观察中间状态；指导书示例的 partsupp 条件 `availqty < 10` 在本数据上命中全表。

### 4.5 T5 保存点（指导书 §2.1.5）
- 需求理解：在插入前、插入后、删除后设置保存点，分别回滚到不同点后 COMMIT 并验证；演示 RELEASE SAVEPOINT；演示指导书的 `SAVE TRANSACTION`。新行用主键 40001～40007 作标记（指导书用 P_SIZE = 300 作标记，但它在 §2.1.6 自己规定 p_size ∈ [1, 50]，300 是非法数据）。
- SQL：`sql/exp09/t5_savepoint_err.sql`（单会话，`-f`）。
- 结果（`logs/exp09/t5_savepoint_err.log`）：
  - (A) 指导书结构：插入 40001 → `SAVEPOINT sp` → 删除 40001（计数 0）→ `ROLLBACK TO SAVEPOINT sp`（40001 回来）→ COMMIT：40001 已插入。
  - (B) 三个保存点：sp0（插入前）→ 插 40002、40003 → sp1（插入后）→ 删 40001 → sp2（删除后）→ 改 40002 价格。回滚到 sp2 撤销了 UPDATE；回滚到 sp1 撤销了 DELETE（40001 回来）；再回滚到 sp2 报 `ERROR 1305 (42000): savepoint does not exist`（回滚到 sp1 时，其后的 sp2 已被删除）；回滚到 sp0 撤销两条 INSERT；再插 40004 后 COMMIT：最终 40001、40004。
  - (C) `RELEASE SAVEPOINT sp_r` 后再回滚到它报 1305；COMMIT 后 40005、40006 都在——RELEASE 只删除保存点，不撤销修改。
  - (D) `SAVE TRANSACTION sp_x` 与 `ROLLBACK sp_x` 都报 `ERROR 1064`；两条报错后事务仍在（40007 仍可见），ROLLBACK 后消失。
  - (E) 锁：事务中改 1 号、设 sp_lock、改 2 号，本会话在 GV$OB_LOCKS 中有两条 TR 行锁；`ROLLBACK TO SAVEPOINT sp_lock` 后只剩 1 号的行锁。
  - (F) COMMIT 后在新事务里回滚到旧保存点报 1305。
  - 清理后 e09_part 与金表校验和一致（85862315996157）。
- 分析：保存点把一个事务切成可单独撤销的几段：`ROLLBACK TO` 撤销该点之后的修改、**释放这些修改加的行锁**（E，与指导书 §1.2.5.5 一致），并删除该点之后的保存点，但事务继续；COMMIT / ROLLBACK 删除全部保存点。
- 与指导书差异：`SAVE TRANSACTION` / `ROLLBACK savepoint_name` 是 SQL Server 语法，MySQL/OB 应写 `SAVEPOINT` / `ROLLBACK TO [SAVEPOINT]`；P_SIZE = 300 超出它自己规定的取值范围；§1.2.1 (4)"回滚到不存在的保存点时返回以下错误"的截图缺失，实测为 1305。

### 4.6 T6 事务内某条语句失败（指导书 §2.1.6）与失败影响范围总表
- 需求理解：`e09_part` 加 `CHECK (p_size BETWEEN 1 AND 50)`，显式事务里依次插入 p_size = 30 与 60 → 60 失败 → COMMIT → 30 是否保存；变体主键重复。再把本章遇到的所有失败类型按"影响范围"归类，含需要两个会话才能构造的锁等待超时、死锁、语句超时、事务超时、空闲超时。
- SQL：`sql/exp09/t6_stmt_failure_err.sql`（单会话）；场景 `t6_stmt_timeout`、`t6_trx_timeout`、`t6_idle_timeout`；1205 / 1213 见 4.14、4.15。
- 结果：
  - 单会话（`logs/exp09/t6_stmt_failure_err.log`）：(A) 插 30 成功 → 插 60 报 3819 → 本会话 `tx_id` 前后都是 1044352、`EXPLICIT_ACTIVE` → COMMIT 后 40011（size 30）在。(B) 40013 成功 → 重复插 40011 报 `1062 Duplicate entry '40011' for key 'PRIMARY'` → 40014 成功 → COMMIT 后 40013、40014 都在。(C) 一条两行 INSERT 中一行 size = 70：报 3819，两行都没写入。(D) 30 成功、60 失败后选择 ROLLBACK：30 也被撤销。(E) 按指导书示例语义：插一行后对 7377 行做"减 8"（其中 6567 行会越界）→ 3819 → COMMIT：插入的行在、7377 行都没变。
  - 语句超时（`logs/exp09/t6_stmt_timeout.md`）：T1 改 4 号（+1）后设 `ob_query_timeout = 2 s` 执行 `SELECT SLEEP(5)`，**2.006 s** 报 `ERROR 4012 … Timeout, query has reached the maximum query timeout: 2000000(us)`；之后 T1 的事务仍是同一 `tx_id`、`EXPLICIT_ACTIVE`，自己读到 4642.08（+1 还在）；T2 在显式事务中以 1 s 锁超时去抢 4 号，**1.003 s 报 1205**（行锁仍被 T1 持有）；T1 COMMIT 成功，最终 4642.08。
  - 事务超时（`t6_trx_timeout.md`）：T1 设 `ob_trx_timeout = 5 s`，改 4 号后空闲 7 s；T2 立即拿到 4 号的行锁（锁已释放）；T1 的下一条 SELECT、UPDATE 都报 `ERROR 4012 … Transaction timeout occurred, please rollback the transaction`，COMMIT 报 `ERROR 6002 Transaction rollbacked`；T1 的 +1 丢失（最终 4741.08 = 4641.08 + T2 的 100）。
  - 空闲超时（`t6_idle_timeout.md`）：T1 设 `ob_trx_idle_timeout = 5 s`，空闲 7 s 后服务端状态为 `ABORTED`，行锁已释放；T1 的下一条语句报 `ERROR 6002 … Transaction idle timeout occurred`，COMMIT 报 6002。
- **总表①：失败类型 × 影响范围**（本章实测）：

  | 失败类型 | 错误码（服务端内部码） | 失败语句 | 之前成功的语句 | 事务 | 之后的语句 / COMMIT | 证据 |
  |---|---|---|---|---|---|---|
  | CHECK 违例 | 3819 | 整条撤销（多行也一行不留） | 保留 | 存活（同一 tx_id） | 正常 / COMMIT 提交其余语句 | t1、t6_stmt_failure |
  | 主键重复 | 1062 | 撤销 | 保留 | 存活 | 正常 | t6_stmt_failure (B) |
  | 语法错误（END、SAVE TRANSACTION） | 1064 | 不执行 | 保留 | 存活 | 正常 | t1 (2c)、t5 (D) |
  | 锁等待超时 | 1205（−6003） | 撤销 | 保留 | 存活 | 正常，COMMIT 成功 | t11_lockwait_* |
  | RR 写冲突（不能串行化） | 6235 | 撤销 | 保留 | 存活 | 正常，COMMIT 成功（但这次修改没生效） | t7_rr_for_update、t8_*_rr |
  | 语句超时 | 4012（Timeout, query…） | 撤销 | 保留 | **存活，行锁仍持有** | 正常，COMMIT 成功 | t6_stmt_timeout |
  | **死锁（被选为牺牲者）** | 1213 | 撤销 | **全部回滚** | **被终止** | 之后任何语句报 1213，COMMIT 报 **6002** | t11_deadlock_* |
  | **事务超时** | 4012（Transaction timeout occurred） | — | **全部回滚，锁已释放** | **被终止** | 之后语句报 4012，COMMIT 报 6002 | t6_trx_timeout |
  | **事务空闲超时** | 6002（Transaction idle timeout occurred） | — | **全部回滚，锁已释放** | **被终止（ABORTED）** | 之后语句报 6002，COMMIT 报 6002 | t6_idle_timeout |
  | DDL | —（成功） | — | **被隐式提交** | 结束 | 之后 ROLLBACK 无效 | t3_ddl_implicit_commit |

- 分析：
  - 判断标准是"事务还在不在"：语句级错误后事务存活，**应用必须自己决定 COMMIT 还是 ROLLBACK**；事务级错误后事务已被系统回滚，应用只能 ROLLBACK 并重试整个事务（这时 COMMIT 也只会得到 6002）。
  - 同一个错误码 4012 有两种含义：语句超时（语句级）与事务超时（事务级），要看错误信息区分。
  - 任务卡预探结论 5 称"持锁方 SLEEP 被 4012 中断后事务回滚、锁提前释放"，本节实测服务端**并不**回滚事务（锁仍持有、COMMIT 成功）。推测预探中看到的锁释放来自 obclient 批处理（非 `--force`）遇错退出、连接断开导致的回滚；持锁方调大语句超时仍是必要的做法，只是理由不同（见报告第 7 节）。
- 与指导书差异：§2.1.6 的结论正确；它只覆盖了"约束违例"一种失败，而死锁、事务超时这类事务级失败的影响完全不同，指导书没有区分。

### 4.7 T7a 隔离级别的设置与查看（指导书 §1.2.3）
- 需求理解：核对指导书关于"OB 只支持 RC/RR、RU≡RC、SERIALIZABLE≡RR、两种设置方法、默认级别不可改"的说法；区分 `SET TRANSACTION`（仅下一个事务）与 `SET SESSION`（整个会话）——指导书 §2.2.2 宣称 RR 下出现了不可重复读与幻读，最可能就是级别没有真正生效。
- SQL：`sql/exp09/t7_isolation_syntax_err.sql`（单会话）；场景 `t7_set_txn_vs_session`、`t7_global_isolation`。
- 结果：
  - 四种级别（`logs/exp09/t7_isolation_syntax_err.log`）：`SET SESSION … READ COMMITTED / REPEATABLE READ / SERIALIZABLE` 后变量分别显示 READ-COMMITTED / REPEATABLE-READ / **SERIALIZABLE**。`SET SESSION TRANSACTION ISOLATION LEVEL READ UNCOMMITTED` 报 **`ERROR 1235 (0A000): isolation level is not supported`**；`SET SESSION transaction_isolation = 'READ-UNCOMMITTED'` 报 `ERROR 1235 … Isolation level READ-UNCOMMITTED not supported`。关键对照 V4b/V5/V6：会话当时是 SERIALIZABLE，设 RU 失败后变量**仍是 SERIALIZABLE**，随后开的事务在服务端登记为 SERIALIZABLE——RU 是**被拒绝、级别不变**，不是"映射为 RC"。
  - 语法：指导书方法(1) `START TRANSACTION ISOLATION LEVEL REPEATABLE READ` 报 1064；指导书拼写 `READ COMMITED` / `READ UNCOMMITED` 报 1064；`START TRANSACTION READ ONLY` 后 UPDATE 报 `ERROR 1792 (25006): Cannot execute statement in a READ ONLY transaction.`。
  - SET TRANSACTION vs SET SESSION（`logs/exp09/t7_set_txn_vs_session.md`，用"不可重复读"作行为探针，s2 每次 +1000 并自动提交）：
    | 设置 | 事务 | `@@transaction_isolation` | 服务端 isolation_level / snapshot_version | 第二次读 | 实际级别 |
    |---|---|---|---|---|---|
    | `SET TRANSACTION … REPEATABLE READ` | 第 1 个 | **READ-COMMITTED** | REPEATABLE READ / 有值 | 不变（5755.94） | RR |
    | （未再设置） | 第 2 个 | READ-COMMITTED | READ COMMITTED / NULL | 变了（6755.94→7755.94） | RC |
    | `SET SESSION … REPEATABLE READ` | 第 1、2 个 | REPEATABLE-READ | REPEATABLE READ / 有值 | 都不变 | RR |
    | 事务进行中 `SET TRANSACTION … READ COMMITTED` | — | 仍 REPEATABLE-READ | — | — | 报 `ERROR 1568: Transaction characteristics can't be changed while a transaction is in progress` |
  - 事务内 `SHOW VARIABLES LIKE 'transaction_isolation'` 显示 READ-COMMITTED，而服务端登记该事务为 REPEATABLE READ（syntax 日志 S1）。
  - 默认级别（`logs/exp09/t7_global_isolation.md`）：`SET GLOBAL transaction_isolation = 'REPEATABLE-READ'` 成功，当前会话不变，**新连接**默认变为 REPEATABLE-READ；随即改回 READ-COMMITTED（最终一轮 13:04:02.836 改、13:04:03.049 恢复，间隔 0.21 s；第一轮 12:57:35～36），新连接恢复 READ-COMMITTED。
- 分析：
  - `SET TRANSACTION` 只作用于下一个事务，且**变量看不出来**（仍显示会话级别）；`SET SESSION` 才改变量。只看 `SHOW VARIABLES` 判断"当前事务是什么级别"是不可靠的，服务端的 `GV$OB_TRANSACTION_SCHEDULERS.isolation_level` 才是事务真正的级别。
  - 指导书 §2.2.2 的现象最可能的解释：T1 窗口没有真正以 RR 开启事务（例如级别设在了另一个窗口、或 `SET TRANSACTION` 已被前一个事务"用掉"）。本章同时排除了"RR 机制失效"的可能：会话级与下一事务级两种方式设对了都表现为 RR（4.8）。
  - RC 事务的 `snapshot_version` 为 NULL（每条语句各取快照），RR/SER 事务有事务级快照——这正是两者语义差别在实现上的体现。
- 与指导书差异：RU 不是"等价于 RC"而是被拒绝（1235）；方法(1)语法不存在；方法(2)"开启事务后在事务内部设置"会报 1568；"在事务内部查看该事务的隔离级别"用 SHOW VARIABLES 看不到 SET TRANSACTION 的效果；"默认隔离级别无法更改"不成立（租户级 GLOBAL 可改）。

### 4.8 T7b RC / RR / SERIALIZABLE × 三种异常（指导书 §2.2.1、§2.2.2）
- 需求理解：脏读（T1 改未提交 → T2 读 → T1 回滚）、不可重复读（T1 读 → T2 改并提交 → T1 再读）、幻读（T1 范围查询 → T2 插入范围内新行并提交 → T1 再查），在 RC、RR、SERIALIZABLE 下各做一遍。对象：供应商 1 的余额（+1000）；范围 `s_suppkey ∈ [1991, 2010]`（10 行），插入 2005。两个会话都用 `SET SESSION` 设级别，并在事务前取证变量、事务中由 mon 取服务端登记。
- SQL：场景 `t7_{rc,rr,ser}_{dirty,nonrepeatable,phantom}`、`t7_ru_dirty`。
- 结果（每格：第二次读到的值 / 是否发生；证据 `logs/exp09/<场景>.md`）：

  **总表②：隔离级别 × 异常现象**

  | 级别（变量 / 服务端登记） | 脏读 | 不可重复读 | 幻读 | 写偏斜（4.10） | 指导书 §1.2.3 预测 |
  |---|---|---|---|---|---|
  | READ COMMITTED（READ-COMMITTED / READ COMMITTED，snapshot NULL） | 否（读到 5755.94） | **是**（5755.94 → 6755.94） | **是**（10 → 11 行） | （未测，RC 更弱） | 否 / 是 / 是 ✔ |
  | REPEATABLE READ（REPEATABLE-READ / REPEATABLE READ，有快照） | 否 | 否（两次 5755.94） | 否（两次 10 行） | **是**（和 = −100） | 否 / 否 / 否 ✔ |
  | SERIALIZABLE（SERIALIZABLE / SERIALIZABLE，有快照） | 否 | 否 | 否 | **是**（和 = −100） | 指导书称"≡ RR"：行为上 ✔，标签上 ✘ |
  | READ UNCOMMITTED | 设置被拒（1235），实际运行在默认 RC：否 | — | — | — | 指导书称"≡ RC"：✘（是拒绝） |

  每个场景的 harness 核对全部 ✔；RR/SER 事务结束后再读都能看到新值（6755.94 / 11 行）。
- 分析：
  - OB 的读不加锁，靠多版本快照：RC 每条语句取一次新快照，所以能读到别人刚提交的数据（不可重复读、幻读）；RR 在事务第一条语句时取快照并沿用到结束，整个事务看到同一个数据库版本，因此不可重复读与幻读都不会发生——与 MySQL InnoDB 的 RR 不同，OB 的 RR 不需要间隙锁就没有幻读（快照读层面）。
  - 三个级别都没有脏读：未提交的版本对其他事务不可见，这是 MVCC 的基本性质（T1 的写只加行锁，不挡 T2 的读）。
  - SERIALIZABLE 在变量和服务端都被单独登记，但在这三种异常上表现与 RR 完全相同；它是否真正"可串行化"要用写偏斜检验（4.10）。
- 与指导书差异：§2.2.2 的 RR 示例宣称出现了不可重复读和幻读，与它自己 §1.2.3 的表格矛盾；按 §1.2.3 预测，本章实测完全吻合（勘误 #17）。§2.2.2 还混入"SECTOR_ID 为 15501-128 的 HEIGHT"等 TD-LTE 遗留文字，分析句"事务内不同时间读到的同一批数据是一致的。无法防止幻读"前后矛盾。

### 4.9 T7c 可重复读的"快照读"与"当前读"、快照建立时刻（加做）
- 需求理解：RR 下快照读看不到别人新提交的数据，那么加锁读（`SELECT … FOR UPDATE`）和基于当前值的 `UPDATE` 呢？快照是在 START TRANSACTION 时还是第一条语句时建立？
- SQL：场景 `t7_rr_for_update`、`t7_rr_snapshot_point`。
- 结果：
  - `logs/exp09/t7_rr_for_update.md`：RR 事务 T1 读到 5755.94 → s2 把它改为 6755.94 并提交 → T1 普通读仍 5755.94 → T1 `SELECT … FOR UPDATE` 报 **`ERROR 6235: can't serialize access for this transaction`** → 再普通读仍 5755.94 → `UPDATE … SET s_acctbal = s_acctbal + 1` 同样报 6235 → T1 COMMIT 成功 → 最终 6755.94（T1 的 +1 没有生效）。
  - `logs/exp09/t7_rr_snapshot_point.md`：① 普通 START TRANSACTION 后 mon 查到事务已存在但 `snapshot_version = NULL`；s2 先提交 +1000，T1 第一次读到 **6755.94**（新值），此时 snapshot_version 才有值（1794891729620733053，即 13:02:09.62 的纳秒时间戳）；s2 再 +1000，T1 第二次仍是 6755.94。② `START TRANSACTION WITH CONSISTENT SNAPSHOT` 语法被接受，但之后 snapshot_version 仍为 NULL，T1 第一次读到 s2 之后提交的 8755.94——该子句**没有**提前建立快照。
- 分析：
  - OB 的 RR 是**快照隔离（Snapshot Isolation）+ 先更新者胜**：事务要修改（或 FOR UPDATE 锁定）一行时，如果该行在本事务快照之后已被其他事务提交修改，OB 不像 InnoDB 那样"改为读最新版本继续执行"（当前读），而是直接报 6235，让应用重试。这保证了 RR 事务内"读到的"和"据以修改的"是同一个版本。
  - 6235 是语句级错误（事务存活，COMMIT 成功），应用要么 ROLLBACK 重试整个事务，要么接受这条修改没生效——默默 COMMIT 就会"丢失"自己的修改。
  - RR 快照在事务的**第一条语句**时建立，而不是 START TRANSACTION 时；`WITH CONSISTENT SNAPSHOT` 在 4.2.1.7 上不改变这一点。实验设计上，"T1 开始后先不读、T2 已提交"属于 T1 可见的范围。
- 与指导书差异：指导书 §1.2.3 称 RR "事务只能读到事务开始之前已提交的数据"——更准确的说法是"第一条语句之前"；"使用该级别的应用必须准备好重试事务，因为可能会发生串行化失败"在 OB 上得到实证（6235）。

### 4.10 T7d 写偏斜：OB 的 SERIALIZABLE 是否等同 RR（加做）
- 需求理解：业务约束"供应商 1、2 的余额之和 ≥ 0"，初值各 100。T1、T2 各读两行之和（200），各自判断"扣 150 后仍 ≥ 0"，T1 扣 1 号、T2 扣 2 号（不同行，无锁冲突），都提交。真正可串行化必须拒绝其一。
- SQL：场景 `t7_rr_write_skew`、`t7_ser_write_skew`。
- 结果：RR 与 SERIALIZABLE 下两个事务**都提交成功**，最终 1 号 −50.00、2 号 −50.00、和 **−100.00**，约束被破坏（`logs/exp09/t7_rr_write_skew.md`、`t7_ser_write_skew.md`）。两事务在服务端分别登记为 REPEATABLE READ / SERIALIZABLE，都有事务快照。
- 分析：写偏斜是快照隔离的典型异常：两个事务读的是同一快照，写的是不同行，"先更新者胜"检查不到冲突。OB 4.2.1.7 MySQL 模式的 SERIALIZABLE 并没有在 SI 之上增加读写依赖检测（或谓词锁），所以它与 RR **行为等同**（都是 SI），只是名称不同。需要真正串行化时，应用要用 `SELECT … FOR UPDATE` 把"检查所依据的行"也锁住（或把约束落在一行上）。
- 与指导书差异：指导书"SERIALIZABLE 等价于 REPEATABLE READ"在**行为**上成立、在**变量/服务端登记**上不成立；§1.2.3 对可串行化的描述（"事务串行化顺序执行，可以避免……需要通过执行某种级别的加锁"）不适用于 OB——OB 的 SERIALIZABLE 允许写偏斜。

### 4.11 T8 丢失修改（实验内容 6，指导书未给步骤）
- 需求理解：客户 100 余额 9889.89，两个事务各扣 100。应用层"读—改—写"：先把余额读进应用（harness 的 Python 变量），再 `UPDATE … SET c_acctbal = <读到的值 − 100>`。T1 先写（未提交）→ T2 写被行锁阻塞 → T1 提交 → T2 写入并提交。正确结果应为 9689.89。再用 `FOR UPDATE` 与原子 `UPDATE … = c_acctbal − 100` 修复，并在 RR 下对照。
- SQL：场景 `t8_lost_update_rc`、`t8_lost_update_rr`、`t8_fix_for_update`、`t8_fix_atomic_rc`、`t8_fix_atomic_rr`。
- 结果：
  | 场景 | T2 的写 | 最终余额 | 结论 |
  |---|---|---|---|
  | RC + 应用层读改写 | 阻塞约 3 s（等 T1 提交）后成功：`Rows matched: 1 Changed: 0` | **9789.89** | **丢失一次扣款** |
  | RR + 应用层读改写 | 阻塞约 3 s 后 **6235** | 9789.89 | 没有静默丢失，但 T2 必须重试 |
  | RC + `SELECT … FOR UPDATE` | T2 的加锁读阻塞约 3 s，返回 T1 写后的 9789.89，据此写 9689.89 | **9689.89** | 正确 |
  | RC + 原子 UPDATE | 阻塞约 3 s 后成功（基于最新值减 100） | **9689.89** | 正确 |
  | RR + 原子 UPDATE（T2 先读过一次） | 阻塞约 3 s 后 **6235** | 9789.89 | T2 必须重试 |
- 分析：
  - RC 下 T2 的写虽然被行锁挡住、等到了 T1 提交，但它写入的是**自己早先读到的旧值**减 100（9789.89），覆盖了 T1 的结果——行锁只防"脏写"，不防"基于过期读的写"。`Changed: 0` 说明 T2 写的值恰好等于 T1 写后的值，一次扣款不见了。
  - 修复要么让读也加锁（FOR UPDATE，把"读—改—写"串起来），要么不把值读到应用层（原子 UPDATE，在 RC 下 UPDATE 总基于最新已提交版本）。
  - RR（SI）用另一种方式防止丢失修改：T2 的快照早于 T1 的提交，修改这行即报 6235——连原子 UPDATE 也一样。所以在 OB 的 RR 下，并发更新同一行的事务**必须处理 6235 并重试**；RC + 原子 UPDATE 是"不用重试"的方案。
- 与指导书差异：指导书 §1.2.2 列出了两类丢失更新，但 §2.2 没有设计实验；本节补齐，并发现 OB 的 RR 通过报错而不是阻塞来防止第二类丢失更新。

### 4.12 T9 观察加锁信息（GV$OB_LOCKS，实验内容 5）
- 需求理解：在持锁、另一事务请求、提交后三个时刻查锁视图，读懂 TYPE / ID1 / ID2 / LMODE / REQUEST / CTIME / BLOCK；先在 test 租户试（U11）。
- SQL：场景 `t9_lock_view`（mon 为 test 租户的自动提交会话）。
- 结果（`logs/exp09/t9_lock_view.md`；e09_supplier 的 table_id 500175、tablet_id **200087**）：
  | 时刻 | trans_id | TYPE | ID1 | ID2 | LMODE | REQUEST | BLOCK |
  |---|---|---|---|---|---|---|---|
  | ① 实验前 | — | （空） | | | | | |
  | ② T1 改 3 号后 | 1046297 | TM | 200087 | NULL | RX | NONE | 0 |
  | | 1046297 | TR | 200087 | `1046297-{"INT":3}` | X | NONE | 0 |
  | | 1046297 | TX | 1046297 | NULL | X | NONE | 0 |
  | ③ T2 请求同一行（阻塞 3 s 时） | 1046298 | TR | 200087 | `1046297-{"INT":3}` | NONE | **X** | **1** |
  | | 1046298 | TX | **1046297** | NULL | NONE | X | **1** |
  | ④ T1 提交后 | 1046298 | TM / TR / TX | 200087 / 200087 / 1046298 | — / `1046298-{"INT":3}` / — | RX / X / X | NONE | 0 |
  | ⑤ 全部提交 | — | （空） | | | | | |

  任务卡给出的阻塞现场查询 `… WHERE block = 1` 返回 T2 的两行（ctime_s = 3）；trans_id 与会话由 `GV$OB_TRANSACTION_SCHEDULERS`（session_id = CONNECTION_ID）对应。最终 3 号 = 4195.40（+1 +2）。
- 分析：
  - **U11 结论：test 租户可以直接查 `oceanbase.GV$OB_LOCKS`**（只看到本租户），不必走 sys。
  - 一次 DML 在 OB 中产生三类锁：TM（表/分区级，ID1 = tablet_id，模式 RX = 行排他意向）、TR（行锁，ID2 = "持有者事务号-主键"，模式 X）、TX（事务锁，ID1 = 事务号）。
  - 等待者在被阻塞的那一行上 `REQUEST = X, BLOCK = 1`，并在**持有者的 TX 锁**（ID1 = 1046297）上排队——行锁冲突最终表现为"等待持有者事务结束"，与指导书 §1.2.5.6"行与事务的等待关系可能被转换为事务与事务的等待关系"一致。CTIME 是持有/等待的微秒数。
  - 锁在事务结束时释放（④⑤），T2 获得锁后 ID2 中的事务号变为它自己的 1046298。
- 与指导书差异：指导书 §1.2.5.2 称"不支持表锁，只有互斥行锁"——锁视图中每个 DML 事务都持有 TM 类的 RX 表级意向锁（基线 D12）。更准确的说法是：没有用户可用的表锁语句（4.13），行锁只有互斥一种。

### 4.13 T10 锁粒度、用户锁语法、DDL 与 DML 并发（实验内容 5，指导书 §2.3.1 示例 2）
- 需求理解：`SELECT … FOR UPDATE` 锁住哪些行（非主键条件会不会锁整表）、同行不同列是否互斥、读是否被阻塞；用户可用的锁语句；在线 DDL / 离线 DDL 与持锁 DML 并发的表现。
- SQL：场景 `t10_row_lock`、`t10_lock_tables`、`t10_ddl_vs_dml`、`t10_offline_ddl_vs_dml`；`sql/exp09/t10_lock_syntax_err.sql`。
- 结果：
  - 行锁粒度（`logs/exp09/t10_row_lock.md`）：T1 `SELECT … WHERE s_nationkey = 5 FOR UPDATE`（无索引，全表扫描）返回 72 行，锁视图中 T1 恰好有 **72 个 TR 行锁** + 1 TX + 1 TM(RX)。T2：锁 nationkey = 6 的 78 行不阻塞；更新 1 号（不在 5 国）不阻塞；更新 2 号（在 5 国）阻塞约 2.9 s 后 1205；只改 2 号的 s_comment 同样阻塞后 1205；普通读 2 号不阻塞。
  - 锁语法（`logs/exp09/t10_lock_syntax_err.log`、`t10_lock_tables.md`）：`LOCK TABLES e09_supplier WRITE / READ` 与 `UNLOCK TABLES` **执行成功但锁视图为空**，期间另一会话照常更新该表（0.009 s）——只是语法兼容；Oracle 风格 `LOCK TABLE … IN EXCLUSIVE MODE` 报 1064；`FOR SHARE`（D13）与 `SKIP LOCKED` 报 1064；`LOCK IN SHARE MODE` 可执行，但持有的是 **X** 行锁，两个事务对同一行都 `LOCK IN SHARE MODE` 时第二个 2.014 s 后 1205；`FOR UPDATE NOWAIT` 遇锁立即（0.004 s）报 1205；`FOR UPDATE WAIT 1` 同样立即报 1205（未见等待 1 s，WAIT n 的语义未查明）。
  - DDL 与 DML 并发：T1 更新 e09_nation 一行未提交时，另一会话 `ALTER TABLE … ADD COLUMN`（在线 DDL）**0.065 s 直接完成**，不等 T1，T1 之后继续写、提交都正常（`t10_ddl_vs_dml.md`）；换成 `DROP COLUMN`（离线 DDL）则**阻塞 7.096 s**，在 T1 提交（13:03:54.575）后约 1.1 s（13:03:55.636）才完成，T1 的两次修改都保留（`t10_offline_ddl_vs_dml.md`）。两种情况下锁视图里都只有 T1 的 TM/TR/TX，看不到 DDL 的锁请求。
- 分析：
  - OB 的行锁只加在**满足条件**的行上（读到但被过滤掉的行不加锁），因此非主键条件的 FOR UPDATE 也不会锁整表；同一行不同列共享一把锁（指导书 §1.2.5.2 所说"减小锁在行上的存储开销"）；读不加锁（MVCC）。
  - "只存在互斥行锁"得到了行为上的证实：连 `LOCK IN SHARE MODE` 也是 X 锁，两个共享读互相阻塞。
  - 在线 DDL（只改元数据）与 DML 事务并行；离线 DDL 要重组数据，必须等已有事务结束——这种等待不在 GV$OB_LOCKS 中体现。
- 与指导书差异：§2.3.1 示例 2 的"锁粒度"结论正确；示例 2 最后一步"等待一段时间后，系统会自动判定发生死锁，回滚当前事务"错误——那是锁等待超时 1205，且只回滚该语句（4.14）；§1.2.5.2"不支持表锁"需补充"LOCK TABLES 语法可执行但无效果、DML 持有 TM 意向锁、离线 DDL 要等事务结束"。

### 4.14 T11a 锁等待超时（指导书 §2.3.1 示例 1 的真实现象）
- 需求理解：T1 持有供应商 1 的行锁；T2 先改 2 号（自己的修改），再请求 1 号。在默认 `ob_trx_lock_timeout = -1`、设为 3 s、以及只把语句超时改为 5 s 三种条件下，等待前后取 `NOW(6)`，测准等待时长与错误码，并检查 T2 事务是否存活。
- SQL：场景 `t11_lockwait_default`、`t11_lockwait_3s`、`t11_lockwait_qt5`、`t11_lockwait_autocommit`。
- 结果：
  | 条件（等待方） | 等待时长（客户端 / 服务端 NOW(6) 差） | 错误 | SQL 审计 ret_code / retry_cnt | T2 之后 |
  |---|---|---|---|---|
  | 默认：lock_timeout = −1、query_timeout = 10 s | **9.907 s** / 9.909341 s | 1205 Lock wait timeout exceeded | −6003 / 3（审计 elapsed 9.906 s） | 2 号 +2 仍在、tx_id 不变、COMMIT 成功 |
  | lock_timeout = 3 s | **3.004 s** / 3.005325 s | 1205 | −6003 / 3（3.003 s） | 同上 |
  | lock_timeout = −1、query_timeout = 5 s | **4.913 s** / 4.912538 s | **1205（不是 4012）** | −6003 / 3（4.909 s） | 同上 |
  | lock_timeout = 2 s、query_timeout = 8 s，**自动提交单条语句** | **7.904 s** | 1205 | −6003 / 12（7.903 s） | — |
  | 同上，**显式事务中** | **2.015 s** | 1205 | −6003 / 3（2.014 s） | — |

  三种显式事务场景最终都是 1 号 5756.94（T1 +1）、2 号 4034.68（T2 +2）。
- 分析：
  - 锁等待超时报 1205（内部码 −6003），**只回滚等锁的那条语句**，事务存活，之前的修改保留，之后可以正常提交——这是语句级错误。
  - `ob_trx_lock_timeout = −1` 表示"不单独限制锁等待"，等待被语句超时截断时报的仍是 1205；1205 总在语句超时前约 0.09 s 返回（9.907 / 4.913 / 7.904 s）。
  - **新发现**：`ob_trx_lock_timeout` 只对显式事务中的语句生效；自动提交的单条语句即使设了 2 s，也一直等到语句超时（8 s）才报 1205（`t11_lockwait_autocommit.md` 中两次对照只差"是否在显式事务里"）。
- 与指导书差异：§2.3.1 示例 1 题为"死锁"，实为锁等待超时；"系统会自动判定发生死锁，回滚当前事务"两处都错——错误码是 1205 而非死锁的 1213，被回滚的是语句而非事务。§1.2.5.8 称锁超时"默认为语句超时时间"、语句超时"返回语句超时对应的错误码"：实测默认值是 −1（效果上由语句超时兜底），被语句超时截断的锁等待报 1205 而不是 4012。

### 4.15 T11b 真死锁与牺牲者选择（指导书 §1.2.5.9、§1.2.5.12）
- 需求理解：A 锁 1 号 → B 锁 2 号 → A 请求 2 号（阻塞）→ B 请求 1 号，形成环。①A 先开始；②交换开始顺序（B 先开始，其余不变，仍由 B 的请求闭合环）；③A 先 START TRANSACTION、B 先执行第一条 DML。验证"牺牲开启最晚的事务"，并区分"开启"指哪个时刻。查死锁历史视图留证。
- SQL：场景 `t11_deadlock_ab`、`t11_deadlock_ba`、`t11_deadlock_mixed`；`sql/exp09/t11_deadlock_history.sql`（test）、`t11_deadlock_history_sys.sql`（sys）。
- 结果（最终一轮）：
  | 场景 | 开始顺序（START TRANSACTION） | 闭合环者 | 牺牲者 | 检出时间（闭环请求 → 1213） | 胜者被阻塞的语句 | 牺牲者之后 | 最终 1 号 / 2 号 |
  |---|---|---|---|---|---|---|---|
  | ① ab | A 先，B 晚 0.5 s | B | **B**（1213） | 0.112 s | 阻塞 2.115 s 后成功 | COMMIT → 6002 | 5756.94 / 4033.68（只有 A 的修改） |
  | ② ba | B 先，A 晚 0.5 s | B | **A**（1213） | 约 0.09 s | B 的请求 0.090 s 后成功 | COMMIT → 6002 | 5765.94 / 4042.68（只有 B 的修改） |
  | ③ mixed | A 先，B 晚 0.5 s；但 B 先执行第一条 DML | B | **B** | 0.106 s | 阻塞 2.114 s 后成功 | 普通 SELECT → **1213**，COMMIT → 6002 | 5756.94 / 4033.68 |

  第一轮（12:51）三个场景的牺牲者完全相同，检出时间 0.516 / 约 0.08 / 0.099 s。
  - 死锁历史（`logs/exp09/t11_deadlock_history.log`）：每个事件 2 行，`role = victim / witness`，`visitor = {txid:…}`，`object` 是正在等待的主键，`extra_value1` 是当时执行的 SQL；`report_time / create_time` 以 UTC 显示（比北京时间早 8 小时）。7 个事件（含审查窗口 12:14 的预探、本章两轮各 3 次）中牺牲者的 `priority` **全部小于**见证者。把 priority 还原为 `2^64 − 1 − priority` 微秒，正好是各事务的 START TRANSACTION 时刻：例如第一轮 ① 的 A：priority 18444949182628471044 → 1794891081080571 µs → 12:51:21.080571，与 harness 时序表中 A 的 `active_time = 12:51:21.080571` **逐微秒相同**；③ 中 B 还原为 12:51:28.969079（它的 START 时刻），而不是它第一条 DML 的 12:51:29.475。
  - sys 租户 `CDB_OB_DEADLOCK_EVENT_HISTORY` 多一个 `tenant_id` 列（均为 1002），内容与 test 租户的 `DBA_OB_DEADLOCK_EVENT_HISTORY` 相同（`t11_deadlock_history_sys.log`）。
- 分析：
  - 死锁被 LCL 检测器主动发现（约 0.1～0.5 s），**不是**等超时；牺牲者收到 1213，**整个事务被回滚**（它之前锁 2 号的修改也消失，胜者的请求随即得到满足），之后该事务里的任何语句都报 1213，COMMIT 报 6002——这是事务级错误。
  - ① 与 ② 中闭合环的都是 B，牺牲者却从 B 变成了 A，说明规则是"**牺牲开始最晚的事务**"，而不是"牺牲最后请求、造成环的那个"；③ 进一步说明"开始时间"是 START TRANSACTION 的时刻（`active_time`），与第一条 DML 的先后无关。
  - 死锁视图的 priority 字段直接编码了这条规则：priority = 2^64 − 1 − 开始时刻（µs），越晚开始的事务 priority 越小，LCL 杀掉 priority 最小者——与指导书 §1.2.5.9"事务的优先级指标主要为事务的开启时间，越晚开启的事务具有越低的优先级"一致，且给出了可验证的编码方式。
- 与指导书差异：指导书说明正确；补充"开启时间 = START TRANSACTION 时刻"与 priority 的编码。指导书未给真死锁示例（§2.3.1 两个示例都是锁等待），本节补齐。

### 4.16 T11c 指导书 §2.3.1 两种"可能导致死锁"的情形（选做，两种都做了）
- 需求理解：(1) RR 下两个事务 `FOR UPDATE` 同一个不存在的键都成功，再各自插入该键 → 指导书称会死锁；(2) RC 下同样先判空再插入，后插入者等先插入者提交后报主键冲突，指导书称"这个事务虽然出错，却会获得一个互斥锁"，第三个事务来申请时也会死锁。
- SQL：场景 `t11_case1_rr_forupdate_insert`、`t11_case2_rc_insert_dup`。
- 结果：
  - (1) RR：两次 `FOR UPDATE`（键 2100 不存在）都返回空集且**锁视图为空**（连 TM 锁都没有）；T1 插入成功，T2 插入同一键阻塞约 3 s（等待 T1 新插入的行：锁视图中 T2 对 `T1事务号-{"INT":2100}` 的 TR 请求 X、BLOCK = 1）；T1 提交后 T2 报 **6235**（不是死锁、也不是 1062）；T2 的快照里 2100 仍不存在（COUNT 0）（`logs/exp09/t11_case1_rr_forupdate_insert.md`）。
  - (2) RC：T2 等 T1 提交后报 `1062 Duplicate entry '2100' for key 'PRIMARY'`；随后锁视图**为空**（T2 事务仍在但不持有任何锁），第三个请求者在显式事务中对 2100 `FOR UPDATE` 0.006 s 立即成功（`t11_case2_rc_insert_dup.md`）。
- 分析：两种情形的死锁都依赖 InnoDB 特有的锁：情形 (1) 依赖 RR 下的**间隙锁 / 插入意向锁**（FOR UPDATE 不存在的记录会锁住间隙），情形 (2) 依赖 InnoDB 在重复键错误时给重复记录加的**共享锁**（据 MySQL 文档，未在 MySQL 上实测）。OB 没有间隙锁，语句失败时也会释放该语句加的锁，所以两种情形在 OB 上都不会死锁：(1) 退化为"等待 + 6235"，(2) 退化为"等待 + 1062"。
- 与指导书差异：这两段是 MySQL InnoDB 的知识，照搬到 OB 不成立；指导书"将隔离级别改成 READ COMMITTED 可以避免死锁"在 OB 上也无从谈起（RR 下本就不死锁）。

### 4.17 T11d 错误码 × 控制参数 × 影响范围（总表③）
- 需求理解：把锁等待超时、语句超时、事务超时、空闲超时、死锁的错误码、控制参数、影响范围汇总，核对指导书 §1.2.5.8 的"超时三件套"。
- SQL：见各行证据；参数值 `sql/exp09/t12_lock_params.sql`。
- 结果：

  **总表③：错误码 × 控制参数 × 影响范围**

  | 现象 | 控制参数（默认值） | 错误码与信息 | 实测触发时刻 | 影响范围 | 证据 |
  |---|---|---|---|---|---|
  | 锁等待超时（显式事务） | `ob_trx_lock_timeout`（−1 = 不单独限制） | 1205 Lock wait timeout exceeded（内部 −6003） | 设 3 s → 3.004 s | **语句级** | t11_lockwait_3s |
  | 锁等待被语句超时截断 | `ob_query_timeout`（10 s） | **1205**（不是 4012） | 9.907 s / 设 5 s → 4.913 s | 语句级 | t11_lockwait_default、_qt5 |
  | 自动提交语句的锁等待 | 只受 `ob_query_timeout` 约束（`ob_trx_lock_timeout` 不生效） | 1205 | 设 lock 2 s、query 8 s → 7.904 s | 语句级 | t11_lockwait_autocommit |
  | 语句执行超时（非锁等待） | `ob_query_timeout`（10 s） | 4012 Timeout, query has reached the maximum query timeout | 设 2 s → 2.006 s | **语句级**（事务存活、锁仍持有） | t6_stmt_timeout |
  | 事务超时 | `ob_trx_timeout`（86400 s） | 下一条语句 4012 Transaction timeout occurred；COMMIT 6002 | 设 5 s，空闲 7 s 后 | **事务级**（已回滚、锁已释放） | t6_trx_timeout |
  | 事务空闲超时 | `ob_trx_idle_timeout`（86400 s） | 下一条语句 6002 Transaction idle timeout occurred；COMMIT 6002 | 设 5 s，空闲 7 s 后（状态 ABORTED） | **事务级** | t6_idle_timeout |
  | 死锁 | LCL 主动检测（隐藏参数 `_lcl_op_interval` = 30ms，0 为关闭） | 1213 Deadlock；之后语句 1213、COMMIT 6002 | 闭环后 0.09～0.52 s | **事务级**（牺牲者整体回滚） | t11_deadlock_* |
  | RR 写冲突 | 隔离级别 RR / SERIALIZABLE | 6235 can't serialize access for this transaction | 拿到行锁时 | 语句级 | t7_rr_for_update、t8_*_rr |
- 分析：指导书 §1.2.5.8 把三种超时都描述为"解决死锁"的手段，但它们的作用范围不同：锁超时与语句超时只回滚语句、事务还在（死锁环里的另一方要等这个事务结束才能继续，应用若不 ROLLBACK，环并没有真正解开）；事务超时 / 空闲超时与死锁检测才会结束整个事务、释放全部锁。V3.2 起有了主动检测，死锁在 0.1 s 量级就被打破，不再依赖超时。
- 与指导书差异：`ob_trx_lock_timeout` 默认值是 −1（指导书 §2.3.2 的属性表写的是 −1，§1.2.5.8 却说"默认为语句超时时间"，前后不一）；"语句超时返回语句超时对应的错误码"不适用于锁等待（报 1205）。

### 4.18 T12 锁管理参数（指导书 §2.3.2）
- 需求理解：查 `ob_trx_lock_timeout`、`ob_trx_timeout`、`ob_trx_idle_timeout`、`ob_query_timeout`、`enable_early_lock_release` 的当前值与含义，`trx_try_wait_lock_timeout` 是否还存在。
- SQL：`sql/exp09/t12_lock_params.sql`。
- 结果（`logs/exp09/t12_lock_params.log`）：会话与全局值相同——`ob_trx_lock_timeout = −1`、`ob_query_timeout = 10000000`（10 s）、`ob_trx_timeout = 86400000000`（86400 s）、`ob_trx_idle_timeout = 86400000000`；`enable_early_lock_release = True`（租户级配置项，`DYNAMIC_EFFECTIVE`，事务调度视图中 `can_early_lock_release = TRUE`）；`SHOW PARAMETERS LIKE 'trx_try_wait_lock_timeout'` 为空——**4.2.1.7 中已不存在**；`SHOW PARAMETERS LIKE '%deadlock%'` 为空，`GV$OB_PARAMETERS` 中可见隐藏参数 `_lcl_op_interval = 30ms`（"0ms means disable deadlock"）；MySQL 兼容变量 `lock_wait_timeout = 31536000`（OB 的行锁等待不受它控制）。
- 分析：OB 的锁等待由"锁超时 + 语句超时"两级控制，事务生命周期由"事务超时 + 空闲超时"控制；`enable_early_lock_release`（提前解行锁）允许事务在提交日志持久化之前释放行锁、提高热点行吞吐，V4.0 起默认开启，与指导书一致。本章没有修改任何配置项，只在会话级改过超时变量（随连接断开失效）。
- 与指导书差异：`trx_try_wait_lock_timeout` 在 4.2.1.7 中已不存在（指导书标注"V3.1.0 起弃用"）；§1.2.5.8 与 §2.3.2 关于 `ob_trx_lock_timeout` 默认值的说法不一致（实测 −1）。

### 4.19 T13 备份与恢复（指导书 §2.4）
- 需求理解：在 sys 租户为 test 租户设置日志归档目的地 → 开启归档并等到 DOING → 设置数据备份目的地 → 发起一次全量备份 → 在备份视图中确认成功，记录备份集大小、耗时；做完关闭归档，记录系统配置改动。恢复只做可行性评估（任务卡：不为恢复缩容 test 租户）。本节在其余内容提交（`0777bd3`）之后执行。语法依据 OceanBase 4.2.x 文档："ARCHIVELOG"（`ALTER SYSTEM SET LOG_ARCHIVE_DEST … TENANT =` / `ALTER SYSTEM ARCHIVELOG | NOARCHIVELOG TENANT =`）、"Initiate a full data backup job / 发起数据备份"（前提：归档 STATUS = DOING；`ALTER SYSTEM BACKUP TENANT =`）、"日志归档状态机介绍"（PREPARE → BEGINNING → DOING；STOPPING → STOP）、"Views related to data backup"（V4.2.1：CDB_OB_BACKUP_JOBS / _JOB_HISTORY / _TASKS / _SET_FILES）。
- SQL：`sql/exp09/t13a_backup_precheck_sys.sql` → `t13b_archive_on_sys.sql` →（轮询）→ `t13d_backup_start_sys.sql` →（轮询）→ `t13f_backup_result_sys.sql` → `t13g_archive_off_sys.sql` →（轮询）→ `t13i_restore_feasibility_sys_err.sql` → `t13j_final_state_sys.sql`，均为 `run_sql.sh -t sys`；容器内目录与大小 `logs/exp09/t13_container_fs.log`；三次轮询 `t13c_wait_archive.log`、`t13e_wait_backup.log`、`t13h_wait_archive_stop.log`。
- 结果：
  | 时刻（北京时间） | 操作 / 状态 | 证据 |
  |---|---|---|
  | 13:22:04 | 容器内 `mkdir -p /root/ob/backup`（oblab_ob 卷，剩余 925 G）；备份前 test 租户 `log_mode = NOARCHIVELOG`，无归档、无备份任务 | `t13_container_fs.log`、`t13a_backup_precheck_sys.log` |
  | 13:22:0x | `ALTER SYSTEM SET LOG_ARCHIVE_DEST = 'LOCATION=file:///root/ob/backup/archive' TENANT = test`（dest_id 1001、binding OPTIONAL、piece_switch_interval 1d）；`ALTER SYSTEM ARCHIVELOG TENANT = test` → `log_mode = ARCHIVELOG` | `t13b_archive_on_sys.log` |
  | 13:22:32 | 归档轮次 1 **DOING**，start_scn 13:22:10.56，已归档 61.95 MB | `t13c_wait_archive.log` |
  | 13:22:46.6 | `ALTER SYSTEM SET DATA_BACKUP_DEST = 'file:///root/ob/backup/data' TENANT = test`；`ALTER SYSTEM BACKUP TENANT = test` → sys 的发起任务（tenant 1，job_level CLUSTER）+ test 的执行任务（tenant 1002，USER_TENANT，backup_set_id 1），状态 INIT → DOING | `t13d_backup_start_sys.log`、`t13e_wait_backup.log` |
  | 13:25:07.10 | test 的备份任务 **COMPLETED**（140.41 s）；13:25:16.79 sys 的发起任务 COMPLETED（150.18 s） | `t13f_backup_result_sys.log` |
  | 13:26:19 | `ALTER SYSTEM NOARCHIVELOG TENANT = test` → 13:26:21 STOPPING → 13:26:26 **STOP**（归档 checkpoint 13:26:10.63） | `t13g_archive_off_sys.log`、`t13h_wait_archive_stop.log` |

  **备份集 1**（`CDB_OB_BACKUP_SET_FILES`）：FULL、`status = SUCCESS`、`file_status = AVAILABLE`、elapsed 140 s；input 340,671,708 B（约 325 MiB）→ output **79,943,889 B（76.24 MiB）**；608 个 tablet、162 个宏块；start_replay_scn 13:22:10.56，**min_restore_scn 13:25:06.836**；tenant_compatible / cluster_version 4.2.1.7。归档 piece `d1001r1p1` 62.31 MB。容器内实际占用：archive 63 M、data 80 M，共 59 个文件；目录结构与指导书 §2.4.1.1 / §2.4.2 的描述一致——归档目录有 `format.obbak`、`check_file/1002_connect_file_*.obbak`、`rounds/round_d1001r1_start.obarc`、`pieces/piece_d1001r1p1_start_*.obarc`、`piece_d1001r1p1/{logstream_1, logstream_1001, checkpoint}`；数据目录有 `backup_sets/backup_set_1_full_start.obbak`、`backup_set_1_full_end_success_20261117T052506.obbak`、`backup_set_1_full/{infos, logstream_1, logstream_1001, single_backup_set_info.obbak, tenant_backup_set_infos.obbak}`（`t13_container_fs.log`）。视图中 *_SCN_DISPLAY 与文件名里的时间都是 UTC（05:22 = 北京时间 13:22）。

  **恢复可行性**（`t13i_restore_feasibility_sys_err.log`）：节点 CPU 16 / 已分配 16，内存 5.00 GB / 已分配 5.00 GB（`memory_limit = 6G` − `system_memory = 1G`，全部分给 sys 2 GB + test 3 GB），日志盘 6.00 / 6.00 GB，空闲均为 0。隐藏参数 `__min_full_resource_pool_memory = 2147483648`（2 GiB）。试建 1 G 内存的资源池 → `ERROR 1235: unit MEMORY_SIZE less than __min_full_resource_pool_memory not supported`；按下限 2 G 试建 → **`ERROR 4733: zone 'zone1' resource not enough to hold 1 unit`**。试建的两个资源规格已删除，资源池列表只剩 sys_pool / test_pool（`t13j_final_state_sys.log`）。
- 分析：
  - **物理备份架构**：数据备份是租户级的"快照点"副本——按日志流把基线（Major SSTable）与转储（Minor SSTable）宏块拷到备份集；日志归档持续把各日志流的 clog 拷到归档目录（按 round / piece 组织）。数据备份的各宏块不是同一瞬间拷贝的，必须用归档日志从 start_replay_scn 回放到 min_restore_scn 才得到一致状态，所以**数据备份要求归档已经 DOING**。恢复 = 新建租户 → 加载备份集 → 回放归档日志到指定 SCN / 时间点。本次备份可恢复的时间窗口是 **[min_restore_scn 13:25:06.836, 归档 checkpoint 13:26:10.63]**——关闭归档后窗口不再向后延伸；若要不依赖归档，可用 `ALTER SYSTEM BACKUP … PLUS ARCHIVELOG` 生成自带日志的备份集。
  - 输出 76 MiB 远小于输入 325 MiB：备份按宏块拷贝且有压缩，测试数据（TPC-H SF=0.2）本身压缩率高。
  - sys 用 `BACKUP TENANT = test` 发起时，视图里有两条任务：sys 自己的发起任务（tenant 1、backup_set_id 0，job_level 显示为 CLUSTER）与 test 的执行任务（USER_TENANT）。4.2.1 文档对"sys 为指定租户发起"的 job_level 写作 SYS_TENANT，实测显示 CLUSTER，记录为观察到的差异。
  - **恢复不可行**：恢复必须先为新租户分配一个资源池，而 mini 模式下 5 GB 可分配内存已被 sys + test 占满，且单个资源池至少 2 GiB 内存。可行的路线只有三条——缩容 test（任务卡禁止）、调大 `memory_limit`（容器以 `OB_MEMORY_LIMIT=6G` 启动，宿主空闲内存约 0.7 GB，不具备条件）、恢复到另一套集群。若资源允许，命令应为：`CREATE RESOURCE UNIT … MEMORY_SIZE = '2G' …; CREATE RESOURCE POOL restore_pool …; ALTER SYSTEM RESTORE test_restore FROM 'file:///root/ob/backup/data,file:///root/ob/backup/archive' UNTIL TIME = '2026-11-17 13:25:30' WITH 'pool_list=restore_pool';`（时间点须落在上面的可恢复窗口内）。
  - 系统配置改动与回退：归档 **已关闭**（STOP，三个租户都是 NOARCHIVELOG）；恢复评估试建的资源规格 / 资源池 **已删除**；**保留** test 租户的 `LOG_ARCHIVE_DEST`（`file:///root/ob/backup/archive`，dest state ENABLE 只表示该目的地配置有效）与 `DATA_BACKUP_DEST`（`file:///root/ob/backup/data`）两项配置，以及容器卷内约 143 MB 的备份文件——它们指向一个可用的备份集，保留便于日后恢复或再次备份；将来若要重新开启归档，目的地非空时需另设新路径（指导书 §2.4.6.3 提到的 9080 报错）。
- 与指导书差异：
  - 指导书 §2.4.5 先部署 NFS（多机部署要求所有 OBServer 挂同一 NFS；Docker 环境要在宿主机挂载后映射）。本实验单机单容器，直接用数据卷内的 `file://` 本地路径即可完成备份；
  - 指导书在新建的 mq_t1 租户内设置归档目的地，本实验在 sys 租户用 `… TENANT = test` 为已有业务租户设置（文档列出的两种方式之一）；
  - 指导书"全量备份过程中，可以实时查看全量备份进度"没有给出查询，本实验用 `CDB_OB_BACKUP_JOBS / _JOB_HISTORY / _TASK_HISTORY / _SET_FILES` 与 `CDB_OB_ARCHIVELOG` 取证；
  - 指导书的恢复示例要先建 2C2G 的资源池，在本机资源下创建即报 4733，故只做可行性评估。

## 5 问题与处理
1. **pymysql 默认 `autocommit=False`**：harness 连接时显式 `autocommit=True`，事务一律显式开启；每个会话开头记录 `@@autocommit`。PyMySQL 的 `pymysql.__version__` 返回的是兼容 mysqlclient 的假版本号（2.2.8），真实版本取 `pymysql.VERSION_STRING`（1.2.4，与 `pip freeze` 一致）；harness 1.0 曾把假版本号写进时序表头，1.1 修正后全部重跑。
2. **RU 是"拒绝"不是"映射"**：最初按基线 E18"RU 映射为 RC"设计 `t7_ru_dirty`，日志显示两个会话的 SET 都报 1235——从默认 RC 出发看不出区别。补做从 SERIALIZABLE 出发设 RU 的对照（V4b/V5/V6），确认级别保持 SERIALIZABLE；`t7_ru_dirty` 改为预期 1235 并在目的中写明"实际运行在 RC"。
3. **`ob_trx_lock_timeout` 对自动提交语句不生效**：`t6_stmt_timeout` 第一版用自动提交 UPDATE + 1 s 锁超时探测行锁，结果等了 3 s 直到持锁方提交；`t10_row_lock` 第一版同样等到 10 s 才 1205。专门写 `t11_lockwait_autocommit` 对照确认后，把这两个场景的探测改为"显式事务 + 锁超时"或"自动提交 + 短语句超时"后重跑。
4. **任务卡预探结论 5 与实测不符**：服务端在语句超时（4012）后不回滚事务、不释放锁（4.6）。推测预探的现象来自 obclient 遇错退出；harness 中持锁方仍按约定调大语句超时。
5. **断开连接后的清理是异步的**：`t2_commit_rollback` 全量重跑时，断开后 17 ms 查服务端事务表仍有 1 行（第一轮恰好为 0），预期标 ✘。核实为时序竞争而非语义差异后，改为"立刻查一次（不设预期）+ 等 1 s 再查（预期 0）+ 再查数据"，13:04 补跑通过。
6. **新增场景的来由**：`t10_offline_ddl_vs_dml`（在线 ADD COLUMN 不等事务，补离线 DDL 对照）、`t10_lock_tables`（LOCK TABLES 与 LOCK IN SHARE MODE 语法可执行，需从行为上验证）、`t11_case2_rc_insert_dup`（情形 (1) 在 OB 上不死锁，补情形 (2)）、`t7_global_isolation`（核对"默认隔离级别无法更改"）。
7. **本阶段唯一的 GLOBAL 修改**：`SET GLOBAL transaction_isolation`，两次运行（12:57:35、13:04:02.836）各自改为 REPEATABLE-READ 后 1 s 内恢复为 READ-COMMITTED（场景内恢复 + teardown 兜底），事后 `SELECT @@global.transaction_isolation` = READ-COMMITTED。其余全是会话级变量，随连接断开失效。
8. **T13 备份**：归档开启后约 22 s 进入 DOING，全量备份 140 s 完成，过程无报错。恢复评估第一次用 1 G 内存试建资源池，被 1235（低于隐藏参数 `__min_full_resource_pool_memory` = 2 GiB）拒绝，这还不能说明"资源不足"；补做 2 G 试建，得到真正的 `4733 resource not enough`。系统配置改动见 4.19 最后一条：归档已关闭、试建对象已删除，两项备份目的地配置与备份文件保留。

## 6 小结要点【待本人改写】
- 重要问题与处理：指导书多处结论与实测矛盾（§2.1.1"整个事务回滚"、§2.2.2 RR 出现异常、§2.3.1 示例把锁等待当死锁、RU≡RC），一律以"两会话时序表 + 服务端事务视图"取证后再下结论；预探与基线中的两条结论（RU 映射、语句超时回滚事务）也被实测修正。
- 收获：
  - 语句级失败（3819/1062/1205/6235/语句超时）与事务级失败（死锁 1213→6002、事务超时、空闲超时）是理解"原子性靠谁保证"的关键：语句原子性由 DBMS 自动保证，事务原子性要应用在出错后主动 ROLLBACK。
  - OB 用多版本快照实现隔离：RC 每条语句一个快照、RR 每个事务一个快照（第一条语句时建立），读不加锁；RR 是快照隔离，修改快照之后被改过的行会报 6235，SERIALIZABLE 与 RR 行为相同、允许写偏斜。
  - 丢失修改不是靠行锁就能防的（RC 下 T2 等到了锁，却写入了过期值），要用 FOR UPDATE 或原子 UPDATE。
  - 锁视图里能看到 TM/TR/TX 三类锁，等待者排队在持有者的 TX 上；死锁的牺牲者是开始最晚的事务，priority 字段直接编码了开始时间。
  - 只看 `@@transaction_isolation` 会被 SET TRANSACTION 骗，服务端事务视图才是事务真实的隔离级别。
- 建议：指导书 08 应删去 MySQL InnoDB 专属的死锁情形与 SQL Server 语法，补一个真正的环形死锁示例，并把"锁等待超时"与"死锁"分成两个实验。

## 附 A 指导书 08 勘误表

| # | 位置 | 指导书原写法 | 问题 | 本报告的做法 | 实测依据 |
|---|---|---|---|---|---|
| 1 | §1.2.1 | "现版本不提供关闭自动提交的功能，set autocommit=0 关闭失败" | 可以关闭：`@@autocommit` = 0，DML 隐式开启事务（IMPLICIT_ACTIVE），断开即回滚 | 演示关闭与断开回滚 | `logs/exp09/t2_commit_rollback.md` (d) |
| 2 | §1.2.1、§2.1.1 | 以 `END` 结束事务 | `END` → 1064，事务仍未结束 | COMMIT / ROLLBACK | `t1_check_update_err.log` (2c) |
| 3 | §2.1.1 分析 | "事务执行的话，则是整个事务回滚" | 只回滚失败语句，事务存活（同一 tx_id），之前的修改 COMMIT 后落库；与 §2.1.6 矛盾，§2.1.6 对 | 显式事务中失败前后各一次修改 + COMMIT/ROLLBACK 对照 | `t1_check_update_err.log` (2a)(2b) |
| 4 | §2.1.1～2.1.6 | 全部在 partsupp 上做，条件 `PS_AVAILQTY < 10` | 本数据 availqty 全为 1（A5），条件命中全表，"部分行越界""范围查询"都退化；§1.3 要求换表 | 换到 supplier / customer / part / nation | `t0_setup.log` ③ |
| 5 | §2.1.2 | "将 EARFCN 更新为 38950" | TD-LTE 实验遗留文字 | 忽略 | — |
| 6 | §2.1.3 分析 | "DDL 不会受到 rollback、commit 的影响" | 结论对但不完整：DDL 会**隐式提交**之前的 DML，并结束显式事务；DROP 再 ADD 同名列数据已丢失 | 加做隐式提交对照 | `t3_ddl_implicit_commit.md`、`t3_ddl_commit.md` |
| 7 | §2.1.4 分析 | "两次执行的结果没有不同" | 只比较了首尾；自动提交时中间状态曾对其他会话可见 | 第二会话观察中间状态 | `t4_insert_delete.md` |
| 8 | §2.1.5 | `SAVE TRANSACTION sp` / `ROLLBACK sp` | SQL Server 语法，均 1064 | `SAVEPOINT` / `ROLLBACK TO SAVEPOINT` | `t5_savepoint_err.log` (D) |
| 9 | §2.1.5 | 以 P_SIZE = 300 作标记 | 超出它自己在 §2.1.6 规定的 [1, 50] | 用新主键 40001～ 作标记 | `t5_savepoint_err.log` |
| 10 | §1.2.3 | "READ UNCOMMITTED 等价于 READ COMMITTED" | 设 RU 报 1235，级别**保持原值**（从 SERIALIZABLE 出发仍是 SERIALIZABLE），是拒绝不是映射 | 写明"不支持" | `t7_isolation_syntax_err.log` V1、V4b、V5、V6 |
| 11 | §1.2.3 | "SERIALIZABLE 等价于 REPEATABLE READ" | 变量与服务端都登记为 SERIALIZABLE；行为与 RR 相同（SI，允许写偏斜） | 区分"标签"与"行为" | `t7_ser_*.md`、`t7_ser_write_skew.md` |
| 12 | §1.2.3 方法(1) | `START TRANSACTION ISOLATION LEVEL …`；拼写 `READ COMMITED` / `READ UNCOMMITED` | 均 1064 | `SET [SESSION] TRANSACTION ISOLATION LEVEL …` | `t7_isolation_syntax_err.log` |
| 13 | §1.2.3 方法(2) | "开启事务后，在事务内部设置隔离级别" | 事务进行中 SET TRANSACTION → 1568；SET TRANSACTION 只影响下一个事务 | 在 START 之前设置 | `t7_set_txn_vs_session.md` ③ |
| 14 | §1.2.3 | "开启事务后，在事务内部查看该事务的隔离级别：SHOW VARIABLES" | 显示的是会话变量，看不出 SET TRANSACTION 的效果（变量 RC、服务端 RR） | 查 GV$OB_TRANSACTION_SCHEDULERS | `t7_isolation_syntax_err.log` S1 |
| 15 | §1.2.3 | "数据库的默认隔离级别无法更改" | `SET GLOBAL transaction_isolation` 可改租户默认值，新连接生效 | 演示后立即恢复 | `t7_global_isolation.md` |
| 16 | §1.2.3 | RR "只能读到事务开始之前已提交的数据" | 快照在事务第一条语句时建立；WITH CONSISTENT SNAPSHOT 不提前 | 写明快照时刻 | `t7_rr_snapshot_point.md` |
| 17 | §2.2.2 | RR 下出现不可重复读与幻读；分析前后矛盾；混入 SECTOR_ID / HEIGHT | 与 §1.2.3 表格矛盾；实测 RR 两者皆否；最可能是 T1 未真正以 RR 开启事务 | 每个会话取证变量 + 服务端登记 | `t7_rr_nonrepeatable.md`、`t7_rr_phantom.md`、`t7_set_txn_vs_session.md` |
| 18 | §1.2.3 | 可串行化"需要通过执行某种级别的加锁来完成" | OB 的 SERIALIZABLE 是快照隔离，不加读锁，允许写偏斜 | 写偏斜实验 | `t7_ser_write_skew.md` |
| 19 | §1.2.5.2 | "不支持表锁，只有互斥行锁" | DML 持有 TM（RX）表级意向锁；LOCK TABLES 可执行但无效果；离线 DDL 要等事务结束；行锁确实只有 X（LOCK IN SHARE MODE 也是 X） | 锁视图 + 行为验证 | `t9_lock_view.md`、`t10_lock_tables.md`、`t10_offline_ddl_vs_dml.md` |
| 20 | §1.2.5.8 | `ob_trx_lock_timeout` "默认为语句超时时间"；语句超时"返回语句超时对应的错误码" | 默认 −1（与 §2.3.2 属性表一致）；被语句超时截断的锁等待报 1205；锁超时只对显式事务生效 | 三种条件精确计时 | `t11_lockwait_*.md`、`t12_lock_params.log` |
| 21 | §2.3.1 示例 1 | 称"死锁"；"系统会自动判定发生死锁，回滚当前事务" | 实为锁等待超时：1205，只回滚该语句，事务可继续并提交 | 另构造环形死锁 | `t11_lockwait_default.md`、`t11_deadlock_ab.md` |
| 22 | §2.3.1 示例 2 | 同一行等待后"系统会自动判定发生死锁，回滚当前事务" | 同上（1205、语句级） | 同上 | `t10_row_lock.md` ③④ |
| 23 | §2.3.1 情形(1) | RR 下 FOR UPDATE 不存在的记录后双方插入会死锁 | InnoDB 间隙锁的行为；OB 无间隙锁，后插入者等待后报 6235，不死锁 | 复现 | `t11_case1_rr_forupdate_insert.md` |
| 24 | §2.3.1 情形(2) | RC 下主键冲突出错的事务"会获得一个互斥锁"，第三个事务来申请会死锁 | OB 中 1062 之后该事务不持有任何锁，第三个事务立即拿到锁 | 复现 | `t11_case2_rc_insert_dup.md` |
| 25 | §2.3.2 | `trx_try_wait_lock_timeout` | 4.2.1.7 中已不存在 | 用 `ob_trx_lock_timeout` / `ob_query_timeout` / `ob_trx_timeout` / `ob_trx_idle_timeout` | `t12_lock_params.log` |
| 26 | §1.4 | "自学 openGauss 事务管理" | 旧版遗留 | OceanBase | — |
| 27 | §1.2.1 (4) | "回滚到 SAVEPOINT 语句返回以下错误"（图缺失） | 实为 1305 savepoint does not exist | 写明错误码 | `t5_savepoint_err.log` |
| 28 | §2.4.5 | 备份前先部署 NFS | 多机部署的要求；单机单容器用数据卷内 `file://` 本地路径即可 | `file:///root/ob/backup/{archive,data}` | `t13b_archive_on_sys.log`、`t13f_backup_result_sys.log` |
| 29 | §2.4.7 | "全量备份过程中，可以实时查看全量备份进度"（未给查询） | 缺少进度 / 结果视图 | CDB_OB_BACKUP_JOBS / _JOB_HISTORY / _SET_FILES、CDB_OB_ARCHIVELOG | `t13e_wait_backup.log`、`t13f_backup_result_sys.log` |

## 附 B 截图清单
见 `evidence/SCREENSHOTS_TODO.md` 第 9 章 S9-1～S9-13：S9-1（T1 显式事务中 3819 只回滚该语句）、S9-2（T3 DDL 隐式提交对照，两窗口）、S9-3（RC 不可重复读，两窗口）、S9-4（RR 不发生 + 服务端隔离级别与快照）、S9-5（RR 当前读冲突 6235）、S9-6（SERIALIZABLE 写偏斜）、S9-7（RC 丢失修改）、S9-8（锁视图三时刻）、S9-9（1205 后事务仍可提交）、S9-10（死锁 1213 + COMMIT 6002）、S9-11（交换开始顺序后牺牲者变为 A + priority 解码）、S9-12（RU 被拒与 SET TRANSACTION 变量看不出）、S9-13（备份任务视图）。
