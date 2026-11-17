-- 第 3 章 · 查询 26：删除已退货的订单明细（l_returnflag = 'R'）（e03_lineitem；DML 顺序第 5 步，最后执行）—— 指导书 03 §2.3.9
--   预期删除 296116 行（基线 §3 03-Q26）；放在两个 UPDATE 之后，使 Q27/Q28 都作用在完整的 120 万行上
-- 运行：bash scripts/run_sql.sh sql/exp03/q26_delete.sql（前置：q28）
SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
SET ob_query_timeout = 600000000;

-- 执行前：按退货标志分布
SELECT l_returnflag, COUNT(*) AS line_rows FROM e03_lineitem GROUP BY l_returnflag ORDER BY l_returnflag;
SELECT COUNT(*) AS rows_before FROM e03_lineitem;
SELECT ROUND(memstore_used/1048576) AS memstore_used_mb_before, freeze_cnt FROM oceanbase.GV$OB_MEMSTORE WHERE tenant_id = 1002;

EXPLAIN DELETE FROM e03_lineitem WHERE l_returnflag = 'R';

-- 主答案
DELETE FROM e03_lineitem WHERE l_returnflag = 'R';

SELECT ROUND(memstore_used/1048576) AS memstore_used_mb_after, freeze_cnt FROM oceanbase.GV$OB_MEMSTORE WHERE tenant_id = 1002;

-- 执行后：分布与总数
SELECT l_returnflag, COUNT(*) AS line_rows FROM e03_lineitem GROUP BY l_returnflag ORDER BY l_returnflag;
SELECT COUNT(*) AS rows_after FROM e03_lineitem;

-- 与金表按主键连接核对：
--   gold_R_missing_in_copy  金表中 R 行在副本里已不存在的行数（应 = 296116）
--   gold_R_still_in_copy    金表中 R 行仍留在副本里的行数（应 0）
--   gold_nonR_missing       金表中非 R 行在副本里缺失的行数（应 0，即没有误删）
--   copy_rows_not_in_gold   副本里有、金表没有的行（应 0）
SELECT SUM(g.l_returnflag = 'R'  AND e.l_orderkey IS NULL)     AS gold_R_missing_in_copy,
       SUM(g.l_returnflag = 'R'  AND e.l_orderkey IS NOT NULL) AS gold_R_still_in_copy,
       SUM(g.l_returnflag <> 'R' AND e.l_orderkey IS NULL)     AS gold_nonR_missing,
       SUM(g.l_returnflag <> 'R' AND e.l_orderkey IS NOT NULL) AS gold_nonR_kept
  FROM lineitem g
  LEFT JOIN e03_lineitem e ON e.l_orderkey = g.l_orderkey AND e.l_linenumber = g.l_linenumber;
SELECT COUNT(*) AS copy_rows_not_in_gold FROM e03_lineitem e
  LEFT JOIN lineitem g ON e.l_orderkey = g.l_orderkey AND e.l_linenumber = g.l_linenumber
 WHERE g.l_orderkey IS NULL;

-- 金表未被触碰
SELECT l_returnflag, COUNT(*) AS gold_rows FROM lineitem GROUP BY l_returnflag ORDER BY l_returnflag;
