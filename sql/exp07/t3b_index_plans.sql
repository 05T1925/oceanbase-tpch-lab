SELECT NOW(), VERSION(), DATABASE(), CURRENT_USER();
-- 第 7 章 T3.1 · 指导书两条查询 + 高选择度查询的执行计划（e07_orders 已收集统计信息，见 t3a ②）。
-- 每条先看优化器自选的计划，再用 Hint 在同一张表上切换（/*+ FULL(t) */ 与 /*+ INDEX(t idx) */），对比 EST.ROWS / EST.TIME(us)。
-- 计时见 sql/exp07/timing/t731～t733（被测语句是 COUNT(o_comment)：要读非索引列，走索引时与 SELECT * 一样要回表）。
SET ob_query_timeout = 600000000;

-- Q1 指导书 §2.5.1 步骤 2：o_totalprice > 10000（293814 行，97.9%）
EXPLAIN SELECT * FROM e07_orders WHERE o_totalprice > 10000;
EXPLAIN SELECT /*+ INDEX(e07_orders idx_e07_totalprice) */ * FROM e07_orders WHERE o_totalprice > 10000;
EXPLAIN SELECT COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 10000;
-- 只取索引列时（不需回表）优化器会不会改用索引？
EXPLAIN SELECT COUNT(*) FROM e07_orders WHERE o_totalprice > 10000;

-- Q2 指导书 §2.5.1 步骤 3：o_orderstatus = 'O' AND o_totalprice < 10000（3071 行，1.0%）
EXPLAIN SELECT * FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
EXPLAIN SELECT /*+ FULL(e07_orders) */ * FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
-- 只用单列索引会怎样：o_totalprice < 10000 先命中 6186 行，再回表过滤状态
EXPLAIN SELECT /*+ INDEX(e07_orders idx_e07_totalprice) */ * FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
EXPLAIN SELECT COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000;
-- 多列索引的最左前缀：只按 o_totalprice 过滤时用不上 (o_orderstatus, o_totalprice) 的有序性
EXPLAIN SELECT /*+ INDEX(e07_orders idx_e07_status_price) */ * FROM e07_orders WHERE o_totalprice < 10000;

-- Q3 高选择度：o_totalprice > 400000（308 行，0.10%）
EXPLAIN SELECT * FROM e07_orders WHERE o_totalprice > 400000;
EXPLAIN SELECT /*+ FULL(e07_orders) */ * FROM e07_orders WHERE o_totalprice > 400000;
EXPLAIN SELECT COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 400000;

-- 三条查询的结果（与 t3a ① 一致）
SELECT 'Q1' AS q, COUNT(o_comment) AS n FROM e07_orders WHERE o_totalprice > 10000
UNION ALL SELECT 'Q2', COUNT(o_comment) FROM e07_orders WHERE o_orderstatus = 'O' AND o_totalprice < 10000
UNION ALL SELECT 'Q3', COUNT(o_comment) FROM e07_orders WHERE o_totalprice > 400000;
