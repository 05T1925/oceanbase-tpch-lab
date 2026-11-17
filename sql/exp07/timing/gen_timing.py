# -*- coding: utf-8 -*-
"""生成第 7 章计时组 SQL（sql/exp07/timing/t7xx_*.sql）。

口径（_通用约定 E 节；与第 3 章 sql/exp03/timing/ 相同）：
- 每组一个文件、同一 obclient 会话执行；各写法交替执行：r0 为预热，r1～r5 为正式 5 次。
- 每条被测语句带标记注释 /* Tnnn-X rK name */（obclient -c 保留注释；Hint 写在标记之前）。
- 被测语句都只返回 1 行或几十行（聚集），客户端口径基本不含结果传输；文件末尾在同一会话查
  GV$OB_SQL_AUDIT，取服务端 ELAPSED_TIME / EXECUTE_TIME（微秒）作为主口径（30 万行上的差异多为毫秒级，
  obclient 回显只有 1 ms 精度）。
- 每个文件开头 ALTER SYSTEM FLUSH PLAN CACHE（只清本租户）：同形语句只差常量时会共享缓存计划（见 t3g_plan_cache）。
- 运行：bash sql/exp07/timing/run_timing.sh sql/exp07/timing/<文件>.sql；汇总：python sql/exp07/timing/parse_timing.py
用法：python sql/exp07/timing/gen_timing.py   （在仓库根目录执行；输出 LF 换行）
"""
import os

HERE = os.path.dirname(os.path.abspath(__file__))
RUNS = 6  # r0 预热 + r1..r5 正式

Y19_BETWEEN = "o_orderdate BETWEEN '2019-01-01' AND '2019-12-31'"
Y19_HALFOPEN = "o_orderdate >= '2019-01-01' AND o_orderdate < '2020-01-01'"

GROUPS = {
    "t772_pruning": {
        "tag": "T772",
        "title": "T2.4 分区裁剪：2019 年订单总额（预期 6474394098.79）——按年分区表 vs 非分区副本",
        "note": "A/B/D 读 e07_orders_y（A 只读 p2019；B 的半开区间写法计划为 p2019+p2020；D 用 PARTITION 子句），C 读非分区 e07_orders（整表）",
        "variants": {
            "A": ("y_between", "SELECT {m} SUM(o_totalprice) FROM e07_orders_y WHERE " + Y19_BETWEEN),
            "B": ("y_halfopen", "SELECT {m} SUM(o_totalprice) FROM e07_orders_y WHERE " + Y19_HALFOPEN),
            "C": ("nopart_between", "SELECT {m} SUM(o_totalprice) FROM e07_orders WHERE " + Y19_BETWEEN),
            "D": ("y_partition_clause", "SELECT {m} SUM(o_totalprice) FROM e07_orders_y PARTITION (p2019)"),
        },
    },
    "t731_price_gt_10000": {
        "tag": "T731",
        "title": "T3 指导书索引示例 o_totalprice > 10000（293814 行，97.9%）：全表 vs 强制单列索引 vs 优化器自选",
        "note": "COUNT(o_comment) 需要读非索引列，走索引时与 SELECT * 一样要回表；结果只有 1 行，不含传输开销",
        "variants": {
            "A": ("full", "SELECT /*+ FULL(e07_orders) */ {m} COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 10000"),
            "B": ("index", "SELECT /*+ INDEX(e07_orders idx_e07_totalprice) */ {m} COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 10000"),
            "C": ("auto", "SELECT {m} COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 10000"),
        },
    },
    "t732_status_price": {
        "tag": "T732",
        "title": "T3 指导书多列索引示例 o_orderstatus='O' AND o_totalprice < 10000（3071 行，1.0%）",
        "note": "同上，COUNT(o_comment) 强制回表",
        "variants": {
            "A": ("full", "SELECT /*+ FULL(e07_orders) */ {m} COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000"),
            "B": ("index", "SELECT /*+ INDEX(e07_orders idx_e07_status_price) */ {m} COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000"),
            "C": ("auto", "SELECT {m} COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000"),
        },
    },
    "t733_price_gt_400000": {
        "tag": "T733",
        "title": "T3 高选择度单列条件 o_totalprice > 400000（308 行，0.10%）",
        "note": "同上，COUNT(o_comment) 强制回表",
        "variants": {
            "A": ("full", "SELECT /*+ FULL(e07_orders) */ {m} COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 400000"),
            "B": ("index", "SELECT /*+ INDEX(e07_orders idx_e07_totalprice) */ {m} COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 400000"),
            "C": ("auto", "SELECT {m} COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 400000"),
        },
    },
    "t734_year_func_index": {
        "tag": "T734",
        "title": "T3 表达式索引：YEAR(o_orderdate) = 2019（45373 行，15.1%）的 COUNT(*)——全表 vs 函数索引",
        "note": "COUNT(*) 只需索引本身（不回表）；A 强制全表，B 强制函数索引，C 优化器自选",
        "variants": {
            "A": ("full", "SELECT /*+ FULL(e07_orders) */ {m} COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019"),
            "B": ("fn_index", "SELECT /*+ INDEX(e07_orders idx_e07_year_fn) */ {m} COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019"),
            "C": ("auto", "SELECT {m} COUNT(*) FROM e07_orders WHERE YEAR(o_orderdate) = 2019"),
        },
    },
    "t741_custkey_local_global": {
        "tag": "T741",
        "title": "T4 不带分区键的查询 o_custkey = 10（22 行）：LOCAL 索引（7 个分区各探查一次）vs GLOBAL 索引（一次定位后回表）",
        "note": "SELECT * 的结果 22 行，直接返回（不外包 COUNT）；C 为全表扫描参照",
        "variants": {
            "A": ("local", "SELECT /*+ INDEX(e07_orders_y idx_y_custkey_local) */ {m} * FROM e07_orders_y WHERE o_custkey = 10"),
            "B": ("global", "SELECT /*+ INDEX(e07_orders_y idx_y_custkey_global) */ {m} * FROM e07_orders_y WHERE o_custkey = 10"),
            "C": ("full", "SELECT /*+ FULL(e07_orders_y) */ {m} * FROM e07_orders_y WHERE o_custkey = 10"),
        },
    },
    "t742_custkey_with_partkey": {
        "tag": "T742",
        "title": "T4 带分区键的查询 o_custkey = 10 AND 2020 年（4 行）：LOCAL 索引配合分区裁剪 vs GLOBAL 索引",
        "note": "日期写成闭区间（BETWEEN），按年分区表可裁剪到 p2020（见 t2h_pruning）",
        "variants": {
            "A": ("local", "SELECT /*+ INDEX(e07_orders_y idx_y_custkey_local) */ {m} * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31'"),
            "B": ("global", "SELECT /*+ INDEX(e07_orders_y idx_y_custkey_global) */ {m} * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31'"),
            "C": ("full", "SELECT /*+ FULL(e07_orders_y) */ {m} * FROM e07_orders_y WHERE o_custkey = 10 AND o_orderdate BETWEEN '2020-01-01' AND '2020-12-31'"),
        },
    },
}


def gen(name, g):
    tag = g["tag"]
    lines = [
        f"-- 第 7 章 · 计时组 {name}：{g['title']}",
        f"-- {g['note']}",
        "-- 由 sql/exp07/timing/gen_timing.py 生成；运行：bash sql/exp07/timing/run_timing.sh sql/exp07/timing/" + name + ".sql",
        "-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT",
        "SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();",
        "SET ob_query_timeout = 600000000;",
        "-- 先清空本租户计划缓存：计划缓存按参数化文本（常量换成 ?、注释去掉）共享计划，否则\"优化器自选\"的写法会沿用",
        "-- 别的组里同形语句按另一个常量生成的计划（t3g_plan_cache.log：t733 首轮因此沿用了 t731 的全表扫描计划）",
        "ALTER SYSTEM FLUSH PLAN CACHE;",
        "SELECT CONNECTION_ID() AS session_id;",
        "",
    ]
    for r in range(RUNS):
        for v, (vname, sql) in g["variants"].items():
            lines.append(sql.format(m=f"/* {tag}-{v} r{r} {vname} */") + ";")
    lines += [
        "",
        "-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒）",
        "SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,",
        "       elapsed_time, execute_time, return_rows, plan_type, is_hit_plan",
        "  FROM oceanbase.GV$OB_SQL_AUDIT",
        f"  WHERE sid = CONNECTION_ID() AND query_sql LIKE CONCAT('%/* {tag}', '-%')",
        "  ORDER BY request_time;",
        "",
    ]
    path = os.path.join(HERE, name + ".sql")
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        f.write("\n".join(lines))
    print("wrote", os.path.relpath(path, os.path.join(HERE, "..", "..", "..")).replace("\\", "/"))


if __name__ == "__main__":
    for n, g in GROUPS.items():
        gen(n, g)
