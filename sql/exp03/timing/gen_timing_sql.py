# -*- coding: utf-8 -*-
"""生成第 3 章计时组 SQL（t02/t05/t06/t14）。

口径（_通用约定 E 节 + P2 任务卡）：
- 每组一个文件、同一会话执行；各写法交替执行：r0 为预热，r1～r5 为正式 5 次。
- 每条被测语句带标记注释 /* Tnn-X rK */（obclient -c 保留注释，回显里可见；GV$OB_SQL_AUDIT 的 query_sql 也带着它）。
- 被测语句保持原查询（含 ORDER BY），不外包 COUNT；结果行由 run_timing.sh 过滤，不写进日志。
- 文件末尾在同一会话查 GV$OB_SQL_AUDIT，取服务端 ELAPSED_TIME / EXECUTE_TIME 作为第二口径。
用法：python sql/exp03/timing/gen_timing_sql.py   （在仓库根目录执行；输出 LF 换行）
"""
import os

HERE = os.path.dirname(os.path.abspath(__file__))
RUNS = 6  # r0 预热 + r1..r5 正式

GROUPS = {
    "t02_distinct": {
        "title": "查询 2：DISTINCT 去重 vs 不去重（数量 [10,50]、退货标志 N、价格 >= 10000，按价格降序）",
        "variants": {
            "A": ("distinct",
                  "SELECT {m} DISTINCT l_orderkey, l_suppkey, l_extendedprice FROM lineitem "
                  "WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000 "
                  "ORDER BY l_extendedprice DESC"),
            "B": ("no_distinct",
                  "SELECT {m} l_orderkey, l_suppkey, l_extendedprice FROM lineitem "
                  "WHERE l_quantity BETWEEN 10 AND 50 AND l_returnflag = 'N' AND l_extendedprice >= 10000 "
                  "ORDER BY l_extendedprice DESC"),
        },
    },
    "t05_union": {
        "title": "查询 5：UNION ALL vs UNION（发货日期 < 2016-01-01 或 数量 > 100）",
        "variants": {
            "A": ("union_all",
                  "SELECT {m} l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' "
                  "UNION ALL SELECT l_orderkey FROM lineitem WHERE l_quantity > 100"),
            "B": ("union",
                  "SELECT {m} l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' "
                  "UNION SELECT l_orderkey FROM lineitem WHERE l_quantity > 100"),
            # C/D：外包 COUNT，只回传 1 行——把"结果集传输量"从对比中拿掉，单看服务端去重的代价（计划见 q05 ⑦）
            "C": ("count_union_all",
                  "SELECT {m} COUNT(*) FROM (SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' "
                  "UNION ALL SELECT l_orderkey FROM lineitem WHERE l_quantity > 100) t"),
            "D": ("count_union",
                  "SELECT {m} COUNT(*) FROM (SELECT l_orderkey FROM lineitem WHERE l_shipdate < '2016-01-01' "
                  "UNION SELECT l_orderkey FROM lineitem WHERE l_quantity > 100) t"),
            # E/F：对照——输出无序列 l_suppkey，UNION 不能利用主键顺序做流式去重（计划见 q05 ⑧）
            "E": ("count_union_all_suppkey",
                  "SELECT {m} COUNT(*) FROM (SELECT l_suppkey FROM lineitem WHERE l_shipdate < '2016-01-01' "
                  "UNION ALL SELECT l_suppkey FROM lineitem WHERE l_quantity > 100) t"),
            "F": ("count_union_suppkey",
                  "SELECT {m} COUNT(*) FROM (SELECT l_suppkey FROM lineitem WHERE l_shipdate < '2016-01-01' "
                  "UNION SELECT l_suppkey FROM lineitem WHERE l_quantity > 100) t"),
        },
    },
    "t06_max": {
        "title": "查询 6：余额最大的供应商——EXCEPT vs NOT EXISTS vs MAX",
        "variants": {
            "A": ("except",
                  "SELECT {m} s_suppkey, s_name, s_acctbal FROM supplier EXCEPT "
                  "SELECT t1.s_suppkey, t1.s_name, t1.s_acctbal FROM supplier t1, supplier t2 WHERE t1.s_acctbal < t2.s_acctbal"),
            "B": ("not_exists",
                  "SELECT {m} s1.s_suppkey, s1.s_name, s1.s_acctbal FROM supplier s1 "
                  "WHERE NOT EXISTS (SELECT 1 FROM supplier s2 WHERE s1.s_acctbal < s2.s_acctbal)"),
            "C": ("max",
                  "SELECT {m} s_suppkey, s_name, s_acctbal FROM supplier "
                  "WHERE s_acctbal = (SELECT MAX(s_acctbal) FROM supplier)"),
        },
    },
    "t14_in_join": {
        "title": "查询 14：IN 子查询 vs 多表连接 + DISTINCT（明细折扣 < 0.01 的订单 key 与客户名）",
        "variants": {
            "A": ("in_subquery",
                  "SELECT {m} o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey "
                  "WHERE o.o_orderkey IN (SELECT l_orderkey FROM lineitem WHERE l_discount < 0.01)"),
            "B": ("join_distinct",
                  "SELECT {m} DISTINCT o.o_orderkey, c.c_name FROM orders o JOIN customer c ON o.o_custkey = c.c_custkey "
                  "JOIN lineitem l ON l.l_orderkey = o.o_orderkey WHERE l.l_discount < 0.01"),
        },
    },
}


def main():
    for name, g in GROUPS.items():
        tag = "T" + name[1:3]
        lines = [
            f"-- 第 3 章 · 计时组 {name}：{g['title']}",
            "-- 由 sql/exp03/timing/gen_timing_sql.py 生成；运行：bash sql/exp03/timing/run_timing.sh sql/exp03/timing/" + name + ".sql",
            "-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT",
            "SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();",
            "SET ob_query_timeout = 600000000;",
            "SELECT CONNECTION_ID() AS session_id;",
            "",
        ]
        for r in range(RUNS):
            for v, (vname, sql) in g["variants"].items():
                mark = f"/* {tag}-{v} r{r} {vname} */"
                lines.append(sql.format(m=mark) + ";")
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
        print("wrote", os.path.relpath(path))


if __name__ == "__main__":
    main()
