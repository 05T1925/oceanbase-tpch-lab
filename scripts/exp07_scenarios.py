# -*- coding: utf-8 -*-
"""
exp07_scenarios.py —— 第 7 章（指导书 06-2）多会话场景：分区维护 DDL 与持锁 DML 的并发（T2.3 可选项）

运行：./.venv/Scripts/python.exe scripts/txn_harness.py --scenarios exp07_scenarios --chapter exp07 --all
输出：logs/exp07/<场景>.md / .log、sql/exp07/<场景>_session1.sql …

问题（基线 D10 + P4 的结论）：文档称 DROP / TRUNCATE PARTITION "会加分区级表锁"、ADD PARTITION 是在线 DDL（只改元数据）；
P4 已证明离线 DDL（DROP COLUMN）要等已有事务结束、在线 ADD COLUMN 不等（ENV §12）。这里看分区维护：
  * T1 在 p2 中更新一行且不提交（持有该行的行锁与表的 TM 锁）；
  * 另一会话对 **同一分区 p2** / **另一分区 p1** 执行 TRUNCATE PARTITION、对 p3 执行 DROP PARTITION、追加 ADD PARTITION：
    是否等待 T1？等待期间锁视图里能否看到 DDL？第三个会话此时还能不能改别的分区？
小表 e07_plock：orders 中订单号 < 400 的行（p1 27 / p2 28 / p3 24 / p4 24 行），RANGE(o_orderkey)，**没有** MAXVALUE（便于 ADD PARTITION）。
"""
from txn_harness import Scenario, S, SLEEP, JOIN, HDR_SQL

SCENARIOS = {}


def add(sc):
    SCENARIOS[sc.name] = sc
    return sc


SETUP_PLOCK = [
    "DROP TABLE IF EXISTS e07_plock",
    "CREATE TABLE e07_plock (o_orderkey INT NOT NULL, o_custkey INT NOT NULL, o_totalprice DECIMAL(15,2) NOT NULL, "
    "o_comment VARCHAR(79) NOT NULL, PRIMARY KEY (o_orderkey)) PARTITION BY RANGE (o_orderkey) ("
    "PARTITION p1 VALUES LESS THAN (100), PARTITION p2 VALUES LESS THAN (200), "
    "PARTITION p3 VALUES LESS THAN (300), PARTITION p4 VALUES LESS THAN (400))",
    "INSERT INTO e07_plock SELECT o_orderkey, o_custkey, o_totalprice, o_comment FROM orders WHERE o_orderkey < 400",
]
TEARDOWN_PLOCK = ["DROP TABLE IF EXISTS e07_plock"]

# 按订单号区间计数（不用 PARTITION 子句：DROP PARTITION 之后 p3 不存在，引用它会报 1735）
COUNTS_Q = ("SELECT SUM(o_orderkey < 100) AS k_0_99, SUM(o_orderkey BETWEEN 100 AND 199) AS k_100_199, "
            "SUM(o_orderkey BETWEEN 200 AND 299) AS k_200_299, SUM(o_orderkey BETWEEN 300 AND 399) AS k_300_399, COUNT(*) AS total, "
            "MAX(CASE WHEN o_orderkey = 100 THEN o_comment END) AS k100_comment, "
            "MAX(CASE WHEN o_orderkey = 320 THEN o_comment END) AS k320_comment FROM e07_plock")
PARTS_Q = ("SELECT GROUP_CONCAT(partition_name ORDER BY partition_ordinal_position) AS parts FROM information_schema.PARTITIONS "
           "WHERE table_schema = DATABASE() AND table_name = 'e07_plock'")
LOCKS_Q = ("SELECT trans_id, type, id1, id2, lmode, request, ROUND(ctime/1000000, 1) AS ctime_s, block "
           "FROM oceanbase.GV$OB_LOCKS ORDER BY trans_id, type, id2")
TABLETS_Q = ("SELECT partition_name, tablet_id FROM oceanbase.DBA_OB_TABLE_LOCATIONS "
             "WHERE database_name = DATABASE() AND table_name = 'e07_plock' AND index_name IS NULL ORDER BY partition_name")
SCHED_Q = ("SELECT session_id, tx_id, state, active_time FROM oceanbase.GV$OB_TRANSACTION_SCHEDULERS "
           "WHERE session_id IN ({s1id}, {s2id}) ORDER BY session_id")

HDR1 = S("s1", HDR_SQL, save="s1id", note="窗口1 身份")
HDR2 = S("s2", HDR_SQL, save="s2id", note="窗口2 身份")
HDR3 = S("s3", HDR_SQL, note="窗口3 身份")
HDRM = S("mon", HDR_SQL, note="监控窗口身份")


def ddl_vs_dml(name, title, purpose, ddl, ddl_note, third=None):
    sessions = {"s1": "事务 T1：在 p2 中更新 100 号且不提交", "s2": "DDL 会话"}
    steps = [HDR1, HDR2]
    if third:
        sessions["s3"] = "第三个会话：DDL 等待期间改另一个分区"
        steps.append(HDR3)
    sessions["mon"] = "监控：锁视图 / tablet / 事务"
    steps += [HDRM,
              S("mon", TABLETS_Q, note="各分区的 tablet_id（锁视图 TM 行的 ID1 就是 tablet_id）"),
              S("s1", "SET ob_query_timeout = 120000000", note="持锁方先调大自己的语句超时"),
              S("s2", "SET ob_query_timeout = 30000000", note="DDL 最多等 30 s"),
              S("s1", "START TRANSACTION"),
              S("s1", "UPDATE e07_plock SET o_comment = 'T1 uncommitted' WHERE o_orderkey = 100", exp=("rc", 1),
                note="T1 持有 p2 中 100 号的行锁"),
              S("mon", LOCKS_Q, note="DDL 之前：T1 持有的锁"),
              S("s2", ddl, block=True, wait=5, note=ddl_note)]
    if third:
        steps.append(S("s3", third, block=True, wait=4, note="DDL 等待期间，第三个会话（自动提交）改 p4 中的一行"))
    steps += [S("mon", LOCKS_Q, note="DDL 发出后：锁视图里有没有 DDL 的请求"),
              S("mon", SCHED_Q, manual=SCHED_Q.replace("{s1id}, {s2id}", "<窗口1 ID>, <窗口2 ID>")),
              S("s1", "COMMIT", note="T1 提交")]
    steps.append(JOIN("s2", secs=40))
    if third:
        steps.append(JOIN("s3", secs=40))
    steps += [S("mon", PARTS_Q, note="DDL 之后的分区"),
              S("mon", COUNTS_Q, note="DDL 之后各分区行数、100 号的注释")]
    return add(Scenario(name, title, purpose, sessions, steps, setup=SETUP_PLOCK, teardown=TEARDOWN_PLOCK))


ddl_vs_dml(
    "t2_lock_truncate_same",
    "T2.3 可选：T1 在 p2 持有行锁时，另一会话 TRUNCATE PARTITION p2（同一分区）；DDL 等待期间第三个会话改 p4",
    "D10 称 TRUNCATE PARTITION 会加分区级表锁。观察：DDL 是否等 T1 提交；等待期间锁视图里能否看到；第三个会话改另一个分区是否被挡；"
    "T1 提交后 100 号的修改是否被 TRUNCATE 清掉。",
    "ALTER TABLE e07_plock TRUNCATE PARTITION p2", "TRUNCATE 同一分区 p2：等待还是直接执行？",
    third="UPDATE e07_plock SET o_comment = 'S3 update' WHERE o_orderkey = 320",
)
ddl_vs_dml(
    "t2_lock_truncate_other",
    "T2.3 可选：T1 在 p2 持有行锁时，另一会话 TRUNCATE PARTITION p1（另一个分区）",
    "若是\"分区级\"的锁，TRUNCATE 另一个分区不应等待 T1；若要等，说明等待粒度是整张表（或整个 DDL 要等已有事务）。",
    "ALTER TABLE e07_plock TRUNCATE PARTITION p1", "TRUNCATE 另一个分区 p1：等待还是直接执行？",
)
ddl_vs_dml(
    "t2_lock_drop_other",
    "T2.3 可选：T1 在 p2 持有行锁时，另一会话 DROP PARTITION p3（另一个分区）",
    "与 TRUNCATE 对照：DROP PARTITION 删除分区及其数据。",
    "ALTER TABLE e07_plock DROP PARTITION p3", "DROP 另一个分区 p3：等待还是直接执行？",
)
ddl_vs_dml(
    "t2_lock_add_partition",
    "T2.3 可选：T1 在 p2 持有行锁时，另一会话 ADD PARTITION p5（D10：在线、只改元数据）",
    "对照组：ADD PARTITION 预期不等待 T1（与 P4 中在线的 ADD COLUMN 相同）。",
    "ALTER TABLE e07_plock ADD PARTITION (PARTITION p5 VALUES LESS THAN (500))", "ADD PARTITION：等待还是直接执行？",
)
