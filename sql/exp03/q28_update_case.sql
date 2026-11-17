-- 第 3 章 · 查询 28：UPDATE … JOIN + CASE —— 订单优先级低于 medium 的明细预计到达日期推后 2 天，其余推后 1 天
--   （e03_lineitem；DML 顺序第 4 步）—— 指导书 03 §2.3.9
--   优先级从高到低：1-URGENT > 2-HIGH > 3-MEDIUM > 4-NOT SPECIFIED > 5-LOW → "低于 medium" = 4-NOT SPECIFIED、5-LOW
--   指导书写成 o_orderpriority = '3-MEDIUM' → +2，是错的（把 medium 本身当成了"低于 medium"）
--   预期（基线 §3 03-Q28）：+2 天 481555 行、+1 天 718414 行；全表 120 万行单事务
-- 运行：bash scripts/run_sql.sh sql/exp03/q28_update_case.sql（前置：q27）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- 执行前：各优先级的明细数（决定 +2 / +1 的行数）
SELECT o.o_orderpriority, COUNT(*) AS line_rows,
       CASE WHEN o.o_orderpriority IN ('4-NOT SPECIFIED', '5-LOW') THEN 2 ELSE 1 END AS plan_add_days,
       CASE WHEN o.o_orderpriority = '3-MEDIUM' THEN 2 ELSE 1 END AS guide_add_days
  FROM e03_lineitem e JOIN e03_orders o ON e.l_orderkey = o.o_orderkey
 GROUP BY o.o_orderpriority ORDER BY o.o_orderpriority;

-- 指导书写法的后果（只计算、不执行）：被错误 +2 的行（3-MEDIUM）与本该 +2 却只 +1 的行（4、5 两档）
SELECT SUM(o.o_orderpriority = '3-MEDIUM') AS guide_wrongly_plus2,
       SUM(o.o_orderpriority IN ('4-NOT SPECIFIED', '5-LOW')) AS guide_should_be_plus2_but_plus1
  FROM e03_lineitem e JOIN e03_orders o ON e.l_orderkey = o.o_orderkey;
EXPLAIN
UPDATE e03_lineitem SET l_commitdate = CASE WHEN l_orderkey IN (SELECT o_orderkey FROM e03_orders WHERE o_orderpriority = '3-MEDIUM')
                                            THEN DATE_ADD(l_commitdate, INTERVAL 2 DAY) ELSE DATE_ADD(l_commitdate, INTERVAL 1 DAY) END;

SELECT ROUND(memstore_used/1048576) AS memstore_used_mb_before, freeze_cnt FROM oceanbase.GV$OB_MEMSTORE WHERE tenant_id = 1002;
EXPLAIN
UPDATE e03_lineitem e JOIN e03_orders o ON e.l_orderkey = o.o_orderkey
   SET e.l_commitdate = CASE WHEN o.o_orderpriority IN ('4-NOT SPECIFIED', '5-LOW') THEN DATE_ADD(e.l_commitdate, INTERVAL 2 DAY)
                             ELSE DATE_ADD(e.l_commitdate, INTERVAL 1 DAY) END;

-- 主答案
UPDATE e03_lineitem e JOIN e03_orders o ON e.l_orderkey = o.o_orderkey
   SET e.l_commitdate = CASE WHEN o.o_orderpriority IN ('4-NOT SPECIFIED', '5-LOW') THEN DATE_ADD(e.l_commitdate, INTERVAL 2 DAY)
                             ELSE DATE_ADD(e.l_commitdate, INTERVAL 1 DAY) END;

SELECT ROUND(memstore_used/1048576) AS memstore_used_mb_after, freeze_cnt FROM oceanbase.GV$OB_MEMSTORE WHERE tenant_id = 1002;

-- 执行后核对：与金表按主键连接，按 (优先级, 推后天数) 分组（预期 4、5 两档全为 2，1～3 档全为 1）
SELECT o.o_orderpriority, DATEDIFF(e.l_commitdate, g.l_commitdate) AS days_added, COUNT(*) AS line_rows
  FROM e03_lineitem e
  JOIN lineitem g ON e.l_orderkey = g.l_orderkey AND e.l_linenumber = g.l_linenumber
  JOIN orders   o ON o.o_orderkey = g.l_orderkey
 GROUP BY o.o_orderpriority, DATEDIFF(e.l_commitdate, g.l_commitdate)
 ORDER BY o.o_orderpriority, days_added;
SELECT SUM(DATEDIFF(e.l_commitdate, g.l_commitdate) = 2) AS rows_plus2,
       SUM(DATEDIFF(e.l_commitdate, g.l_commitdate) = 1) AS rows_plus1,
       SUM(DATEDIFF(e.l_commitdate, g.l_commitdate) NOT IN (1, 2)) AS rows_other,
       -- Q28 没有碰 receiptdate：它应仍是 Q27 之后的值（口径 A 内 = 原 commitdate，口径外 = 原 receiptdate）
       SUM(e.l_receiptdate <> CASE WHEN o.o_orderdate >= '2019-01-01' THEN g.l_commitdate ELSE g.l_receiptdate END) AS receipt_not_as_after_q27,
       -- 其余列不变
       SUM(CONCAT_WS('|', e.l_partkey, e.l_suppkey, e.l_quantity, e.l_extendedprice, e.l_discount, e.l_tax, e.l_returnflag, e.l_linestatus,
                     e.l_shipdate, e.l_shipinstruct, e.l_shipmode, e.l_comment)
        <> CONCAT_WS('|', g.l_partkey, g.l_suppkey, g.l_quantity, g.l_extendedprice, g.l_discount, g.l_tax, g.l_returnflag, g.l_linestatus,
                     g.l_shipdate, g.l_shipinstruct, g.l_shipmode, g.l_comment)) AS other_cols_diff,
       COUNT(*) AS joined_rows
  FROM e03_lineitem e
  JOIN lineitem g ON e.l_orderkey = g.l_orderkey AND e.l_linenumber = g.l_linenumber
  JOIN orders   o ON o.o_orderkey = g.l_orderkey;
