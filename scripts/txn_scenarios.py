# -*- coding: utf-8 -*-
"""
txn_scenarios.py —— 第 9 章并发 / 多会话场景的"步骤表"（由 txn_harness.py 执行）

约定：
  * 会话 s1=窗口1（事务 T1 / A）、s2=窗口2（事务 T2 / B）、mon=窗口3（监控，自动提交，只读系统视图）。
  * 每个场景的 setup 把用到的 e09_ 行重置为已知值（以金表为准）；teardown 再复原。
  * exp=(...) 是"预期"，来源写在 note 或场景 purpose 里（指导书 §1.2.3 的预测 / 任务卡预测）；
    实测不符时 harness 标 ✘，不改预期——差异本身就是要分析的现象。
  * 余额基准（金表）：supplier 1 = 5755.94，2 = 4032.68，3 = 4192.40，4 = 4641.08；customer 100 = 9889.89。
"""
from txn_harness import Scenario, S, SLEEP, JOIN, DISCONNECT, CONNECT, HDR_SQL

SCENARIOS = {}


def add(sc):
    SCENARIOS[sc.name] = sc
    return sc


# ----------------------------------------------------------------------------- 公共片段
RESET_SUPP = [
    "DELETE FROM e09_supplier WHERE s_suppkey > 2000",
    "UPDATE e09_supplier e JOIN supplier g ON g.s_suppkey = e.s_suppkey "
    "SET e.s_acctbal = g.s_acctbal, e.s_comment = g.s_comment "
    "WHERE e.s_acctbal <> g.s_acctbal OR e.s_comment <> g.s_comment",
]
RESET_CUST = [
    "DELETE FROM e09_customer WHERE c_custkey > 30000",
    "UPDATE e09_customer e JOIN customer g ON g.c_custkey = e.c_custkey "
    "SET e.c_acctbal = g.c_acctbal, e.c_comment = g.c_comment "
    "WHERE e.c_acctbal <> g.c_acctbal OR e.c_comment <> g.c_comment",
]
REBUILD_NATION = [
    "DROP TABLE IF EXISTS e09_t3_tmp",
    "DROP TABLE IF EXISTS e09_nation",
    "CREATE TABLE e09_nation LIKE nation",
    "INSERT INTO e09_nation SELECT * FROM nation",
]

ISO_Q = "SELECT @@transaction_isolation AS iso, CONNECTION_ID() AS conn_id"
SCHED_Q = ("SELECT session_id, tx_id, state, isolation_level, snapshot_version, active_time "
           "FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id IN ({s1id}, {s2id}) ORDER BY session_id")
LOCKS_Q = ("SELECT trans_id, type, id1, id2, lmode, request, ctime, ROUND(ctime/1000000) AS ctime_s, block "
           "FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2")
SUPP1 = "SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 1"
SUPP12 = "SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey"
RANGE_Q = ("SELECT COUNT(*) AS n, GROUP_CONCAT(s_suppkey ORDER BY s_suppkey) AS suppkeys "
           "FROM e09_supplier WHERE s_suppkey BETWEEN 1991 AND 2010")
INS_2005 = ("INSERT INTO e09_supplier (s_suppkey, s_name, s_address, s_nationkey, s_phone, s_acctbal, s_comment) "
            "VALUES (2005, 'Supplier#000002005', 'p4 phantom', 3, '13-000-000-2005', 100.00, 'inserted by T2')")
CUST100 = "SELECT c_acctbal FROM e09_customer WHERE c_custkey = 100"
CUST_RANGE = "SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_custkey BETWEEN 100 AND 109"

HDR1 = S("s1", HDR_SQL, save="s1id", note="窗口1 身份：CONNECTION_ID / autocommit / 隔离级别")
HDR2 = S("s2", HDR_SQL, save="s2id", note="窗口2 身份")
HDRM = S("mon", HDR_SQL, note="监控窗口身份")

LEVELS = {  # 标签: (SET 语句里的写法, @@transaction_isolation 应显示的值)
    "ru": ("READ UNCOMMITTED", "READ-COMMITTED"),     # 实测：SET … READ UNCOMMITTED 被拒（1235），级别保持连接时的默认 RC
    "rc": ("READ COMMITTED", "READ-COMMITTED"),
    "rr": ("REPEATABLE READ", "REPEATABLE-READ"),
    "ser": ("SERIALIZABLE", "SERIALIZABLE"),          # E18：变量层面不映射为 RR
}
LEVEL_CN = {"ru": "读未提交", "rc": "读已提交", "rr": "可重复读", "ser": "可串行化"}


def set_level(tag):
    lv, var = LEVELS[tag]
    if tag == "ru":   # E18 记为"映射为 RC"；本阶段实测为"拒绝（1235），变量保持原值"——见 t7_isolation_syntax_err.log V1/V4b/V5
        return [
            S("s1", f"SET SESSION TRANSACTION ISOLATION LEVEL {lv}", exp=("err", 1235), note="RU 不被支持：报 1235"),
            S("s2", f"SET SESSION TRANSACTION ISOLATION LEVEL {lv}", exp=("err", 1235), note="RU 不被支持：报 1235"),
            S("s1", ISO_Q, exp=("val", var), note="SET 失败，保持连接时的默认 RC"),
            S("s2", ISO_Q, exp=("val", var), note="SET 失败，保持连接时的默认 RC"),
        ]
    return [
        S("s1", f"SET SESSION TRANSACTION ISOLATION LEVEL {lv}", note="整个会话生效"),
        S("s2", f"SET SESSION TRANSACTION ISOLATION LEVEL {lv}", note="整个会话生效"),
        S("s1", ISO_Q, exp=("val", var), note="隔离级别取证（窗口1）"),
        S("s2", ISO_Q, exp=("val", var), note="隔离级别取证（窗口2）"),
    ]


# ============================================================================ T2 commit / rollback
add(Scenario(
    "t2_commit_rollback", "T2 两种模式下的 COMMIT / ROLLBACK（指导书 §2.1.2）",
    "e09_customer 中 c_custkey 100～109 的 10 个客户余额各加 100：显式事务分别以 COMMIT、ROLLBACK 结束；"
    "自动提交模式下每条语句立即提交；SET autocommit=0 后不提交就断开，修改丢失。每一步都由独立会话 s2 核验。",
    {"s1": "执行事务 T1", "s2": "独立会话：在 T1 之外查询验证"},
    setup=RESET_CUST, teardown=RESET_CUST,
    steps=[
        HDR1, HDR2,
        # (a) 显式事务 + COMMIT
        S("s1", "START TRANSACTION", note="(a) 显式事务，以 COMMIT 结束"),
        S("s1", CUST_RANGE, note="Step1 查询（基准 10 行，合计 44429.76）"),
        S("s1", "UPDATE e09_customer SET c_acctbal = c_acctbal + 100 WHERE c_custkey BETWEEN 100 AND 109",
          exp=("rc", 10), note="Step2 更新"),
        S("s1", CUST_RANGE, note="Step3 事务内再查（看得到自己的修改）"),
        S("s2", CUST_RANGE, note="提交前，独立会话看不到"),
        S("s1", "COMMIT"),
        S("s2", CUST_RANGE, note="提交后，独立会话看到 +1000"),
        # (b) 显式事务 + ROLLBACK
        S("s1", "START TRANSACTION", note="(b) 显式事务，以 ROLLBACK 结束"),
        S("s1", CUST_RANGE),
        S("s1", "UPDATE e09_customer SET c_acctbal = c_acctbal + 100 WHERE c_custkey BETWEEN 100 AND 109",
          exp=("rc", 10)),
        S("s1", CUST_RANGE, note="事务内 +1000"),
        S("s1", "ROLLBACK"),
        S("s1", CUST_RANGE, note="回滚后本会话"),
        S("s2", CUST_RANGE, note="回滚后独立会话：仍是 (a) 提交后的值"),
        # (c) 自动提交
        S("s1", "UPDATE e09_customer SET c_acctbal = c_acctbal + 100 WHERE c_custkey BETWEEN 100 AND 109",
          exp=("rc", 10), note="(c) 自动提交模式：单条 UPDATE"),
        S("s2", CUST_RANGE, note="立即可见（已自动提交）"),
        S("s1", "ROLLBACK", note="自动提交后再 ROLLBACK：无事务可回滚"),
        S("s2", CUST_RANGE, note="ROLLBACK 无效果"),
        # (d) SET autocommit = 0 后不提交就断开
        S("s1", "SET autocommit = 0", note="(d) 关闭自动提交（指导书称'不再支持关闭'）"),
        S("s1", "SELECT @@autocommit AS ac", exp=("val", 0)),
        S("s1", "UPDATE e09_customer SET c_acctbal = c_acctbal + 100 WHERE c_custkey BETWEEN 100 AND 109",
          exp=("rc", 10), note="没有 START TRANSACTION，但隐式开启了事务"),
        S("s1", CUST_RANGE, note="本会话看到 +100×10"),
        S("s2", CUST_RANGE, note="独立会话看不到（未提交）"),
        S("s2", "SELECT session_id, tx_id, state FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = {s1id}",
          manual="SELECT session_id, tx_id, state FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = <窗口1的CONNECTION_ID>",
          note="服务端：窗口1 有一个活动事务"),
        DISCONNECT("s1", note="不 COMMIT 直接断开"),
        S("s2", CUST_RANGE, note="断开后：修改丢失"),
        S("s2", "SELECT COUNT(*) AS tx_rows FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = {s1id}",
          manual="SELECT COUNT(*) AS tx_rows FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = <窗口1的CONNECTION_ID>",
          note="断开后立刻查（服务端清理会话是异步的，十几毫秒内可能仍为 1）"),
        SLEEP(1, "（给服务端 1 s 清理断开的会话）"),
        S("s2", "SELECT COUNT(*) AS tx_rows FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = {s1id}",
          manual="SELECT COUNT(*) AS tx_rows FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = <窗口1的CONNECTION_ID>",
          exp=("val", 0), note="1 s 后：事务已随连接回滚"),
        S("s2", CUST_RANGE, note="再确认：修改不在"),
        CONNECT("s1"),
        S("s1", HDR_SQL, note="新连接 autocommit 恢复为 1"),
    ],
    conclusion_hint="(a) COMMIT 后独立会话可见；(b) ROLLBACK 后回到 (a) 的结果；(c) 自动提交下 ROLLBACK 无效；"
                    "(d) autocommit=0 可以设置成功，UPDATE 隐式开启事务，断开连接即回滚。",
))

# ============================================================================ T3 DDL 与事务
_COLQ = ("SELECT COUNT(*) AS has_n_comment FROM information_schema.COLUMNS "
         "WHERE table_schema = DATABASE() AND table_name = 'e09_nation' AND column_name = 'n_comment'")
_NAT = "SELECT n_nationkey, n_name, n_comment FROM e09_nation WHERE n_nationkey <= 1 ORDER BY n_nationkey"

for _end in ("COMMIT", "ROLLBACK"):
    add(Scenario(
        f"t3_ddl_{_end.lower()}", f"T3 显式事务中 DROP + ADD COLUMN，以 {_end} 结束（指导书 §2.1.3）",
        f"e09_nation（25 行）：START TRANSACTION → DROP COLUMN n_comment → ADD COLUMN n_comment → {_end}；"
        "独立会话 s2 在每步之后查列是否存在、原数据是否还在。",
        {"s1": "执行 DDL 事务", "s2": "独立会话：查看表结构与数据"},
        setup=REBUILD_NATION, teardown=REBUILD_NATION,
        steps=[
            HDR1, HDR2,
            S("s2", _NAT, note="原始数据"),
            S("s1", "START TRANSACTION"),
            S("s1", "ALTER TABLE e09_nation DROP COLUMN n_comment", note="Step1 删除列"),
            S("s2", _COLQ, exp=("val", 0), note="另一会话：列已不存在"),
            S("s2", _NAT, exp=("err", 1054), note="查被删的列"),
            S("s1", "ALTER TABLE e09_nation ADD COLUMN n_comment VARCHAR(152)", note="Step2 加回同名列"),
            S("s1", _end),
            S("s2", _COLQ, exp=("val", 1), note=f"{_end} 之后：列存在"),
            S("s2", _NAT, note="原 n_comment 内容已丢失（新列为 NULL）"),
            S("s2", "SELECT COUNT(*) AS rows_total, COUNT(n_comment) AS non_null_comment FROM e09_nation"),
        ],
        conclusion_hint=f"DDL 立即生效且不能被 {_end} 撤销；DROP 掉的列数据不可恢复。",
    ))

add(Scenario(
    "t3_create_drop_table", "T3 显式事务中 CREATE TABLE / DROP TABLE + ROLLBACK（指导书 §2.1.3 扩展）",
    "START TRANSACTION → CREATE TABLE → ROLLBACK：表是否还在；START TRANSACTION → DROP TABLE → ROLLBACK：表是否回来。",
    {"s1": "执行 DDL 事务", "s2": "独立会话：查看表是否存在"},
    setup=REBUILD_NATION, teardown=REBUILD_NATION,
    steps=[
        HDR1, HDR2,
        S("s1", "START TRANSACTION"),
        S("s1", "CREATE TABLE e09_t3_tmp (id INT PRIMARY KEY, note VARCHAR(20))"),
        S("s1", "INSERT INTO e09_t3_tmp VALUES (1, 'row in txn')", exp=("rc", 1)),
        S("s1", "ROLLBACK"),
        S("s2", "SELECT COUNT(*) AS tbl FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name = 'e09_t3_tmp'",
          exp=("val", 1), note="CREATE TABLE 未被回滚"),
        S("s2", "SELECT * FROM e09_t3_tmp", note="CREATE 隐式提交后事务已结束，INSERT 在自动提交下执行——ROLLBACK 撤不掉它？"),
        S("s1", "START TRANSACTION"),
        S("s1", "DROP TABLE e09_t3_tmp"),
        S("s1", "ROLLBACK"),
        S("s2", "SELECT COUNT(*) AS tbl FROM information_schema.TABLES WHERE table_schema = DATABASE() AND table_name = 'e09_t3_tmp'",
          exp=("val", 0), note="DROP TABLE 未被回滚（recyclebin=0，表彻底删除）"),
    ],
    conclusion_hint="CREATE/DROP TABLE 同样立即生效，ROLLBACK 无法撤销；CREATE 隐式结束了显式事务，之后的 INSERT 落在自动提交模式下。",
))

add(Scenario(
    "t3_ddl_implicit_commit", "T3 关键对照：事务中 UPDATE 后执行 ALTER TABLE，UPDATE 是否被隐式提交",
    "START TRANSACTION → UPDATE e09_nation（未提交）→ ALTER TABLE → ROLLBACK；s2 在 ALTER 前后、ROLLBACK 后各查一次；"
    "并查服务端事务表确认 s1 的事务在 ALTER 时结束。",
    {"s1": "事务：DML 后接 DDL", "s2": "独立会话：观察 UPDATE 何时对外可见"},
    setup=REBUILD_NATION, teardown=REBUILD_NATION,
    steps=[
        HDR1, HDR2,
        S("s1", "START TRANSACTION"),
        S("s1", "UPDATE e09_nation SET n_comment = 'T3 uncommitted update' WHERE n_nationkey = 0", exp=("rc", 1)),
        S("s2", "SELECT n_comment FROM e09_nation WHERE n_nationkey = 0", note="ALTER 之前：看不到未提交的修改"),
        S("s2", "SELECT session_id, tx_id, state FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = {s1id}",
          manual="SELECT session_id, tx_id, state FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = <窗口1的CONNECTION_ID>",
          exp=("rows", 1), note="窗口1 有活动事务"),
        S("s1", "ALTER TABLE e09_nation ADD COLUMN n_flag INT", note="DDL"),
        S("s2", "SELECT n_comment FROM e09_nation WHERE n_nationkey = 0",
          exp=("val", "T3 uncommitted update"), note="ALTER 之后：UPDATE 已对外可见 → 被隐式提交"),
        S("s2", "SELECT COUNT(*) AS tx_rows FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = {s1id}",
          manual="SELECT COUNT(*) AS tx_rows FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS WHERE session_id = <窗口1的CONNECTION_ID>",
          exp=("val", 0), note="窗口1 的事务已结束"),
        S("s1", "ROLLBACK", note="此时 ROLLBACK 已无事务可回滚"),
        S("s2", "SELECT n_comment FROM e09_nation WHERE n_nationkey = 0",
          exp=("val", "T3 uncommitted update"), note="ROLLBACK 之后：修改仍在"),
        S("s2", "SELECT COUNT(*) AS has_n_flag FROM information_schema.COLUMNS WHERE table_schema = DATABASE() "
                "AND table_name = 'e09_nation' AND column_name = 'n_flag'", exp=("val", 1)),
    ],
    conclusion_hint="DDL 先隐式提交当前事务、再执行，之后的 ROLLBACK 对 DDL 前的 DML 也无效。",
))

# ============================================================================ T4 多条 insert / delete
_T4Q = "SELECT COUNT(*) AS n, SUM(c_acctbal) AS total FROM e09_customer WHERE c_acctbal < -990"
_T4INS = ("INSERT INTO e09_customer (c_custkey, c_name, c_address, c_nationkey, c_phone, c_acctbal, c_mktsegment, c_comment) "
          "VALUES (30001, 'Customer#000030001', 'p4 t4 addr', 0, '10-000-000-0001', -995.00, 'BUILDING', 'p4 t4 insert/delete')")
_T4DEL = "DELETE FROM e09_customer WHERE c_custkey = 30001"
add(Scenario(
    "t4_insert_delete", "T4 多条 insert/delete：自动提交 vs 显式事务（指导书 §2.1.4）",
    "e09_customer 中 c_acctbal < -990 的客户（23 个）：查询 → 插入一个余额 -995 的新客户 → 删除它 → 再查询；"
    "先在自动提交模式、再在显式事务中各做一遍；s2 在插入之后、删除之前查询，观察中间状态是否对外可见。",
    {"s1": "执行 查询→插入→删除→查询", "s2": "独立会话：观察中间状态"},
    setup=RESET_CUST, teardown=RESET_CUST,
    steps=[
        HDR1, HDR2,
        S("s1", _T4Q, exp=("val", 23), note="(1) 自动提交模式 Step1"),
        S("s1", _T4INS, exp=("rc", 1), note="Step2 插入（立即提交）"),
        S("s2", _T4Q, exp=("val", 24), note="中间状态对外可见"),
        S("s1", _T4DEL, exp=("rc", 1), note="Step3 删除（立即提交）"),
        S("s1", _T4Q, exp=("val", 23), note="Step4"),
        S("s1", "START TRANSACTION", note="(2) 显式事务"),
        S("s1", _T4Q, exp=("val", 23), note="Step1"),
        S("s1", _T4INS, exp=("rc", 1), note="Step2 插入（未提交）"),
        S("s1", _T4Q, exp=("val", 24), note="本事务内看得到"),
        S("s2", _T4Q, exp=("val", 23), note="中间状态对外不可见（隔离性）"),
        S("s1", _T4DEL, exp=("rc", 1), note="Step3 删除"),
        S("s1", _T4Q, exp=("val", 23), note="Step4"),
        S("s1", "COMMIT"),
        S("s2", _T4Q, exp=("val", 23), note="提交后"),
    ],
    conclusion_hint="两种方式最终结果相同（指导书的结论只到这一步）；区别在中间状态：自动提交时插入的行曾对其他会话可见，"
                    "显式事务中从未可见。",
))

# ============================================================================ T7 隔离级别 × 三种异常
def t7_dirty(tag):
    lv, var = LEVELS[tag]
    return add(Scenario(
        f"t7_{tag}_dirty", f"T7 {LEVEL_CN[tag]}（{lv}）× 脏读",
        f"指导书 §2.2 (1)：T1 修改供应商 1 的余额（+1000）未提交，T2 读取，T1 回滚。预测（§1.2.3）：不发生脏读。"
        + ("注意：OB 拒绝设置 READ UNCOMMITTED（1235），本场景实际运行在会话默认的 READ COMMITTED 下。" if tag == "ru" else ""),
        {"s1": "事务 T1（写者）", "s2": "事务 T2（读者）", "mon": "监控：服务端登记的事务隔离级别"},
        setup=RESET_SUPP, teardown=RESET_SUPP,
        steps=[HDR1, HDR2, HDRM] + set_level(tag) + [
            S("s2", SUPP1, exp=("val", "5755.94"), note="Step1 隐式独立事务读原值"),
            S("s1", "START TRANSACTION"), S("s2", "START TRANSACTION", note="Step2 创建并发事务 T1、T2"),
            S("s1", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1",
              exp=("rc", 1), note="Step3 T1 修改（未提交）"),
            S("s1", SUPP1, exp=("val", "6755.94"), note="T1 看得到自己的修改"),
            S("s2", SUPP1, exp=("val", "5755.94"), note="Step4 T2 读：若为 6755.94 则发生脏读"),
            S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>"),
              note="两事务的服务端隔离级别"),
            S("s2", "COMMIT", note="Step4 T2 提交"),
            S("s1", "ROLLBACK", note="Step5 T1 回滚"),
            S("s2", SUPP1, exp=("val", "5755.94"), note="回滚后"),
        ],
    ))


def t7_nonrep(tag):
    lv, var = LEVELS[tag]
    happens = tag in ("rc", "ru")
    return add(Scenario(
        f"t7_{tag}_nonrepeatable", f"T7 {LEVEL_CN[tag]}（{lv}）× 不可重复读",
        f"指导书 §2.2 (2)：T1 读供应商 1 的余额 → T2 改为 +1000 并提交 → T1 再读。"
        f"预测（§1.2.3）：{'发生' if happens else '不发生'}不可重复读。",
        {"s1": "事务 T1（两次读）", "s2": "事务 T2（修改并提交）", "mon": "监控：服务端登记的事务隔离级别与快照"},
        setup=RESET_SUPP, teardown=RESET_SUPP,
        steps=[HDR1, HDR2, HDRM] + set_level(tag) + [
            S("s1", "START TRANSACTION"), S("s2", "START TRANSACTION", note="Step1 创建并发事务 T1、T2"),
            S("s1", SUPP1, exp=("val", "5755.94"), note="Step2 T1 第一次读"),
            S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1", exp=("rc", 1),
              note="Step3 T2 修改"),
            S("s2", "COMMIT", note="Step3 T2 提交"),
            S("s1", SUPP1, exp=("val", "6755.94" if happens else "5755.94"),
              note="Step4 T1 第二次读：与第一次不同即不可重复读"),
            S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>"),
              note="T1 的服务端隔离级别与快照版本"),
            S("s1", "COMMIT", note="Step4 T1 提交"),
            S("s1", SUPP1, exp=("val", "6755.94"), note="T1 结束后再读"),
        ],
    ))


def t7_phantom(tag):
    lv, var = LEVELS[tag]
    happens = tag in ("rc", "ru")
    return add(Scenario(
        f"t7_{tag}_phantom", f"T7 {LEVEL_CN[tag]}（{lv}）× 幻读",
        f"指导书 §2.2 (3)：T1 范围查询 s_suppkey ∈ [1991, 2010]（10 行）→ T2 插入 2005 并提交 → T1 再查。"
        f"预测（§1.2.3）：{'发生' if happens else '不发生'}幻读。",
        {"s1": "事务 T1（两次范围查询）", "s2": "事务 T2（插入并提交）", "mon": "监控：服务端登记的事务隔离级别与快照"},
        setup=RESET_SUPP, teardown=RESET_SUPP,
        steps=[HDR1, HDR2, HDRM] + set_level(tag) + [
            S("s1", "START TRANSACTION"), S("s2", "START TRANSACTION", note="Step1 创建并发事务 T1、T2"),
            S("s1", RANGE_Q, exp=("val", 10), note="Step2 T1 范围查询"),
            S("s2", INS_2005, exp=("rc", 1), note="Step3 T2 插入范围内的新行"),
            S("s2", "COMMIT", note="Step3 T2 提交"),
            S("s1", RANGE_Q, exp=("val", 11 if happens else 10), note="Step4 T1 再查：多出 2005 即幻读"),
            S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>"),
              note="T1 的服务端隔离级别与快照版本"),
            S("s1", "COMMIT", note="Step4 T1 提交"),
            S("s1", RANGE_Q, exp=("val", 11), note="T1 结束后再查"),
        ],
    ))


for _tag in ("rc", "rr", "ser"):
    t7_dirty(_tag)
    t7_nonrep(_tag)
    t7_phantom(_tag)
t7_dirty("ru")

add(Scenario(
    "t7_rr_for_update", "T7 加做：可重复读下 快照读 vs 当前读（SELECT … FOR UPDATE / UPDATE）",
    "RR 事务 T1 读到 5755.94 后，T2 把供应商 1 改为 +1000 并提交；T1 再普通读、FOR UPDATE 读、基于当前值 UPDATE，观察各读到哪个版本。",
    {"s1": "RR 事务 T1", "s2": "自动提交的修改者", "mon": "监控"},
    setup=RESET_SUPP, teardown=RESET_SUPP,
    steps=[HDR1, HDR2, HDRM,
           S("s1", "SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ"),
           S("s1", ISO_Q, exp=("val", "REPEATABLE-READ")),
           S("s1", "START TRANSACTION"),
           S("s1", SUPP1, exp=("val", "5755.94"), note="快照读（建立快照）"),
           S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1", exp=("rc", 1),
             note="自动提交"),
           S("s1", SUPP1, exp=("val", "5755.94"), note="快照读：仍是旧值"),
           S("s1", SUPP1 + " FOR UPDATE", note="当前读：读最新已提交版本并加锁？"),
           S("s1", SUPP1, note="FOR UPDATE 之后再普通读"),
           S("s1", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1", note="基于当前值更新"),
           S("s1", SUPP1, note="更新后本事务读"),
           S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>")),
           S("s1", "COMMIT"),
           S("s2", SUPP1, note="最终值：6756.94 表示 T2 的 +1000 与 T1 的 +1 都在"),
           ],
))

add(Scenario(
    "t7_rr_snapshot_point", "T7 加做：可重复读的快照在何时建立（START TRANSACTION 还是第一条读）",
    "RR：①START TRANSACTION 后先不读，T2 提交 +1000，T1 第一次读看到哪个值；②START TRANSACTION WITH CONSISTENT SNAPSHOT 后同样操作；"
    "mon 在各时刻查 T1 的 snapshot_version。",
    {"s1": "RR 事务 T1", "s2": "自动提交的修改者", "mon": "监控：T1 的快照版本"},
    setup=RESET_SUPP, teardown=RESET_SUPP,
    steps=[HDR1, HDR2, HDRM,
           S("s1", "SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ"),
           S("s1", ISO_Q, exp=("val", "REPEATABLE-READ")),
           S("s1", "START TRANSACTION", note="① 普通 START TRANSACTION"),
           S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>"),
             note="START TRANSACTION 后、第一条语句前"),
           S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1", exp=("rc", 1)),
           S("s1", SUPP1, note="第一次读：6755.94 → 快照在第一条读时建立；5755.94 → 在 START 时建立"),
           S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>"), note="第一次读之后"),
           S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1", exp=("rc", 1)),
           S("s1", SUPP1, note="第二次读（应与第一次相同）"),
           S("s1", "COMMIT"),
           S("s1", "START TRANSACTION WITH CONSISTENT SNAPSHOT", note="② 立即建立快照"),
           S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>")),
           S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1", exp=("rc", 1)),
           S("s1", SUPP1, note="第一次读：若为 7755.94 → WITH CONSISTENT SNAPSHOT 生效"),
           S("s1", "COMMIT"),
           S("s1", SUPP1, note="事务外"),
           ],
))

# 写偏斜：业务约束"供应商 1、2 的余额之和不能为负"，两个事务各自检查后各扣一边
_SKEW_SETUP = RESET_SUPP + ["UPDATE e09_supplier SET s_acctbal = 100 WHERE s_suppkey IN (1, 2)"]
_SUM12 = "SELECT SUM(s_acctbal) AS sum12 FROM e09_supplier WHERE s_suppkey IN (1, 2)"


def write_skew(tag):
    lv, var = LEVELS[tag]
    return add(Scenario(
        f"t7_{tag}_write_skew", f"T7 加做：{LEVEL_CN[tag]}（{lv}）× 写偏斜",
        "业务约束：供应商 1、2 的余额之和 ≥ 0（初值各 100）。T1、T2 各读两行之和（200），各自判断'扣 150 后仍 ≥ 0'，"
        "T1 扣 1 号、T2 扣 2 号，都提交。真正可串行化应拒绝其一；若都成功，和变为 -100，约束被破坏。",
        {"s1": "事务 T1（扣 1 号）", "s2": "事务 T2（扣 2 号）", "mon": "监控"},
        setup=_SKEW_SETUP, teardown=RESET_SUPP,
        steps=[HDR1, HDR2, HDRM] + set_level(tag) + [
            S("s1", "START TRANSACTION"), S("s2", "START TRANSACTION"),
            S("s1", _SUM12, exp=("val", "200.00"), note="T1 检查：和 = 200，扣 150 后 50 ≥ 0"),
            S("s2", _SUM12, exp=("val", "200.00"), note="T2 检查：同样通过"),
            S("s1", "UPDATE e09_supplier SET s_acctbal = s_acctbal - 150 WHERE s_suppkey = 1", note="T1 扣 1 号"),
            S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal - 150 WHERE s_suppkey = 2", note="T2 扣 2 号（不同行，无锁冲突）"),
            S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>")),
            S("s1", "COMMIT"),
            S("s2", "COMMIT", note="若成功则两事务都提交"),
            S("mon", "SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (1, 2) ORDER BY s_suppkey"),
            S("mon", _SUM12, note="和为 -100.00 即发生写偏斜"),
        ],
    ))


write_skew("rr")
write_skew("ser")

add(Scenario(
    "t7_set_txn_vs_session", "T7 SET TRANSACTION（仅下一个事务）与 SET SESSION（整个会话）的区别",
    "用'不可重复读'作为行为探针：RR 生效时第二次读与第一次相同，RC 生效时不同。依次测：SET TRANSACTION 后的第 1、2 个事务；"
    "SET SESSION 后的第 1、2 个事务；事务进行中再 SET TRANSACTION。mon 每次查服务端登记的隔离级别。",
    {"s1": "被测会话（初始 RC）", "s2": "自动提交的修改者（每次 +1000）", "mon": "监控：服务端登记的隔离级别"},
    setup=RESET_SUPP, teardown=RESET_SUPP,
    steps=[HDR1, HDR2, HDRM,
           S("s1", "SELECT @@transaction_isolation AS iso, @@session.transaction_isolation AS sess_iso, "
                   "@@global.transaction_isolation AS glob_iso", note="初始"),
           # ① SET TRANSACTION
           S("s1", "SET TRANSACTION ISOLATION LEVEL REPEATABLE READ", note="① 只对下一个事务生效"),
           S("s1", "SELECT @@transaction_isolation AS iso, @@session.transaction_isolation AS sess_iso",
             note="变量能否看出下一个事务的级别？"),
           S("s1", "START TRANSACTION", note="①-第 1 个事务"),
           S("s1", SUPP1, exp=("val", "5755.94")),
           S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>"), note="服务端级别"),
           S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1", exp=("rc", 1)),
           S("s1", SUPP1, exp=("val", "5755.94"), note="RR 生效则不变"),
           S("s1", "COMMIT"),
           S("s1", "START TRANSACTION", note="①-第 2 个事务（未再设置）"),
           S("s1", SUPP1, exp=("val", "6755.94")),
           S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>"), note="服务端级别"),
           S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1", exp=("rc", 1)),
           S("s1", SUPP1, exp=("val", "7755.94"), note="回到 RC：变了"),
           S("s1", "COMMIT"),
           # ② SET SESSION
           S("s1", "SET SESSION TRANSACTION ISOLATION LEVEL REPEATABLE READ", note="② 整个会话生效"),
           S("s1", "SELECT @@transaction_isolation AS iso, @@session.transaction_isolation AS sess_iso"),
           S("s1", "START TRANSACTION", note="②-第 1 个事务"),
           S("s1", SUPP1, exp=("val", "7755.94")),
           S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1", exp=("rc", 1)),
           S("s1", SUPP1, exp=("val", "7755.94"), note="RR：不变"),
           S("s1", "COMMIT"),
           S("s1", "START TRANSACTION", note="②-第 2 个事务"),
           S("s1", SUPP1, exp=("val", "8755.94")),
           S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>"), note="服务端级别"),
           S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1000 WHERE s_suppkey = 1", exp=("rc", 1)),
           S("s1", SUPP1, exp=("val", "8755.94"), note="仍是 RR"),
           S("s1", "COMMIT"),
           # ③ 事务进行中 SET TRANSACTION（指导书 §1.2.3 方法(2)"开启事务后在事务内部设置"）
           S("s1", "START TRANSACTION", note="③ 事务内部再设置"),
           S("s1", SUPP1),
           S("s1", "SET TRANSACTION ISOLATION LEVEL READ COMMITTED", note="MySQL 会报 1568"),
           S("s1", "SELECT @@transaction_isolation AS iso"),
           S("s1", "COMMIT"),
           S("s1", "SET SESSION TRANSACTION ISOLATION LEVEL READ COMMITTED", note="复原"),
           ],
))

# ============================================================================ T8 丢失修改
_C100_RESET = RESET_CUST


def lost_update(tag):
    lv, var = LEVELS[tag]
    return add(Scenario(
        f"t8_lost_update_{tag}", f"T8 丢失修改：应用层'读-改-写'（{LEVEL_CN[tag]} {lv}）",
        "客户 100 余额 9889.89。T1、T2 各自把余额读进应用（harness 的 Python 变量），各扣 100 后写回 `SET c_acctbal = <读到的值-100>`。"
        "T1 先写（未提交）→ T2 写被行锁阻塞 → T1 提交 → T2 写入并提交。正确结果应为 9689.89。",
        {"s1": "事务 T1（扣款 100）", "s2": "事务 T2（扣款 100）"},
        setup=_C100_RESET, teardown=_C100_RESET,
        steps=[HDR1, HDR2] + set_level(tag) + [
            S("s1", "SET ob_query_timeout = 120000000", note="持锁方调大语句超时（预探结论 5）"),
            S("s2", "SET ob_query_timeout = 120000000"),
            S("s1", "START TRANSACTION"), S("s2", "START TRANSACTION"),
            S("s1", CUST100, save="b1", exp=("val", "9889.89"), note="T1 读到应用层：b1"),
            S("s2", CUST100, save="b2", exp=("val", "9889.89"), note="T2 读到应用层：b2"),
            S("s1", "UPDATE e09_customer SET c_acctbal = {b1} - 100 WHERE c_custkey = 100",
              manual="UPDATE e09_customer SET c_acctbal = 9889.89 - 100 WHERE c_custkey = 100", exp=("rc", 1),
              note="T1 写回 b1-100"),
            S("s2", "UPDATE e09_customer SET c_acctbal = {b2} - 100 WHERE c_custkey = 100",
              manual="UPDATE e09_customer SET c_acctbal = 9889.89 - 100 WHERE c_custkey = 100",
              block=True, wait=3, note="T2 写回 b2-100：等 T1 的行锁"),
            S("s1", "COMMIT", note="T1 提交，释放行锁"),
            JOIN("s2"),
            S("s2", CUST100, note="T2 写后自己读"),
            S("s2", "COMMIT"),
            S("s1", CUST100, note="最终值：9789.89 → 一次扣款丢失；9689.89 → 正确"),
        ],
    ))


lost_update("rc")
lost_update("rr")

add(Scenario(
    "t8_fix_for_update", "T8 修复一：SELECT … FOR UPDATE 加锁读（RC）",
    "同 t8_lost_update_rc，但读取改为 FOR UPDATE：T2 的加锁读要等 T1 提交，读到的是 T1 写后的值。",
    {"s1": "事务 T1", "s2": "事务 T2"},
    setup=_C100_RESET, teardown=_C100_RESET,
    steps=[HDR1, HDR2,
           S("s1", "SET ob_query_timeout = 120000000"), S("s2", "SET ob_query_timeout = 120000000"),
           S("s1", ISO_Q, exp=("val", "READ-COMMITTED")), S("s2", ISO_Q, exp=("val", "READ-COMMITTED")),
           S("s1", "START TRANSACTION"), S("s2", "START TRANSACTION"),
           S("s1", CUST100 + " FOR UPDATE", save="b1", exp=("val", "9889.89"), note="T1 加锁读"),
           S("s2", CUST100 + " FOR UPDATE", save="b2", block=True, wait=3, note="T2 加锁读：被阻塞"),
           S("s1", "UPDATE e09_customer SET c_acctbal = {b1} - 100 WHERE c_custkey = 100",
             manual="UPDATE e09_customer SET c_acctbal = 9889.89 - 100 WHERE c_custkey = 100", exp=("rc", 1)),
           S("s1", "COMMIT"),
           JOIN("s2"),
           S("s2", "UPDATE e09_customer SET c_acctbal = {b2} - 100 WHERE c_custkey = 100",
             manual="UPDATE e09_customer SET c_acctbal = 9789.89 - 100 WHERE c_custkey = 100  -- 9789.89 为上一步读到的值",
             exp=("rc", 1), note="T2 用自己读到的值（应为 9789.89）写回"),
           S("s2", "COMMIT"),
           S("s1", CUST100, exp=("val", "9689.89"), note="两次扣款都生效"),
           ],
))

for _tag in ("rc", "rr"):
    lv, var = LEVELS[_tag]
    add(Scenario(
        f"t8_fix_atomic_{_tag}", f"T8 修复二：原子 UPDATE … SET c_acctbal = c_acctbal - 100（{LEVEL_CN[_tag]} {lv}）",
        "不把余额读到应用层，直接在 UPDATE 里基于当前值计算。T2 的 UPDATE 等 T1 提交后执行。",
        {"s1": "事务 T1", "s2": "事务 T2"},
        setup=_C100_RESET, teardown=_C100_RESET,
        steps=[HDR1, HDR2] + set_level(_tag) + [
            S("s1", "SET ob_query_timeout = 120000000"), S("s2", "SET ob_query_timeout = 120000000"),
            S("s1", "START TRANSACTION"), S("s2", "START TRANSACTION"),
            S("s2", CUST100, exp=("val", "9889.89"), note="T2 先读一次（RR 下由此建立快照）"),
            S("s1", "UPDATE e09_customer SET c_acctbal = c_acctbal - 100 WHERE c_custkey = 100", exp=("rc", 1)),
            S("s2", "UPDATE e09_customer SET c_acctbal = c_acctbal - 100 WHERE c_custkey = 100",
              block=True, wait=3, note="等 T1 的行锁"),
            S("s1", "COMMIT"),
            JOIN("s2"),
            S("s2", CUST100, note="T2 更新后自己读"),
            S("s2", "COMMIT"),
            S("s1", CUST100, note="最终值：9689.89 = 两次扣款都生效；9789.89 = 只有 T1 的扣款生效"),
        ],
    ))

# ============================================================================ T6 语句超时 / 事务超时
add(Scenario(
    "t6_stmt_timeout", "T6 失败类型：语句超时（ob_query_timeout）发生在显式事务中",
    "T1 修改供应商 4（+1）后，把本会话语句超时设为 2 s，执行 SELECT SLEEP(5) 触发超时；随后检查：之前的修改还在吗、事务还在吗、"
    "行锁还被持有吗（T2 以 1 s 锁超时去抢），COMMIT 的结果。",
    {"s1": "事务 T1", "s2": "探测者：能否拿到供应商 4 的行锁", "mon": "监控"},
    setup=RESET_SUPP, teardown=RESET_SUPP,
    steps=[HDR1, HDR2, HDRM,
           S("s1", "START TRANSACTION"),
           S("s1", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 4", exp=("rc", 1)),
           S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>")),
           S("s1", "SET ob_query_timeout = 2000000", note="语句超时 2 s"),
           S("s1", "SELECT SLEEP(5)", block=True, wait=4, exp=("err", 4012), note="2 s 后被中断"),
           S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>"), note="T1 的事务还在吗"),
           S("s1", "SET ob_query_timeout = 10000000"),
           S("s1", "SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 4", note="T1 自己读：4642.08 → +1 还在"),
           S("s2", "SET ob_trx_lock_timeout = 1000000", note="锁等待 1 s（只对显式事务生效，见 t11_lockwait_autocommit）"),
           S("s2", "START TRANSACTION"),
           S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 100 WHERE s_suppkey = 4", block=True, wait=3,
             note="1 s 后 1205 → 行锁仍被 T1 持有；立即成功 → 已释放"),
           S("s2", "ROLLBACK"),
           S("s1", "COMMIT", note="COMMIT 成功/6002"),
           S("mon", "SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 4", note="最终值"),
           ],
))

add(Scenario(
    "t6_trx_timeout", "T6 失败类型：事务超时（ob_trx_timeout = 5 s）",
    "T1 设事务超时 5 s，开始事务修改供应商 4 后空闲 7 s，再执行语句与 COMMIT；T2 检查行锁是否已释放。",
    {"s1": "事务 T1", "s2": "探测者", "mon": "监控"},
    setup=RESET_SUPP, teardown=RESET_SUPP,
    steps=[HDR1, HDR2, HDRM,
           S("s1", "SET ob_trx_timeout = 5000000", note="事务超时 5 s（会话级）"),
           S("s1", "START TRANSACTION"),
           S("s1", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 4", exp=("rc", 1)),
           S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>")),
           SLEEP(7, "（T1 空闲，超过 5 s 事务超时）"),
           S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>"), note="超时后"),
           S("s2", "SET ob_trx_lock_timeout = 1000000", note="锁等待 1 s（只对显式事务生效）"),
           S("s2", "START TRANSACTION"),
           S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 100 WHERE s_suppkey = 4", block=True, wait=3,
             note="立即成功 → 行锁已随超时释放；1 s 后 1205 → 仍被持有"),
           S("s2", "COMMIT"),
           S("s1", "SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 4", note="超时后 T1 的下一条语句"),
           S("s1", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 3", note="再写"),
           S("s1", "COMMIT"),
           S("s1", "SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 4", note="之后的新语句"),
           S("mon", "SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (3, 4) ORDER BY s_suppkey"),
           ],
))

add(Scenario(
    "t6_idle_timeout", "T6 失败类型：事务空闲超时（ob_trx_idle_timeout = 5 s）",
    "T1 设事务空闲超时 5 s（事务超时保持默认 86400 s），修改供应商 4 后空闲 7 s，再执行语句与 COMMIT。",
    {"s1": "事务 T1", "s2": "探测者", "mon": "监控"},
    setup=RESET_SUPP, teardown=RESET_SUPP,
    steps=[HDR1, HDR2, HDRM,
           S("s1", "SET ob_trx_idle_timeout = 5000000", note="空闲超时 5 s"),
           S("s1", "START TRANSACTION"),
           S("s1", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 4", exp=("rc", 1)),
           SLEEP(7, "（T1 空闲 7 s）"),
           S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>"), note="空闲超时后"),
           S("s2", "SET ob_trx_lock_timeout = 1000000", note="锁等待 1 s（只对显式事务生效）"),
           S("s2", "START TRANSACTION"),
           S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 100 WHERE s_suppkey = 4", block=True, wait=3,
             note="立即成功 → 行锁已随空闲超时释放；1 s 后 1205 → 仍被持有"),
           S("s2", "COMMIT"),
           S("s1", "SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 4"),
           S("s1", "COMMIT"),
           S("mon", "SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 4"),
           ],
))

# ============================================================================ T9 锁视图
add(Scenario(
    "t9_lock_view", "T9 观察加锁信息：GV$OB_LOCKS 在持锁、等待、提交三个时刻",
    "T1 更新供应商 3 并持有；T2 更新同一行被阻塞；T1 提交后 T2 获得锁；T2 提交。mon（test 租户）在每个时刻查 GV$OB_LOCKS，"
    "并用 GV$OB_TRANSACTION_SCHEDULERS 把 trans_id 对应到会话、用 DBA_OB_TABLE_LOCATIONS 把 ID1 对应到表。",
    {"s1": "事务 T1（持锁）", "s2": "事务 T2（等待）", "mon": "监控（test 租户，自动提交）"},
    setup=RESET_SUPP, teardown=RESET_SUPP,
    steps=[HDR1, HDR2, HDRM,
           S("s1", "SET ob_query_timeout = 120000000", note="持锁方调大语句超时"),
           S("s2", "SET ob_query_timeout = 60000000", note="等待方：60 s 内不会超时"),
           S("mon", LOCKS_Q, note="① 实验前：无锁"),
           S("mon", "SELECT table_name, table_id, tablet_id FROM oceanbase.DBA_OB_TABLE_LOCATIONS "
                    "WHERE database_name = DATABASE() AND table_name = 'e09_supplier'", note="e09_supplier 的 tablet_id"),
           S("s1", "START TRANSACTION"),
           S("s1", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 3", exp=("rc", 1)),
           S("mon", LOCKS_Q, note="② T1 持锁"),
           S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>"), note="trans_id ↔ 会话"),
           S("s2", "START TRANSACTION"),
           S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 3", block=True, wait=3,
             note="T2 请求同一行：阻塞"),
           S("mon", LOCKS_Q, note="③ T2 等待中（全部）"),
           S("mon", "SELECT tenant_id, trans_id, type, id1, id2, lmode, request, ROUND(ctime/1000000) AS ctime_s, block "
                    "FROM oceanbase.GV$OB_LOCKS WHERE block = 1 ORDER BY trans_id", note="③ 任务卡给出的阻塞现场查询"),
           S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>")),
           S("s1", "COMMIT", note="T1 提交，释放锁"),
           JOIN("s2"),
           S("mon", LOCKS_Q, note="④ T1 提交后：T2 持锁"),
           S("s2", "COMMIT"),
           S("mon", LOCKS_Q, note="⑤ 全部提交：锁消失"),
           S("mon", "SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 3", exp=("val", "4195.40")),
           ],
))

# ============================================================================ T10 锁粒度
add(Scenario(
    "t10_row_lock", "T10 锁粒度：FOR UPDATE 只锁满足条件的行；同行不同列也互斥",
    "T1 `SELECT … WHERE s_nationkey = 5 FOR UPDATE`（非主键条件，全表扫描）；T2 依次：锁 nationkey=6 的行、"
    "更新 nationkey 不为 5 的某行、更新 nationkey=5 的某行（同一行）、更新该行的另一列。mon 统计 T1 持有的行锁数。",
    {"s1": "事务 T1", "s2": "事务 T2（自动提交的单条语句）", "mon": "监控"},
    setup=RESET_SUPP, teardown=RESET_SUPP,
    steps=[HDR1, HDR2, HDRM,
           S("s1", "SET ob_query_timeout = 120000000"),
           S("s2", "SET ob_query_timeout = 3000000",
             note="T2 用自动提交单条语句：其锁等待只受语句超时约束（见 t11_lockwait_autocommit），设 3 s 便于逐条观察"),
           S("mon", "SELECT s_nationkey, COUNT(*) AS n, MIN(s_suppkey) AS min_key, MAX(s_suppkey) AS max_key FROM e09_supplier "
                    "WHERE s_nationkey IN (5, 6) GROUP BY s_nationkey ORDER BY s_nationkey", note="两组行的规模"),
           S("s1", "START TRANSACTION"),
           S("s1", "SELECT s_suppkey FROM e09_supplier WHERE s_nationkey = 5 FOR UPDATE", note="T1 锁 nationkey=5 的行"),
           S("mon", "SELECT trans_id, type, lmode, COUNT(*) AS n, MIN(id2) AS sample_rowkey FROM oceanbase.GV$OB_LOCKS "
                    "GROUP BY trans_id, type, lmode", note="T1 持有的锁：TR 行锁的个数"),
           S("s2", "SELECT s_suppkey FROM e09_supplier WHERE s_nationkey = 6 FOR UPDATE",
             note="① 锁另一组行（自动提交，语句结束即释放）：不阻塞"),
           S("s2", "SELECT s_suppkey FROM e09_supplier WHERE s_nationkey <> 5 ORDER BY s_suppkey LIMIT 1",
             save="other", note="取一个不在 nationkey=5 的行"),
           S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 0.01 WHERE s_suppkey = {other}",
             manual="UPDATE e09_supplier SET s_acctbal = s_acctbal + 0.01 WHERE s_suppkey = 1", exp=("rc", 1),
             note="② 更新未被锁的行：不阻塞"),
           S("s2", "SELECT MIN(s_suppkey) FROM e09_supplier WHERE s_nationkey = 5", save="locked_key"),
           S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 0.01 WHERE s_suppkey = {locked_key}",
             manual="UPDATE e09_supplier SET s_acctbal = s_acctbal + 0.01 WHERE s_suppkey = <上一步的 MIN>",
             block=True, wait=5, exp=("err", 1205), note="③ 更新被锁的行：阻塞约 3 s 后 1205"),
           S("s2", "UPDATE e09_supplier SET s_comment = 'other column' WHERE s_suppkey = {locked_key}",
             manual="UPDATE e09_supplier SET s_comment = 'other column' WHERE s_suppkey = <同上>",
             block=True, wait=5, exp=("err", 1205), note="④ 同一行的另一列：同样互斥"),
           S("s2", "SELECT s_acctbal, s_comment FROM e09_supplier WHERE s_suppkey = {locked_key}",
             manual="SELECT s_acctbal, s_comment FROM e09_supplier WHERE s_suppkey = <同上>",
             note="⑤ 普通读不加锁：不阻塞（MVCC）"),
           S("s1", "COMMIT"),
           ],
))

add(Scenario(
    "t10_ddl_vs_dml", "T10 加做：DDL 与 DML 并发——T1 持有行锁时另一会话 ALTER TABLE ADD COLUMN",
    "e09_nation：T1 更新一行未提交；T2（语句超时 30 s）执行 ALTER TABLE ADD COLUMN；mon 查 GV$OB_LOCKS 看是否出现 TM 类锁；"
    "随后 T1 继续操作并提交。",
    {"s1": "事务 T1（DML）", "s2": "DDL 会话", "mon": "监控"},
    setup=REBUILD_NATION, teardown=REBUILD_NATION,
    steps=[HDR1, HDR2, HDRM,
           S("s1", "SET ob_query_timeout = 120000000"),
           S("s2", "SET ob_query_timeout = 30000000", note="DDL 最多等 30 s"),
           S("s1", "START TRANSACTION"),
           S("s1", "UPDATE e09_nation SET n_comment = 'T10 dml' WHERE n_nationkey = 1", exp=("rc", 1)),
           S("mon", LOCKS_Q, note="DDL 之前"),
           S("s2", "ALTER TABLE e09_nation ADD COLUMN n_t10 INT", block=True, wait=5, note="DDL：等待还是直接执行？"),
           S("mon", LOCKS_Q, note="DDL 进行中 / 之后"),
           S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>")),
           S("s1", "UPDATE e09_nation SET n_comment = 'T10 dml 2' WHERE n_nationkey = 2", note="T1 继续写"),
           S("s1", "COMMIT"),
           JOIN("s2", secs=40),
           S("mon", "SELECT n_nationkey, n_comment FROM e09_nation WHERE n_nationkey IN (1, 2) ORDER BY n_nationkey"),
           S("mon", "SELECT COUNT(*) AS has_n_t10 FROM information_schema.COLUMNS WHERE table_schema = DATABASE() "
                    "AND table_name = 'e09_nation' AND column_name = 'n_t10'"),
           ],
))

# ============================================================================ T11 锁等待超时 vs 死锁
def lockwait(name, title, waiter_sets, wait, note):
    return add(Scenario(
        name, title,
        "T1 更新供应商 1 并持有；T2 先改供应商 2（自己的修改），再请求供应商 1。等待前后各取 NOW(6)；超时后检查 T2 自己的修改是否还在、"
        "事务是否存活、能否提交。" + note,
        {"s1": "事务 T1（持锁）", "s2": "事务 T2（等锁）", "mon": "监控：SQL 审计与事务表"},
        setup=RESET_SUPP, teardown=RESET_SUPP,
        steps=[HDR1, HDR2, HDRM,
               S("s1", "SET ob_query_timeout = 120000000", note="持锁方调大语句超时（预探结论 5）")]
              + [S("s2", x) for x in waiter_sets] + [
               S("s2", "SELECT @@ob_query_timeout AS qt, @@ob_trx_lock_timeout AS lock_t, @@ob_trx_timeout AS trx_t",
                 note="等待方的三个超时参数"),
               S("s1", "START TRANSACTION"),
               S("s1", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1", exp=("rc", 1)),
               S("s2", "START TRANSACTION"),
               S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 2", exp=("rc", 1),
                 note="T2 自己的修改"),
               S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>"), note="等待前"),
               S("s2", "SELECT NOW(6) AS before_wait", note="等待前 NOW(6)"),
               S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1",
                 block=True, wait=wait, exp=("err", 1205), note="请求 T1 持有的行"),
               S("s2", "SELECT NOW(6) AS after_wait", note="等待后 NOW(6)"),
               S("s2", SUPP12, note="T2 的修改（2 号 4034.68）还在；1 号仍是已提交原值"),
               S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>"),
                 note="T2 的 tx_id 不变 → 事务存活"),
               S("mon", "SELECT sid, ret_code, ROUND(elapsed_time/1000000, 6) AS elapsed_s, ROUND(execute_time/1000000, 6) AS exec_s, "
                        "retry_cnt, SUBSTR(query_sql, 1, 70) AS q FROM oceanbase.GV$OB_SQL_AUDIT "
                        "WHERE sid = {s2id} AND query_sql LIKE 'UPDATE%' ORDER BY request_time DESC LIMIT 2",
                 manual="SELECT sid, ret_code, ROUND(elapsed_time/1000000, 6) AS elapsed_s, retry_cnt, SUBSTR(query_sql,1,70) q "
                        "FROM oceanbase.GV$OB_SQL_AUDIT WHERE sid = <窗口2 ID> AND query_sql LIKE 'UPDATE%' ORDER BY request_time DESC LIMIT 2",
                 note="服务端 SQL 审计：被拒语句的耗时与内部错误码"),
               S("s2", "COMMIT", exp=("ok",), note="T2 正常提交"),
               S("s1", "COMMIT", exp=("ok",)),
               S("mon", SUPP12, note="最终：1 号 5756.94（T1 +1）、2 号 4034.68（T2 +2）"),
               ],
    ))


lockwait("t11_lockwait_default", "T11 锁等待超时：默认参数（ob_trx_lock_timeout = -1，语句超时 10 s）", [], 13,
         "等待方保持默认参数。")
lockwait("t11_lockwait_3s", "T11 锁等待超时：ob_trx_lock_timeout = 3 s", ["SET ob_trx_lock_timeout = 3000000"], 6,
         "等待方设 ob_trx_lock_timeout = 3 s（语句超时仍 10 s）。")
lockwait("t11_lockwait_qt5", "T11 锁等待超时：ob_trx_lock_timeout = -1、语句超时改为 5 s", ["SET ob_query_timeout = 5000000"], 8,
         "等待方只把语句超时改为 5 s：看锁等待被语句超时截断时报 1205 还是 4012。")


def deadlock(name, title, first, note, select_before_commit=False):
    """first: 'A' = A(s1) 先开始；'B' = B(s2) 先开始；'mixed' = A 先 START，B 先执行第一条 DML"""
    A, B = "s1", "s2"
    lockA = S(A, "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1", exp=("rc", 1), note="A 锁 1 号")
    lockB = S(B, "UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 2", exp=("rc", 1), note="B 锁 2 号")
    if first == "A":
        order = [S(A, "START TRANSACTION", note="A 先开始"), lockA, SLEEP(0.5, "（间隔 0.5 s）"),
                 S(B, "START TRANSACTION", note="B 后开始"), lockB]
    elif first == "B":
        order = [S(B, "START TRANSACTION", note="B 先开始"), lockB, SLEEP(0.5, "（间隔 0.5 s）"),
                 S(A, "START TRANSACTION", note="A 后开始"), lockA]
    else:
        order = [S(A, "START TRANSACTION", note="A 先 START"), SLEEP(0.5, ""),
                 S(B, "START TRANSACTION", note="B 后 START"), SLEEP(0.5, ""),
                 lockB, SLEEP(0.5, "（B 先执行第一条 DML）"), lockA]
    post = []
    for who in (A, B):
        if select_before_commit:
            post.append(S(who, SUPP12, note="死锁之后、COMMIT 之前先执行一条普通查询"))
        post.append(S(who, "COMMIT", note="牺牲者的 COMMIT 预期 6002"))
    return add(Scenario(
        name, title,
        "真死锁：A 锁 1 号 → B 锁 2 号 → A 请求 2 号（阻塞）→ B 请求 1 号，形成环。" + note,
        {"s1": "事务 A", "s2": "事务 B", "mon": "监控：事务表与死锁历史"},
        setup=RESET_SUPP, teardown=RESET_SUPP,
        steps=[HDR1, HDR2, HDRM,
               S(A, "SET ob_query_timeout = 120000000", note="双方都调大语句超时，排除超时干扰"),
               S(B, "SET ob_query_timeout = 120000000")] + order + [
               S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>"),
                 note="两事务的 tx_id 与开始时间（active_time）"),
               S(A, "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 2", block=True, wait=2,
                 note="A 请求 2 号：阻塞"),
               S(B, "UPDATE e09_supplier SET s_acctbal = s_acctbal + 10 WHERE s_suppkey = 1", block=True, wait=6,
                 note="B 请求 1 号：成环"),
               JOIN(A, secs=20), JOIN(B, secs=20)] + post + [
               S("mon", SUPP12, note="最终值：谁的修改留下了"),
               S("mon", "SELECT event_id, detector_id, report_time, cycle_idx, cycle_size, role, priority_level, priority, "
                        "create_time, start_delay_us, module, visitor, object, extra_name1, extra_value1, extra_name2, extra_value2 "
                        "FROM oceanbase.DBA_OB_DEADLOCK_EVENT_HISTORY ORDER BY report_time DESC, cycle_idx LIMIT 2",
                 note="test 租户的死锁历史（最近一次事件）"),
               ],
    ))


deadlock("t11_deadlock_ab", "T11 真死锁①：A 先开始（复现 E18）", "A",
         "A 先开始事务并先加锁；预期后开始的 B 被选为牺牲者（1213），B 的 COMMIT 报 6002。")
deadlock("t11_deadlock_ba", "T11 真死锁②：交换开始顺序，B 先开始", "B",
         "B 先开始事务并先加锁，其余步骤不变（仍由 B 的请求闭合环）。若牺牲者变为 A，则规则是'牺牲开始最晚者'而非'牺牲闭环者'。")
deadlock("t11_deadlock_mixed", "T11 真死锁③：A 先 START TRANSACTION、B 先执行第一条 DML", "mixed",
         "区分'开始时间'指 START TRANSACTION 还是第一条语句；死锁后牺牲者先执行一条普通查询再 COMMIT。",
         select_before_commit=True)

add(Scenario(
    "t11_case1_rr_forupdate_insert", "T11 选做：指导书 §2.3.1 情况(1)——RR 下 FOR UPDATE 不存在的行后双方插入",
    "两个 RR 事务都 `SELECT … WHERE s_suppkey = 2100 FOR UPDATE`（行不存在），再各自插入 2100。InnoDB 在 RR 下会因间隙锁死锁；"
    "观察 OB 的表现与锁视图。",
    {"s1": "RR 事务 T1", "s2": "RR 事务 T2", "mon": "监控"},
    setup=RESET_SUPP, teardown=RESET_SUPP,
    steps=[HDR1, HDR2, HDRM] + set_level("rr") + [
        S("s1", "SET ob_query_timeout = 120000000"), S("s2", "SET ob_query_timeout = 120000000"),
        S("s1", "START TRANSACTION"), S("s2", "START TRANSACTION"),
        S("s1", "SELECT * FROM e09_supplier WHERE s_suppkey = 2100 FOR UPDATE", exp=("rows", 0)),
        S("s2", "SELECT * FROM e09_supplier WHERE s_suppkey = 2100 FOR UPDATE", exp=("rows", 0), note="不阻塞"),
        S("mon", LOCKS_Q, note="两次 FOR UPDATE 后锁视图：不存在的行没有锁（无间隙锁）"),
        S("s1", "INSERT INTO e09_supplier VALUES (2100, 'Supplier#000002100', 'p4 case1', 3, '13-000-000-2100', 0.00, 'T1')",
          exp=("rc", 1)),
        S("s2", "INSERT INTO e09_supplier VALUES (2100, 'Supplier#000002100', 'p4 case1', 3, '13-000-000-2100', 0.00, 'T2')",
          block=True, wait=3, note="同主键：等 T1"),
        S("mon", LOCKS_Q, note="T2 等待 T1 新插入的行"),
        S("s1", "COMMIT"),
        JOIN("s2"),
        S("s2", "SELECT COUNT(*) FROM e09_supplier WHERE s_suppkey = 2100"),
        S("s2", "ROLLBACK"),
        S("mon", "SELECT s_suppkey, s_comment FROM e09_supplier WHERE s_suppkey = 2100"),
    ],
))

# ---------------------------------------------------------------------------- 追加：autocommit 语句与 ob_trx_lock_timeout
add(Scenario(
    "t11_lockwait_autocommit", "T11 追加探针：ob_trx_lock_timeout 对自动提交语句与显式事务中的语句是否都生效",
    "t6_stmt_timeout 中发现：设了 ob_trx_lock_timeout = 1 s 的自动提交 UPDATE 等了 3 s 直到持锁方提交才返回。"
    "本探针固定持锁方，等待方先后用 ①自动提交单条 UPDATE、②显式事务中的 UPDATE，两次都设 ob_trx_lock_timeout = 2 s，"
    "语句超时 8 s；比较返回时刻与错误码。",
    {"s1": "事务 T1（持锁，全程不提交）", "s2": "等待方", "mon": "监控：SQL 审计"},
    setup=RESET_SUPP, teardown=RESET_SUPP,
    steps=[HDR1, HDR2, HDRM,
           S("s1", "SET ob_query_timeout = 120000000"),
           S("s2", "SET ob_query_timeout = 8000000"),
           S("s2", "SET ob_trx_lock_timeout = 2000000"),
           S("s2", "SELECT @@autocommit AS ac, @@ob_query_timeout AS qt, @@ob_trx_lock_timeout AS lock_t"),
           S("s1", "START TRANSACTION"),
           S("s1", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 1 WHERE s_suppkey = 1", exp=("rc", 1)),
           S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1", block=True, wait=10,
             note="① 自动提交单条语句：2 s 后 1205？还是等到 8 s 语句超时？"),
           S("s2", "START TRANSACTION", note="② 显式事务"),
           S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 2 WHERE s_suppkey = 1", block=True, wait=10,
             note="② 显式事务中的同一语句"),
           S("s2", "ROLLBACK"),
           S("mon", "SELECT sid, ret_code, ROUND(elapsed_time/1000000, 6) AS elapsed_s, retry_cnt, "
                    "SUBSTR(query_sql, 1, 70) AS q FROM oceanbase.GV$OB_SQL_AUDIT "
                    "WHERE sid = {s2id} AND query_sql LIKE 'UPDATE%' ORDER BY request_time",
             manual="SELECT sid, ret_code, ROUND(elapsed_time/1000000, 6) AS elapsed_s, retry_cnt, SUBSTR(query_sql,1,70) q "
                    "FROM oceanbase.GV$OB_SQL_AUDIT WHERE sid = <窗口2 ID> AND query_sql LIKE 'UPDATE%' ORDER BY request_time"),
           S("s1", "ROLLBACK"),
           ],
))

add(Scenario(
    "t10_offline_ddl_vs_dml", "T10 加做（对照）：T1 持有行锁时另一会话执行离线 DDL（DROP COLUMN）",
    "与 t10_ddl_vs_dml 相同，只把 DDL 换成需要重组数据的 DROP COLUMN（t3 中耗时约 1 s，属离线 DDL）："
    "观察 DDL 是否要等 T1 的事务、锁视图中是否出现 DDL 对 TM 锁的请求，以及 T1 之后能否继续写和提交。",
    {"s1": "事务 T1（DML）", "s2": "DDL 会话", "mon": "监控"},
    setup=REBUILD_NATION, teardown=REBUILD_NATION,
    steps=[HDR1, HDR2, HDRM,
           S("s1", "SET ob_query_timeout = 120000000"),
           S("s2", "SET ob_query_timeout = 30000000", note="DDL 最多等 30 s"),
           S("s1", "START TRANSACTION"),
           S("s1", "UPDATE e09_nation SET n_name = 'ARGENTINA-T10' WHERE n_nationkey = 1", exp=("rc", 1)),
           S("mon", LOCKS_Q, note="DDL 之前"),
           S("s2", "ALTER TABLE e09_nation DROP COLUMN n_comment", block=True, wait=6, note="离线 DDL：等待还是直接执行？"),
           S("mon", LOCKS_Q, note="DDL 发出后"),
           S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>")),
           S("s1", "UPDATE e09_nation SET n_name = 'BRAZIL-T10' WHERE n_nationkey = 2", note="T1 继续写"),
           S("s1", "COMMIT", note="T1 提交"),
           JOIN("s2", secs=40),
           S("mon", "SELECT n_nationkey, n_name FROM e09_nation WHERE n_nationkey IN (1, 2) ORDER BY n_nationkey",
             note="T1 的两次修改是否都在"),
           S("mon", "SELECT COUNT(*) AS has_n_comment FROM information_schema.COLUMNS WHERE table_schema = DATABASE() "
                    "AND table_name = 'e09_nation' AND column_name = 'n_comment'", note="DDL 是否完成"),
           ],
))

add(Scenario(
    "t11_case2_rc_insert_dup", "T11 选做：指导书 §2.3.1 情况(2)——RC 下 FOR UPDATE 判空后双方插入同一主键",
    "两个 RC 事务都 FOR UPDATE 判断 2100 不存在后插入；T2 等 T1 提交后报主键冲突。指导书称'这个事务虽然出错，却会获得一个互斥锁'"
    "（InnoDB 对重复键加共享锁的行为），用锁视图检查 T2 在报错后是否还持有 2100 的锁。",
    {"s1": "RC 事务 T1", "s2": "RC 事务 T2", "mon": "监控"},
    setup=RESET_SUPP, teardown=RESET_SUPP,
    steps=[HDR1, HDR2, HDRM] + set_level("rc") + [
        S("s1", "SET ob_query_timeout = 120000000"), S("s2", "SET ob_query_timeout = 120000000"),
        S("s1", "START TRANSACTION"), S("s2", "START TRANSACTION"),
        S("s1", "SELECT * FROM e09_supplier WHERE s_suppkey = 2100 FOR UPDATE", exp=("rows", 0)),
        S("s2", "SELECT * FROM e09_supplier WHERE s_suppkey = 2100 FOR UPDATE", exp=("rows", 0), note="不阻塞"),
        S("s1", "INSERT INTO e09_supplier VALUES (2100, 'Supplier#000002100', 'p4 case2', 3, '13-000-000-2100', 0.00, 'T1')",
          exp=("rc", 1)),
        S("s2", "INSERT INTO e09_supplier VALUES (2100, 'Supplier#000002100', 'p4 case2', 3, '13-000-000-2100', 0.00, 'T2')",
          block=True, wait=3, note="同主键：等 T1"),
        S("s1", "COMMIT"),
        JOIN("s2"),
        S("mon", LOCKS_Q, note="T2 报错后：是否还持有 2100 的锁"),
        S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>"), note="T2 事务仍在"),
        S("s1", "START TRANSACTION", note="第三个请求者（复用窗口1）"),
        S("s1", "SET ob_trx_lock_timeout = 2000000"),
        S("s1", "SELECT s_suppkey FROM e09_supplier WHERE s_suppkey = 2100 FOR UPDATE", block=True, wait=4,
          note="若 T2 持有锁则 2 s 后 1205"),
        S("s1", "ROLLBACK"),
        S("s2", "ROLLBACK"),
        S("mon", "SELECT s_suppkey, s_comment FROM e09_supplier WHERE s_suppkey = 2100"),
    ],
))

add(Scenario(
    "t10_lock_tables", "T10 加做：LOCK TABLES 是否真的锁表；LOCK IN SHARE MODE 是共享锁还是互斥锁；NOWAIT / WAIT n",
    "t10_lock_syntax_err.log 显示 LOCK TABLES 与 LOCK IN SHARE MODE 都能执行，前者在锁视图中没有任何锁、后者持有 X 行锁。"
    "这里用第二个会话从行为上验证：①T1 LOCK TABLES … WRITE 期间 T2 能否更新该表；②两个事务对同一行都 LOCK IN SHARE MODE 是否互斥；"
    "③T2 对被锁行 FOR UPDATE NOWAIT / WAIT 1 的返回。",
    {"s1": "T1", "s2": "T2", "mon": "监控"},
    setup=RESET_SUPP, teardown=RESET_SUPP,
    steps=[HDR1, HDR2, HDRM,
           S("s1", "SET ob_query_timeout = 120000000"),
           S("s2", "SET ob_query_timeout = 5000000", note="T2 的语句最多等 5 s"),
           # ① LOCK TABLES
           S("s1", "LOCK TABLES e09_supplier WRITE", note="① MySQL 表写锁"),
           S("mon", LOCKS_Q, note="锁视图"),
           S("s2", "UPDATE e09_supplier SET s_acctbal = s_acctbal + 0.01 WHERE s_suppkey = 5", block=True, wait=7,
             note="若 LOCK TABLES 生效应阻塞"),
           S("s1", "UNLOCK TABLES"),
           # ② LOCK IN SHARE MODE × 2
           S("s1", "START TRANSACTION", note="② 共享锁读 × 2"),
           S("s1", "SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 6 LOCK IN SHARE MODE"),
           S("mon", LOCKS_Q, note="T1 持有的锁模式"),
           S("s2", "START TRANSACTION"),
           S("s2", "SET ob_trx_lock_timeout = 2000000"),
           S("s2", "SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 6 LOCK IN SHARE MODE", block=True, wait=4,
             note="若真是共享锁应立即返回；若是互斥锁 2 s 后 1205"),
           # ③ NOWAIT / WAIT n
           S("s2", "SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 6 FOR UPDATE NOWAIT", block=True, wait=4,
             note="③ NOWAIT：立即报错？"),
           S("s2", "SELECT s_acctbal FROM e09_supplier WHERE s_suppkey = 6 FOR UPDATE WAIT 1", block=True, wait=4,
             note="WAIT 1：1 s 后报错？"),
           S("s2", "ROLLBACK"),
           S("s1", "ROLLBACK"),
           S("mon", "SELECT s_suppkey, s_acctbal FROM e09_supplier WHERE s_suppkey IN (5, 6) ORDER BY s_suppkey"),
           ],
))

add(Scenario(
    "t7_global_isolation", "T7 指导书称'数据库的默认隔离级别无法更改'：SET GLOBAL transaction_isolation 的实测（随即恢复）",
    "s1 把租户级 GLOBAL transaction_isolation 改为 REPEATABLE-READ；s2 断开重连，看新连接的默认级别；s1 立刻改回 READ-COMMITTED，"
    "s2 再重连核对。teardown 再执行一次恢复语句兜底。这是本阶段唯一的 GLOBAL 变量修改，场景内即恢复。",
    {"s1": "改 GLOBAL 的会话", "s2": "新连接：观察默认级别"},
    setup=[], teardown=["SET GLOBAL transaction_isolation = 'READ-COMMITTED'"],
    steps=[HDR1, HDR2,
           S("s1", "SELECT @@global.transaction_isolation AS glob, @@session.transaction_isolation AS sess", exp=("val", "READ-COMMITTED")),
           S("s1", "SET GLOBAL transaction_isolation = 'REPEATABLE-READ'", exp=("ok",), note="修改租户级默认值"),
           S("s1", "SELECT @@global.transaction_isolation AS glob, @@session.transaction_isolation AS sess",
             exp=("val", "REPEATABLE-READ"), note="GLOBAL 变了，当前会话不变"),
           DISCONNECT("s2", note="断开"),
           CONNECT("s2"),
           S("s2", HDR_SQL, note="新连接的默认级别"),
           S("s1", "SET GLOBAL transaction_isolation = 'READ-COMMITTED'", exp=("ok",), note="立即恢复"),
           S("s1", "SELECT @@global.transaction_isolation AS glob", exp=("val", "READ-COMMITTED")),
           DISCONNECT("s2"),
           CONNECT("s2"),
           S("s2", HDR_SQL, note="恢复后新连接"),
           ],
))
