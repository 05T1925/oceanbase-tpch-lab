-- 第 3 章 · 查询 27：用"2019 年之后交易"的预计到达日期替换实际到达日期（e03_lineitem；DML 顺序第 3 步）—— 指导书 03 §2.3.9
--   口径 A：交易 = 订单，"2019 年之后" = 下单日期 o_orderdate >= '2019-01-01'（与 Q15-2 把"2020 年之后"取为 >= 2020-01-01 一致）
--   指导书答案用 o_orderdate >= '2020-01-01'（口径 B），与其 Q15-2 的读法不一致；按发货日期的口径 C 也一并给出规模
--   预期（基线 §3 03-Q27）：matched A 470931 / B 289715 / C 501616；changed A 467174 / B 287369 / C 497814
-- 运行：bash scripts/run_sql.sh sql/exp03/q27_update_join.sql（前置：q24、q25）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- 执行前：三种口径各自会匹配多少行、其中多少行原本就 receiptdate = commitdate（matched 与 changed 之差）
SELECT 'A_orderdate_ge_2019' AS caliber, COUNT(*) AS would_match, SUM(e.l_receiptdate <> e.l_commitdate) AS would_change
  FROM e03_lineitem e JOIN e03_orders o ON e.l_orderkey = o.o_orderkey WHERE o.o_orderdate >= '2019-01-01'
UNION ALL
SELECT 'B_orderdate_ge_2020_guide', COUNT(*), SUM(e.l_receiptdate <> e.l_commitdate)
  FROM e03_lineitem e JOIN e03_orders o ON e.l_orderkey = o.o_orderkey WHERE o.o_orderdate >= '2020-01-01'
UNION ALL
SELECT 'C_shipdate_ge_2019', COUNT(*), SUM(e.l_receiptdate <> e.l_commitdate)
  FROM e03_lineitem e WHERE e.l_shipdate >= '2019-01-01';
SELECT COUNT(*) AS rows_receipt_eq_commit_before FROM e03_lineitem WHERE l_receiptdate = l_commitdate;
SELECT ROUND(memstore_used/1048576) AS memstore_used_mb_before, freeze_cnt FROM oceanbase.GV$OB_MEMSTORE WHERE tenant_id = 1002;

EXPLAIN
UPDATE e03_lineitem e JOIN e03_orders o ON e.l_orderkey = o.o_orderkey
   SET e.l_receiptdate = e.l_commitdate
 WHERE o.o_orderdate >= '2019-01-01';

-- 主答案：多表 UPDATE … JOIN（回显 Rows matched / Changed）
UPDATE e03_lineitem e JOIN e03_orders o ON e.l_orderkey = o.o_orderkey
   SET e.l_receiptdate = e.l_commitdate
 WHERE o.o_orderdate >= '2019-01-01';

SELECT ROUND(memstore_used/1048576) AS memstore_used_mb_after, freeze_cnt FROM oceanbase.GV$OB_MEMSTORE WHERE tenant_id = 1002;

-- 执行后核对：与金表按主键 (l_orderkey, l_linenumber) 连接（金表 = 修改前快照），订单日期取金表 orders
--   in_scope_rows            口径内行数（应 = matched 470931）
--   in_scope_receipt_eq_gold_commit  口径内"新 receiptdate = 原 commitdate"的行数（应 = 470931）
--   in_scope_changed         口径内 receiptdate 与原值不同的行数（应 = changed 467174）
--   in_scope_other_cols_diff 口径内除 receiptdate 外其余列有变化的行数（应 0）
--   out_scope_rows / out_scope_rows_diff  口径外行数与"整行与金表不同"的行数（应 0）
SELECT SUM(o.o_orderdate >= '2019-01-01') AS in_scope_rows,
       SUM(o.o_orderdate >= '2019-01-01' AND e.l_receiptdate = g.l_commitdate) AS in_scope_receipt_eq_gold_commit,
       SUM(o.o_orderdate >= '2019-01-01' AND e.l_receiptdate <> g.l_receiptdate) AS in_scope_changed,
       SUM(o.o_orderdate >= '2019-01-01' AND
           CONCAT_WS('|', e.l_partkey, e.l_suppkey, e.l_quantity, e.l_extendedprice, e.l_discount, e.l_tax, e.l_returnflag, e.l_linestatus,
                     e.l_shipdate, e.l_commitdate, e.l_shipinstruct, e.l_shipmode, e.l_comment)
        <> CONCAT_WS('|', g.l_partkey, g.l_suppkey, g.l_quantity, g.l_extendedprice, g.l_discount, g.l_tax, g.l_returnflag, g.l_linestatus,
                     g.l_shipdate, g.l_commitdate, g.l_shipinstruct, g.l_shipmode, g.l_comment)) AS in_scope_other_cols_diff,
       SUM(o.o_orderdate < '2019-01-01') AS out_scope_rows,
       SUM(o.o_orderdate < '2019-01-01' AND
           CONCAT_WS('|', e.l_partkey, e.l_suppkey, e.l_quantity, e.l_extendedprice, e.l_discount, e.l_tax, e.l_returnflag, e.l_linestatus,
                     e.l_shipdate, e.l_commitdate, e.l_receiptdate, e.l_shipinstruct, e.l_shipmode, e.l_comment)
        <> CONCAT_WS('|', g.l_partkey, g.l_suppkey, g.l_quantity, g.l_extendedprice, g.l_discount, g.l_tax, g.l_returnflag, g.l_linestatus,
                     g.l_shipdate, g.l_commitdate, g.l_receiptdate, g.l_shipinstruct, g.l_shipmode, g.l_comment)) AS out_scope_rows_diff,
       COUNT(*) AS joined_rows
  FROM e03_lineitem e
  JOIN lineitem g ON e.l_orderkey = g.l_orderkey AND e.l_linenumber = g.l_linenumber
  JOIN orders   o ON o.o_orderkey = g.l_orderkey;
SELECT COUNT(*) AS copy_rows, SUM(l_receiptdate = l_commitdate) AS rows_receipt_eq_commit_after FROM e03_lineitem;

-- 样例：口径内 5 行改前 / 改后
SELECT g.l_orderkey, g.l_linenumber, o.o_orderdate, g.l_commitdate, g.l_receiptdate AS receipt_before, e.l_receiptdate AS receipt_after
  FROM e03_lineitem e
  JOIN lineitem g ON e.l_orderkey = g.l_orderkey AND e.l_linenumber = g.l_linenumber
  JOIN orders   o ON o.o_orderkey = g.l_orderkey
 WHERE o.o_orderdate >= '2019-01-01'
 ORDER BY g.l_orderkey, g.l_linenumber LIMIT 5;
