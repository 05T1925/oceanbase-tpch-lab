# -*- coding: utf-8 -*-
"""生成第 8 章计时组 SQL（sql/exp08/timing/t8xx_*.sql）。复制自 sql/exp07/timing/gen_timing.py，只换了分组定义。

口径（_通用约定 E 节；P7 任务卡方法论 1、3、5）：
- 每组一个文件、同一 obclient 会话执行；各写法交替执行：r0 为预热，r1～r5 为正式 5 次。
- 每条被测语句带标记注释 /* Tnnn-X rK name */（obclient -c 保留注释；Hint 写在标记之前，标记必须是语句中最后一个 "/* " 注释）。
- 被测语句只返回 1 行或几行：大结果集一律包成"行数 + 校验和"（CRC32 覆盖原查询的输出列），口径与等价性一次得到；
  包装是否改变了计划，在各小节的 EXPLAIN 日志中核对。
- 文件末尾在同一会话查 GV$OB_SQL_AUDIT，取服务端 ELAPSED_TIME / EXECUTE_TIME（微秒）与 plan_id、is_hit_plan。
- 每个文件开头 ALTER SYSTEM FLUSH PLAN CACHE（只清本租户）：同形语句只差常量时会共享缓存计划（E23⑦）。
- 运行：bash sql/exp08/timing/run_timing.sh sql/exp08/timing/<文件>.sql；汇总：python sql/exp08/timing/parse_timing.py
用法：python sql/exp08/timing/gen_timing.py [组名 …]   （在仓库根目录执行；不给组名则生成全部；输出 LF 换行）
"""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
RUNS = 6  # r0 预热 + r1..r5 正式

# lineitem 整行校验和（与 sql/exp02/verify_tpch.sql 的列序相同）
LCOLS = ("l_orderkey, l_partkey, l_suppkey, l_linenumber, l_quantity, l_extendedprice, l_discount, l_tax, "
         "l_returnflag, l_linestatus, l_shipdate, l_commitdate, l_receiptdate, l_shipinstruct, l_shipmode, l_comment")
LCRC = f"COUNT(*), SUM(CRC32(CONCAT_WS('|', {LCOLS})))"

Q15_CTE = ("WITH rev AS (SELECT {h}l_suppkey AS supplier_no, SUM(l_extendedprice * (1 - l_discount)) AS total_revenue "
           "FROM lineitem WHERE l_shipdate >= '2019-01-01' AND l_shipdate < '2019-04-01' GROUP BY l_suppkey) "
           "SELECT {m} supplier_no, total_revenue FROM rev WHERE total_revenue = (SELECT MAX(total_revenue) FROM rev)")
Q15_SUB = ("(SELECT l_suppkey AS supplier_no, SUM(l_extendedprice * (1 - l_discount)) AS total_revenue "
           "FROM lineitem WHERE l_shipdate >= '2019-01-01' AND l_shipdate < '2019-04-01' GROUP BY l_suppkey)")

VIEW_FILTER = "c_acctbal > 9000"
CUST_CRC = "COUNT(*), SUM(CRC32(CONCAT_WS('|', c_name, c_phone)))"

GROUPS = {
    "t822_view_with": {
        "tag": "T822",
        "title": "2.2 带过滤的非聚合视图 / WITH / 直接查询：BUILDING 且余额 > 9000 的客户（520 行，包成行数 + 校验和）",
        "note": "A 视图（被合并）；B 视图 + NO_MERGE(@\"SEL$2\")（SUBPLAN SCAN）；C WITH（内联）；D 直接查询；E WITH + MATERIALIZE（临时表）",
        "variants": {
            "A": ("view", f"SELECT {{m}} {CUST_CRC} FROM e08_v_customer_building WHERE {VIEW_FILTER}"),
            "B": ("view_nomerge", f"SELECT /*+ NO_MERGE(@\"SEL$2\") */ {{m}} {CUST_CRC} FROM e08_v_customer_building WHERE {VIEW_FILTER}"),
            "C": ("with", "WITH v AS (SELECT c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING') "
                          f"SELECT {{m}} {CUST_CRC} FROM v WHERE {VIEW_FILTER}"),
            "D": ("direct", f"SELECT {{m}} {CUST_CRC} FROM customer WHERE c_mktsegment = 'BUILDING' AND {VIEW_FILTER}"),
            "E": ("with_materialize", "WITH v AS (SELECT /*+ MATERIALIZE */ c_custkey, c_name, c_phone, c_acctbal FROM customer WHERE c_mktsegment = 'BUILDING') "
                                      f"SELECT {{m}} {CUST_CRC} FROM v WHERE {VIEW_FILTER}"),
        },
    },
    "t823_with_twice": {
        "tag": "T823",
        "title": "2.2 加做：WITH 被引用两次（Q15 形式，2019 年第 1 季度营收最高的供应商，1 行）——自动物化 vs INLINE vs 写两遍子查询",
        "note": "A WITH（自动 TEMP TABLE）；B WITH + INLINE（两次扫描 lineitem）；C 两个相同的派生表（优化器也会提取公共子查询并物化）",
        "variants": {
            "A": ("with_auto", Q15_CTE.replace("{h}", "")),
            "B": ("with_inline", Q15_CTE.replace("{h}", "/*+ INLINE */ ")),
            "C": ("two_subqueries", f"SELECT {{m}} r.supplier_no, r.total_revenue FROM {Q15_SUB} r "
                                    f"WHERE r.total_revenue = (SELECT MAX(r2.total_revenue) FROM {Q15_SUB} r2)"),
        },
    },
    "t831_qty_prefix": {
        "tag": "T831",
        "title": "2.3.1(1) 前缀条件 l_quantity = 24（24333 行，2.0%）：金表无索引 vs e08_lineitem 上 FULL / 复合索引 / 自选；覆盖查询",
        "note": "A～D 读全部列（行数 + 整行 CRC，等同 SELECT *，走索引须回表）；E、F 只读索引列（覆盖）。索引 idx_e08_l_qty_tax_price (l_quantity, l_tax, l_extendedprice)",
        "variants": {
            "A": ("gold_full", f"SELECT {{m}} {LCRC} FROM lineitem WHERE l_quantity = 24"),
            "B": ("e08_full", f"SELECT /*+ FULL(e08_lineitem) */ {{m}} {LCRC} FROM e08_lineitem WHERE l_quantity = 24"),
            "C": ("e08_index", f"SELECT /*+ INDEX(e08_lineitem idx_e08_l_qty_tax_price) */ {{m}} {LCRC} FROM e08_lineitem WHERE l_quantity = 24"),
            "D": ("e08_auto", f"SELECT {{m}} {LCRC} FROM e08_lineitem WHERE l_quantity = 24"),
            "E": ("cover_full", "SELECT /*+ FULL(e08_lineitem) */ {m} COUNT(*), SUM(l_tax), SUM(l_extendedprice) FROM e08_lineitem WHERE l_quantity = 24"),
            "F": ("cover_auto", "SELECT {m} COUNT(*), SUM(l_tax), SUM(l_extendedprice) FROM e08_lineitem WHERE l_quantity = 24"),
        },
    },
    "t832_tax_nonprefix": {
        "tag": "T832",
        "title": "2.3.1(2) 非前缀条件 l_tax = 0.02（133336 行，11.1%）：FULL / 索引全扫描 / 跳跃扫描 / 自选；覆盖查询",
        "note": "A～E 读全部列（行数 + 整行 CRC）；F～H 只读索引列。INDEX 强制时是索引全扫描（range MIN～MAX）+ 回表；INDEX_SS 是跳跃扫描（_optimizer_skip_scan_enabled = False，只能靠 Hint）",
        "variants": {
            "A": ("gold_full", f"SELECT {{m}} {LCRC} FROM lineitem WHERE l_tax = 0.02"),
            "B": ("e08_full", f"SELECT /*+ FULL(e08_lineitem) */ {{m}} {LCRC} FROM e08_lineitem WHERE l_tax = 0.02"),
            "C": ("e08_index_fullscan", f"SELECT /*+ INDEX(e08_lineitem idx_e08_l_qty_tax_price) */ {{m}} {LCRC} FROM e08_lineitem WHERE l_tax = 0.02"),
            "D": ("e08_skipscan", f"SELECT /*+ INDEX_SS(e08_lineitem idx_e08_l_qty_tax_price) */ {{m}} {LCRC} FROM e08_lineitem WHERE l_tax = 0.02"),
            "E": ("e08_auto", f"SELECT {{m}} {LCRC} FROM e08_lineitem WHERE l_tax = 0.02"),
            "F": ("cover_full", "SELECT /*+ FULL(e08_lineitem) */ {m} COUNT(*), SUM(l_extendedprice) FROM e08_lineitem WHERE l_tax = 0.02"),
            "G": ("cover_index_fullscan", "SELECT /*+ INDEX(e08_lineitem idx_e08_l_qty_tax_price) */ {m} COUNT(*), SUM(l_extendedprice) FROM e08_lineitem WHERE l_tax = 0.02"),
            "H": ("cover_skipscan", "SELECT /*+ INDEX_SS(e08_lineitem idx_e08_l_qty_tax_price) */ {m} COUNT(*), SUM(l_extendedprice) FROM e08_lineitem WHERE l_tax = 0.02"),
        },
    },
    "t833_join_suppkey": {
        "tag": "T833",
        "title": "2.3.2(1) l_suppkey = 10 → s_phone（591 条明细，结果 1 行）：金表无索引 vs e08_lineitem 上 l_suppkey 索引",
        "note": "A～C 是指导书原句（DISTINCT 被改写为 LIMIT 1，全表扫描读到第 1437 行就停，见 t232b）；D、E 去掉 DISTINCT、包成行数 + 校验和，扫描不能提前停",
        "variants": {
            "A": ("gold_distinct", "SELECT DISTINCT {m} l_suppkey, s_phone FROM lineitem, supplier WHERE l_suppkey = 10 AND l_suppkey = supplier.s_suppkey"),
            "B": ("e08_distinct_auto", "SELECT DISTINCT {m} l_suppkey, s_phone FROM e08_lineitem, supplier WHERE l_suppkey = 10 AND l_suppkey = supplier.s_suppkey"),
            "C": ("e08_distinct_full", "SELECT /*+ FULL(e08_lineitem) */ DISTINCT {m} l_suppkey, s_phone FROM e08_lineitem, supplier WHERE l_suppkey = 10 AND l_suppkey = supplier.s_suppkey"),
            "D": ("gold_all", "SELECT {m} COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, s_phone))) FROM lineitem, supplier WHERE l_suppkey = 10 AND l_suppkey = supplier.s_suppkey"),
            "E": ("e08_all_auto", "SELECT {m} COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, s_phone))) FROM e08_lineitem, supplier WHERE l_suppkey = 10 AND l_suppkey = supplier.s_suppkey"),
        },
    },
    "t834_join_by_name": {
        "tag": "T834",
        "title": "2.3.2 加做：只有连接条件（s_name = 'Supplier#000000010' → 明细，结果 1 行）——NL + 连接键索引 vs HASH JOIN + 全表扫描",
        "note": "A 金表（无索引，HASH JOIN）；B e08_lineitem 自选（NESTED-LOOP JOIN，按 s_suppkey 逐个查 idx_e08_l_suppkey）；C e08_lineitem 强制 USE_HASH + FULL",
        "variants": {
            "A": ("gold_auto", "SELECT DISTINCT {m} l.l_suppkey, s.s_phone FROM lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey"),
            "B": ("e08_auto_nl", "SELECT DISTINCT {m} l.l_suppkey, s.s_phone FROM e08_lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey"),
            "C": ("e08_hash_full", "SELECT /*+ LEADING(s l) USE_HASH(l) FULL(l) */ DISTINCT {m} l.l_suppkey, s.s_phone FROM e08_lineitem l, supplier s WHERE s.s_name = 'Supplier#000000010' AND l.l_suppkey = s.s_suppkey"),
        },
    },
    "t835_join_japan": {
        "tag": "T835",
        "title": "2.3.2 加做：外表变大——日本 80 家供应商的明细（53831 行）汇总：HASH JOIN + 全表扫描 vs NL + 连接键索引",
        "note": "A e08_lineitem 自选（HASH JOIN）；B e08_lineitem 强制 NL + idx_e08_l_suppkey（每家供应商查一次索引，再回表取 l_extendedprice）；C 金表",
        "variants": {
            "A": ("e08_auto_hash", "SELECT {m} COUNT(*), SUM(l.l_extendedprice) FROM e08_lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey"),
            "B": ("e08_nl_index", "SELECT /*+ LEADING(n s l) USE_NL(l) INDEX(l idx_e08_l_suppkey) */ {m} COUNT(*), SUM(l.l_extendedprice) FROM e08_lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey"),
            "C": ("gold_auto", "SELECT {m} COUNT(*), SUM(l.l_extendedprice) FROM lineitem l, supplier s, nation n WHERE n.n_name = 'JAPAN' AND s.s_nationkey = n.n_nationkey AND l.l_suppkey = s.s_suppkey"),
        },
    },
    "t836_join_partkey": {
        "tag": "T836",
        "title": "2.3.2(2) l_partkey = 928 → p_name（24 条明细，结果 1 行；p_name 单值，A1）：金表无索引 vs e08_lineitem 上 l_partkey 索引",
        "note": "A～C 指导书原句（DISTINCT → LIMIT 1，金表扫描到第 82217 行才遇到第一条匹配，见 t232b）；D、E 去掉 DISTINCT 包成行数 + 校验和",
        "variants": {
            "A": ("gold_distinct", "SELECT DISTINCT {m} l_partkey, p_name FROM lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey"),
            "B": ("e08_distinct_auto", "SELECT DISTINCT {m} l_partkey, p_name FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey"),
            "C": ("e08_distinct_full", "SELECT /*+ FULL(e08_lineitem) */ DISTINCT {m} l_partkey, p_name FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey"),
            "D": ("gold_all", "SELECT {m} COUNT(*), SUM(CRC32(CONCAT_WS('|', l_partkey, p_name))) FROM lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey"),
            "E": ("e08_all_auto", "SELECT {m} COUNT(*), SUM(CRC32(CONCAT_WS('|', l_partkey, p_name))) FROM e08_lineitem, part WHERE l_partkey = 928 AND l_partkey = part.p_partkey"),
        },
    },
    "t837_small_table": {
        "tag": "T837",
        "title": "2.3.3 小表 supplier（2000 行）：主键表 vs 无主键副本（全表扫描 / 二级索引）；取整列 s_suppkey 与按 s_suppkey = 1002 点查",
        "note": "A～C 取整列（包成 COUNT + SUM）；D～F 点查。supplier 按主键组织（TABLE GET）；e08_supplier 是堆表（隐藏主键），idx_e08_s_suppkey 为二级索引",
        "variants": {
            "A": ("pk_all", "SELECT {m} COUNT(*), SUM(s_suppkey) FROM supplier"),
            "B": ("heap_all_full", "SELECT /*+ FULL(e08_supplier) */ {m} COUNT(*), SUM(s_suppkey) FROM e08_supplier"),
            "C": ("heap_all_index", "SELECT /*+ INDEX(e08_supplier idx_e08_s_suppkey) */ {m} COUNT(*), SUM(s_suppkey) FROM e08_supplier"),
            "D": ("pk_point_get", "SELECT {m} s_phone FROM supplier WHERE s_suppkey = 1002"),
            "E": ("heap_point_full", "SELECT /*+ FULL(e08_supplier) */ {m} s_phone FROM e08_supplier WHERE s_suppkey = 1002"),
            "F": ("heap_point_index", "SELECT /*+ INDEX(e08_supplier idx_e08_s_suppkey) */ {m} s_phone FROM e08_supplier WHERE s_suppkey = 1002"),
        },
    },
    "t838_func_guide": {
        "tag": "T838",
        "title": "2.3.3' 指导书要求(1)：ABS(A.qty - B.qty) < 20 vs 改写为 B.qty 的区间（B 侧 863635 行，72%；DISTINCT 结果 283099 个订单，包成行数 + 和）",
        "note": "A 函数写法；B 改写写法（自选：B 全表扫描）；C 改写 + 强制 B 走 idx_e08_l_quantity（指导书声称的计划）",
        "variants": {
            "A": ("func_abs", "SELECT {m} COUNT(*), SUM(l_orderkey) FROM (SELECT DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND ABS(A.l_quantity - B.l_quantity) < 20) t"),
            "B": ("rewrite_auto", "SELECT {m} COUNT(*), SUM(l_orderkey) FROM (SELECT DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND B.l_quantity > A.l_quantity - 20 AND B.l_quantity < A.l_quantity + 20) t"),
            "C": ("rewrite_index", "SELECT {m} COUNT(*), SUM(l_orderkey) FROM (SELECT /*+ LEADING(A B) USE_NL(B) INDEX(B idx_e08_l_quantity) */ DISTINCT B.l_orderkey FROM e08_lineitem AS A, e08_lineitem AS B WHERE A.l_extendedprice = 16473.51 AND A.l_discount = 0.04 AND B.l_quantity > A.l_quantity - 20 AND B.l_quantity < A.l_quantity + 20) t"),
        },
    },
    "t839_func_four_tiers": {
        "tag": "T839",
        "title": "2.3.3' 补充四档：e08_orders 2019 年 3 月（3824 行，1.27%）的 COUNT + SUM(o_totalprice)",
        "note": "①函数条件：A 自选（全表）/ B 强制全表 / H 强制日期索引（索引全扫描 + 回表）；②区间改写：C 字符串字面量 / D DATE 字面量；③函数索引：E (YEAR) / F (YEAR, MONTH) 强制；④生成列：G 自选",
        "variants": {
            "A": ("func_auto", "SELECT {m} COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3"),
            "B": ("func_full", "SELECT /*+ FULL(e08_orders) */ {m} COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3"),
            "C": ("range_str_auto", "SELECT {m} COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= '2019-03-01' AND o_orderdate < '2019-04-01'"),
            "D": ("range_date_auto", "SELECT {m} COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_orderdate >= DATE '2019-03-01' AND o_orderdate < DATE '2019-04-01'"),
            "E": ("fnidx_year", "SELECT /*+ INDEX(e08_orders idx_e08_o_year) */ {m} COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3"),
            "F": ("fnidx_year_month", "SELECT /*+ INDEX(e08_orders idx_e08_o_ym_fn) */ {m} COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3"),
            "G": ("gencol_auto", "SELECT {m} COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE o_year = 2019 AND o_month = 3"),
            "H": ("func_dateidx_full", "SELECT /*+ INDEX(e08_orders idx_e08_o_orderdate) */ {m} COUNT(*), SUM(o_totalprice) FROM e08_orders WHERE YEAR(o_orderdate) = 2019 AND MONTH(o_orderdate) = 3"),
        },
    },
    "t8341_nested_join": {
        "tag": "T8341",
        "title": "2.3.4 嵌套 vs 连接：客户 10 的订单总价（22 单）、供应商 1002 的零件（80 件）、一对多（大额订单 > 350000 的客户 2224 个）",
        "note": "A IN / B JOIN / C EXISTS（三者计划相同）/ D IN + NO_UNNEST（SUBPLAN FILTER 逐行）；E、F 供应商 1002；G IN（半连接）/ H JOIN + DISTINCT",
        "variants": {
            "A": ("cust10_in", "SELECT {m} COUNT(*), SUM(o_totalprice) FROM orders WHERE o_custkey IN (SELECT c_custkey FROM customer WHERE c_custkey = 10)"),
            "B": ("cust10_join", "SELECT {m} COUNT(*), SUM(o.o_totalprice) FROM orders o, customer c WHERE c.c_custkey = 10 AND o.o_custkey = c.c_custkey"),
            "C": ("cust10_exists", "SELECT {m} COUNT(*), SUM(o.o_totalprice) FROM orders o WHERE EXISTS (SELECT 1 FROM customer c WHERE c.c_custkey = 10 AND c.c_custkey = o.o_custkey)"),
            "D": ("cust10_in_nounnest", "SELECT {m} COUNT(*), SUM(o_totalprice) FROM orders WHERE o_custkey IN (SELECT /*+ NO_UNNEST */ c_custkey FROM customer WHERE c_custkey = 10)"),
            "E": ("supp1002_in", "SELECT {m} COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002)"),
            "F": ("supp1002_join", "SELECT {m} COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey"),
            "G": ("onemany_in", "SELECT {m} COUNT(*), SUM(c_custkey) FROM customer WHERE c_custkey IN (SELECT o_custkey FROM orders WHERE o_totalprice > 350000)"),
            "H": ("onemany_join_distinct", "SELECT {m} COUNT(*), SUM(c_custkey) FROM (SELECT DISTINCT c.c_custkey, c.c_name FROM customer c, orders o WHERE o.o_custkey = c.c_custkey AND o.o_totalprice > 350000) t"),
        },
    },
    "t8342_in_join_order": {
        "tag": "T8342",
        "title": "2.3.4 复核：T8341 中 E（IN）73 ms vs F（JOIN）7.3 ms，计划缓存中的计划完全相同（t234c）——是否是执行顺序（紧跟在 D 的 SUBPLAN FILTER 之后）造成的",
        "note": "去掉 D；先 JOIN 后 IN，再各重复一次（A、C 是 JOIN，B、D 是 IN；C、D 的语句文本多一个空格，生成独立的计划缓存条目）",
        "variants": {
            "A": ("supp1002_join", "SELECT {m} COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey"),
            "B": ("supp1002_in", "SELECT {m} COUNT(*), COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002)"),
            "C": ("supp1002_join2", "SELECT {m} COUNT(*),  COUNT(DISTINCT A.p_name) FROM part AS A, partsupp AS B WHERE B.ps_suppkey = 1002 AND A.p_partkey = B.ps_partkey"),
            "D": ("supp1002_in2", "SELECT {m} COUNT(*),  COUNT(DISTINCT A.p_name) FROM part AS A WHERE A.p_partkey IN (SELECT B.ps_partkey FROM partsupp AS B WHERE B.ps_suppkey = 1002)"),
        },
    },
    "t8351_or_one_index": {
        "tag": "T8351",
        "title": "2.3.5 第一组（只有 l_quantity 有索引）：l_tax = 0.06 AND (l_quantity = 36 OR l_discount = 0.09)（14791 行），包成行数 + 整行 CRC",
        "note": "A OR 自选 / B USE_CONCAT / C NO_EXPAND / D 手写 UNION / E 手写 UNION ALL（15027 行，多出两支都满足的 236 行，不等价）/ F UNION 且第一支强制走 l_quantity 索引",
        "variants": {
            "A": ("or_auto", f"SELECT {{m}} {LCRC} FROM e08_lineitem WHERE l_tax = 0.06 AND (l_quantity = 36 OR l_discount = 0.09)"),
            "B": ("or_use_concat", f"SELECT /*+ USE_CONCAT */ {{m}} {LCRC} FROM e08_lineitem WHERE l_tax = 0.06 AND (l_quantity = 36 OR l_discount = 0.09)"),
            "C": ("or_no_expand", f"SELECT /*+ NO_EXPAND */ {{m}} {LCRC} FROM e08_lineitem WHERE l_tax = 0.06 AND (l_quantity = 36 OR l_discount = 0.09)"),
            "D": ("union", f"SELECT {{m}} {LCRC} FROM ((SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND l_quantity = 36) UNION (SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND l_discount = 0.09)) u"),
            "E": ("union_all", f"SELECT {{m}} {LCRC} FROM ((SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND l_quantity = 36) UNION ALL (SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND l_discount = 0.09)) u"),
            "F": ("union_idx_branch1", f"SELECT {{m}} {LCRC} FROM ((SELECT /*+ INDEX(e08_lineitem idx_e08_l_quantity) */ * FROM e08_lineitem WHERE l_tax = 0.06 AND l_quantity = 36) UNION (SELECT * FROM e08_lineitem WHERE l_tax = 0.06 AND l_discount = 0.09)) u"),
        },
    },
    "t8352_or_two_indexes": {
        "tag": "T8352",
        "title": "2.3.5 第二组（OR 两侧都有索引）：A～C 同一条件（14791 行）；D～G 两侧都高选择度 l_suppkey = 10 OR l_partkey = 928（615 行）",
        "note": "A 自选（仍全表）/ B USE_CONCAT + 两个 INDEX / C 手写 UNION 两支都强制索引；D 自选（自动 OR 展开为两次索引范围扫描）/ E NO_EXPAND（全表）/ F 手写 UNION / G 金表（无索引）",
        "variants": {
            "A": ("or_auto", f"SELECT {{m}} {LCRC} FROM e08_lineitem WHERE l_tax = 0.06 AND (l_quantity = 36 OR l_discount = 0.09)"),
            "B": ("or_concat_index", f"SELECT /*+ USE_CONCAT INDEX(e08_lineitem idx_e08_l_quantity) INDEX(e08_lineitem idx_e08_l_discount) */ {{m}} {LCRC} FROM e08_lineitem WHERE l_tax = 0.06 AND (l_quantity = 36 OR l_discount = 0.09)"),
            "C": ("union_index", f"SELECT {{m}} {LCRC} FROM ((SELECT /*+ INDEX(e08_lineitem idx_e08_l_quantity) */ * FROM e08_lineitem WHERE l_tax = 0.06 AND l_quantity = 36) UNION (SELECT /*+ INDEX(e08_lineitem idx_e08_l_discount) */ * FROM e08_lineitem WHERE l_tax = 0.06 AND l_discount = 0.09)) u"),
            "D": ("hs_or_auto", f"SELECT {{m}} {LCRC} FROM e08_lineitem WHERE l_suppkey = 10 OR l_partkey = 928"),
            "E": ("hs_or_no_expand", f"SELECT /*+ NO_EXPAND */ {{m}} {LCRC} FROM e08_lineitem WHERE l_suppkey = 10 OR l_partkey = 928"),
            "F": ("hs_union", f"SELECT {{m}} {LCRC} FROM ((SELECT * FROM e08_lineitem WHERE l_suppkey = 10) UNION (SELECT * FROM e08_lineitem WHERE l_partkey = 928)) u"),
            "G": ("hs_gold_or", f"SELECT {{m}} {LCRC} FROM lineitem WHERE l_suppkey = 10 OR l_partkey = 928"),
        },
    },
    "t8361_groupby": {
        "tag": "T8361",
        "title": "2.3.6 按 l_suppkey 分组求平均价格（2000 组，包成 COUNT + 校验和）：无索引 / 单列索引 / 复合覆盖索引；HASH vs MERGE GROUP BY",
        "note": "A 金表自选（全表 + HASH）；B 副本 FULL（HASH）；C 副本 FULL + NO_USE_HASH_AGGREGATION（排序 + MERGE）；D 复合覆盖索引自选（MERGE）；E 复合覆盖索引 + USE_HASH_AGGREGATION。强制单列索引的两档每次约 1 分钟，单独放在 T8362（首次合在一组时超出工具时限被中断，日志改名为 *.incomplete.superseded.log 保留）",
        "variants": {
            "A": ("gold_auto", "SELECT {m} COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT  l_suppkey, AVG(l_extendedprice) AS avg_ep FROM lineitem GROUP BY l_suppkey) t"),
            "B": ("e08_full_hash", "SELECT {m} COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ FULL(e08_lineitem) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t"),
            "C": ("e08_full_sort_merge", "SELECT {m} COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ FULL(e08_lineitem) NO_USE_HASH_AGGREGATION */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t"),
            "D": ("e08_composite_auto", "SELECT {m} COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT  l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t"),
            "E": ("e08_composite_hash", "SELECT {m} COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_supp_price) USE_HASH_AGGREGATION */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t"),
        },
    },    "t8362_groupby_single_idx": {
        "tag": "T8362",
        "title": "2.3.6 指导书的两个单列索引被强制使用时（2000 组）：idx_e08_l_suppkey（按分组列有序、回表 120 万次）/ idx_e08_l_extendedprice（索引全扫描 + 回表 + HASH）",
        "note": "每次约 1 分钟；与 T8361 分开计时（同一张表、同一状态，T8361 之后立即运行）",
        "variants": {
            "A": ("e08_idx_suppkey", "SELECT {m} COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_suppkey) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t"),
            "B": ("e08_idx_price", "SELECT {m} COUNT(*), SUM(CRC32(CONCAT_WS('|', l_suppkey, avg_ep))) FROM (SELECT /*+ INDEX(e08_lineitem idx_e08_l_extendedprice) */ l_suppkey, AVG(l_extendedprice) AS avg_ep FROM e08_lineitem GROUP BY l_suppkey) t"),
        },
    },

    "t8363_distinct": {
        "tag": "T8363",
        "title": "2.3.6' 有无 DISTINCT：(1) 订单 key（主键，29224 行）与对照 o_custkey（非唯一）；(2) 供应商 key（17 行）：主键表 vs 无主键副本",
        "note": "A/B 主键列有无 DISTINCT（计划相同）；C/D 非唯一列有无 DISTINCT（D 多一个 HASH DISTINCT）；E 供应商主键表 DISTINCT（被消除）；F 无主键副本 DISTINCT（保留去重）",
        "variants": {
            "A": ("orderkey_plain", "SELECT {m} COUNT(*), SUM(o_orderkey) FROM (SELECT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t"),
            "B": ("orderkey_distinct", "SELECT {m} COUNT(*), SUM(o_orderkey) FROM (SELECT DISTINCT o_orderkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t"),
            "C": ("custkey_plain", "SELECT {m} COUNT(*), SUM(o_custkey) FROM (SELECT o_custkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t"),
            "D": ("custkey_distinct", "SELECT {m} COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT o_custkey FROM orders WHERE o_orderstatus = 'O' AND o_orderpriority = '4-NOT SPECIFIED') t"),
            "E": ("supp_pk_distinct", "SELECT {m} COUNT(*), SUM(s_suppkey) FROM (SELECT DISTINCT s_suppkey FROM supplier WHERE s_nationkey = 1 AND s_acctbal < 1000) t"),
            "F": ("supp_heap_distinct", "SELECT {m} COUNT(*), SUM(s_suppkey) FROM (SELECT DISTINCT s_suppkey FROM e08_supplier WHERE s_nationkey = 1 AND s_acctbal < 1000) t"),
        },
    },
    "t8371_union": {
        "tag": "T8371",
        "title": "2.3.7 UNION vs UNION ALL：(1) part ∪ partsupp 的零件 key（40000 / 200000）；(2) customer ∪ orders 的客户 key（30000 / 330000）",
        "note": "包成 COUNT + SUM：只比较去重本身的代价，不含把 20～33 万行传回客户端的开销",
        "variants": {
            "A": ("part_union", "SELECT {m} COUNT(*), SUM(k) FROM (SELECT p_partkey AS k FROM part UNION SELECT ps_partkey FROM partsupp) t"),
            "B": ("part_union_all", "SELECT {m} COUNT(*), SUM(k) FROM (SELECT p_partkey AS k FROM part UNION ALL SELECT ps_partkey FROM partsupp) t"),
            "C": ("cust_union", "SELECT {m} COUNT(*), SUM(k) FROM (SELECT c_custkey AS k FROM customer UNION SELECT o_custkey FROM orders) t"),
            "D": ("cust_union_all", "SELECT {m} COUNT(*), SUM(k) FROM (SELECT c_custkey AS k FROM customer UNION ALL SELECT o_custkey FROM orders) t"),
        },
    },
    "t8381_redundant": {
        "tag": "T8381",
        "title": "2.3.8 FROM 中多余的表：lineitem ⋈ orders 的 DISTINCT o_custkey（19999）——无多余表 / + part / + partsupp（外键）/ 无外键副本 + partsupp / + partsupp 且 +0",
        "note": "包成 COUNT + SUM；外键 fk_lineitem_partsupp 为 (l_partkey, l_suppkey) → partsupp，lineitem 到 part 无直接外键；F 为副本上不加多余表的基准（与 D 对照，首轮只有 A～E，已改名 superseded 保留）",
        "variants": {
            "A": ("base", "SELECT {m} COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders WHERE lineitem.l_orderkey = orders.o_orderkey) t"),
            "B": ("plus_part", "SELECT {m} COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, part WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = part.p_partkey) t"),
            "C": ("plus_partsupp_fk", "SELECT {m} COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey = partsupp.ps_partkey AND lineitem.l_suppkey = partsupp.ps_suppkey) t"),
            "D": ("e08_nofk_partsupp", "SELECT {m} COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM e08_lineitem, orders, partsupp WHERE e08_lineitem.l_orderkey = orders.o_orderkey AND e08_lineitem.l_partkey = partsupp.ps_partkey AND e08_lineitem.l_suppkey = partsupp.ps_suppkey) t"),
            "E": ("plus_partsupp_plus0", "SELECT {m} COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM lineitem, orders, partsupp WHERE lineitem.l_orderkey = orders.o_orderkey AND lineitem.l_partkey + 0 = partsupp.ps_partkey AND lineitem.l_suppkey + 0 = partsupp.ps_suppkey) t"),
            "F": ("e08_base", "SELECT {m} COUNT(*), SUM(o_custkey) FROM (SELECT DISTINCT orders.o_custkey FROM e08_lineitem, orders WHERE e08_lineitem.l_orderkey = orders.o_orderkey) t"),
        },
    },
}


def gen(name, g):
    tag = g["tag"]
    lines = [
        f"-- 第 8 章 · 计时组 {name}：{g['title']}",
        f"-- {g['note']}",
        "-- 由 sql/exp08/timing/gen_timing.py 生成；运行：bash sql/exp08/timing/run_timing.sh sql/exp08/timing/" + name + ".sql",
        "-- 同一会话；各写法交替执行，r0 = 预热，r1～r5 = 正式；客户端口径取 obclient 回显 (x sec)，服务端口径取文件末尾 GV$OB_SQL_AUDIT",
        "SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();",
        "SET ob_query_timeout = 600000000;",
        "-- 先清空本租户计划缓存（E23⑦：同形语句只差常量时共享第一次生成的计划）",
        "ALTER SYSTEM FLUSH PLAN CACHE;",
        "SELECT CONNECTION_ID() AS session_id;",
    ]
    lines += g.get("pre", [])
    lines.append("")
    for r in range(RUNS):
        for v, (vname, sql) in g["variants"].items():
            lines.append(sql.format(m=f"/* {tag}-{v} r{r} {vname} */") + ";")
    lines += [
        "",
        "-- 服务端口径：本会话内带标记的语句（ELAPSED_TIME/EXECUTE_TIME 单位微秒；plan_id 相同即同一个缓存计划，is_hit_plan=1 为命中缓存）",
        "SELECT SUBSTRING_INDEX(SUBSTRING_INDEX(query_sql, '/* ', -1), ' */', 1) AS mark,",
        "       plan_id, is_hit_plan, elapsed_time, execute_time, return_rows, plan_type",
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
    want = sys.argv[1:] or list(GROUPS)
    for n in want:
        gen(n, GROUPS[n])
